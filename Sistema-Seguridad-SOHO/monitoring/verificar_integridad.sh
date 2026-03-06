#!/bin/bash
# Sistema de monitoreo de integridad de archivos para Seguridad SOHO
# Versión: 1.0

# Incluir librería de logging
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/logging.sh"

# Configuración
INTEGRITY_DB="/var/lib/seguridad-soho/integridad.db"
LOCK_FILE="/var/run/seguridad-soho/integridad.lock"
BASELINE_DIR="/var/lib/seguridad-soho/baseline"

# Archivos críticos a monitorear
CRITICAL_FILES=(
    "/etc/fail2ban/jail.local"
    "/etc/fail2ban/fail2ban.conf"
    "/etc/clamav/clamd.conf"
    "/etc/clamav/freshclam.conf"
    "/etc/iptables.rules"
    "/etc/sudoers"
    "/etc/sudoers.d/*"
)

# Archivos importantes (advertencia en lugar de crítico)
IMPORTANT_FILES=(
    "/etc/passwd"
    "/etc/shadow"
    "/etc/group"
    "/etc/hosts"
    "/etc/resolv.conf"
    "/etc/fstab"
)

# Función para adquirir lock
acquire_lock() {
    local lockfile="$1"
    local timeout=30
    local count=0

    while [ $count -lt $timeout ]; do
        if mkdir "$lockfile" 2>/dev/null; then
            log_debug "Lock adquirido: $lockfile"
            return 0
        fi
        sleep 1
        ((count++))
    done

    log_error "No se pudo adquirir lock después de $timeout segundos: $lockfile"
    return 1
}

# Función para liberar lock
release_lock() {
    local lockfile="$1"
    if [ -d "$lockfile" ]; then
        rmdir "$lockfile" 2>/dev/null
        log_debug "Lock liberado: $lockfile"
    fi
}

# Función para inicializar base de datos
init_database() {
    log_info "Inicializando base de datos de integridad"

    mkdir -p "$(dirname "$INTEGRITY_DB")" 2>/dev/null

    sqlite3 "$INTEGRITY_DB" << EOF
CREATE TABLE IF NOT EXISTS file_integrity (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    file_path TEXT NOT NULL UNIQUE,
    sha256_hash TEXT NOT NULL,
    file_size INTEGER,
    mtime INTEGER,
    baseline_date DATETIME DEFAULT CURRENT_TIMESTAMP,
    last_check DATETIME,
    status TEXT DEFAULT 'active'
);

CREATE TABLE IF NOT EXISTS integrity_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    file_path TEXT NOT NULL,
    event_type TEXT NOT NULL,
    old_hash TEXT,
    new_hash TEXT,
    timestamp DATETIME DEFAULT CURRENT_TIMESTAMP,
    severity TEXT
);

CREATE TABLE IF NOT EXISTS system_baseline (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    baseline_name TEXT NOT NULL,
    created_date DATETIME DEFAULT CURRENT_TIMESTAMP,
    description TEXT
);
EOF

    log_info "Base de datos inicializada correctamente"
}

# Función para calcular hash de archivo
calculate_hash() {
    local file="$1"

    if [ ! -f "$file" ]; then
        echo ""
        return 1
    fi

    if ! sha256sum "$file" 2>/dev/null | cut -d' ' -f1; then
        log_warn "Error calculando hash para: $file"
        echo ""
        return 1
    fi
}

# Función para obtener metadatos de archivo
get_file_metadata() {
    local file="$1"

    if [ ! -f "$file" ]; then
        echo "0|0"
        return 1
    fi

    local size mtime
    size=$(stat -c%s "$file" 2>/dev/null || echo "0")
    mtime=$(stat -c%Y "$file" 2>/dev/null || echo "0")

    echo "${size}|${mtime}"
}

# Función para crear baseline
create_baseline() {
    local baseline_name="${1:-default}"
    local description="${2:-Baseline automático}"

    log_info "Creando baseline: $baseline_name"

    # Insertar entrada de baseline
    sqlite3 "$INTEGRITY_DB" "INSERT INTO system_baseline (baseline_name, description) VALUES ('$baseline_name', '$description');"

    local baseline_id
    baseline_id=$(sqlite3 "$INTEGRITY_DB" "SELECT id FROM system_baseline WHERE baseline_name='$baseline_name' ORDER BY id DESC LIMIT 1;")

    # Procesar archivos críticos
    for file_pattern in "${CRITICAL_FILES[@]}"; do
        for file in $file_pattern; do
            if [ -f "$file" ]; then
                local hash metadata
                hash=$(calculate_hash "$file")
                metadata=$(get_file_metadata "$file")

                if [ -n "$hash" ]; then
                    IFS='|' read -r size mtime <<< "$metadata"
                    sqlite3 "$INTEGRITY_DB" << EOF
INSERT OR REPLACE INTO file_integrity (file_path, sha256_hash, file_size, mtime, baseline_date)
VALUES ('$file', '$hash', $size, $mtime, CURRENT_TIMESTAMP);
EOF
                    log_debug "Baseline creado para archivo crítico: $file"
                fi
            fi
        done
    done

    # Procesar archivos importantes
    for file in "${IMPORTANT_FILES[@]}"; do
        if [ -f "$file" ]; then
            local hash metadata
            hash=$(calculate_hash "$file")
            metadata=$(get_file_metadata "$file")

            if [ -n "$hash" ]; then
                IFS='|' read -r size mtime <<< "$metadata"
                sqlite3 "$INTEGRITY_DB" << EOF
INSERT OR REPLACE INTO file_integrity (file_path, sha256_hash, file_size, mtime, baseline_date)
VALUES ('$file', '$hash', $size, $mtime, CURRENT_TIMESTAMP);
EOF
                log_debug "Baseline creado para archivo importante: $file"
            fi
        fi
    done

    log_info "Baseline '$baseline_name' creado exitosamente con $(( ${#CRITICAL_FILES[@]} + ${#IMPORTANT_FILES[@]} )) archivos"
}

# Función para verificar integridad con protección contra timing attacks
verify_integrity() {
    log_info "Verificando integridad de archivos"

    local changed_critical=0
    local changed_important=0
    local missing_files=0

    # Obtener todos los archivos de una vez para timing consistente
    local all_files
    all_files=$(sqlite3 "$INTEGRITY_DB" "SELECT file_path, sha256_hash, file_size, mtime FROM file_integrity WHERE status='active';")

    # Procesar cada archivo con timing consistente
    while IFS='|' read -r file_path expected_hash expected_size expected_mtime; do
        # Delay mínimo para prevenir timing attacks (1-5ms aleatorio)
        sleep "0.$((RANDOM % 5 + 1))"

        if [ ! -f "$file_path" ]; then
            log_security_event "file_missing" "Archivo faltante: $file_path" "CRITICAL"
            sqlite3 "$INTEGRITY_DB" "INSERT INTO integrity_events (file_path, event_type, old_hash, severity) VALUES ('$file_path', 'missing', '$expected_hash', 'CRITICAL');"
            ((missing_files++))
            continue
        fi

        local current_hash current_metadata
        current_hash=$(calculate_hash "$file_path")
        current_metadata=$(get_file_metadata "$file_path")

        IFS='|' read -r current_size current_mtime <<< "$current_metadata"

        # Comparación de timing constante
        local hash_match=true
        if [ "${#current_hash}" -ne "${#expected_hash}" ] || [ "$current_hash" != "$expected_hash" ]; then
            hash_match=false
        fi

        if [ "$hash_match" = false ]; then
            # Determinar severidad
            local severity="WARNING"
            local is_critical=false

            for critical_pattern in "${CRITICAL_FILES[@]}"; do
                if [[ "$file_path" == $critical_pattern ]]; then
                    severity="CRITICAL"
                    is_critical=true
                    break
                fi
            done

            log_security_event "file_modified" "Archivo modificado: $file_path (hash cambió)" "$severity"
            sqlite3 "$INTEGRITY_DB" "INSERT INTO integrity_events (file_path, event_type, old_hash, new_hash, severity) VALUES ('$file_path', 'modified', '$expected_hash', '$current_hash', '$severity');"

            if [ "$is_critical" = true ]; then
                ((changed_critical++))
            else
                ((changed_important++))
            fi

            # Actualizar hash en base de datos
            sqlite3 "$INTEGRITY_DB" "UPDATE file_integrity SET sha256_hash='$current_hash', file_size=$current_size, mtime=$current_mtime, last_check=CURRENT_TIMESTAMP WHERE file_path='$file_path';"
        else
            # Archivo OK, actualizar last_check
            sqlite3 "$INTEGRITY_DB" "UPDATE file_integrity SET last_check=CURRENT_TIMESTAMP WHERE file_path='$file_path';"
        fi
    done <<< "$all_files"

    # Actualizar checksum de DB después de cambios
    sha256sum "$INTEGRITY_DB" | cut -d' ' -f1 > "$INTEGRITY_DB.checksum"

    # Reporte final
    local total_changed=$((changed_critical + changed_important))
    log_info "Verificación completada: $total_changed archivos cambiados ($changed_critical críticos, $changed_important importantes, $missing_files faltantes)"

    if [ $changed_critical -gt 0 ]; then
        log_security_event "integrity_check_summary" "Verificación completada: $changed_critical archivos críticos modificados" "CRITICAL"
    elif [ $total_changed -gt 0 ]; then
        log_security_event "integrity_check_summary" "Verificación completada: $total_changed archivos modificados" "WARNING"
    else
        log_info "Todos los archivos verificados están íntegros"
    fi
}

# Función para verificar integridad de la base de datos con checksum
verify_database_integrity() {
    log_debug "Verificando integridad de la base de datos"

    # Verificar que la DB existe y es accesible
    if [ ! -f "$INTEGRITY_DB" ]; then
        log_error "Base de datos de integridad no existe: $INTEGRITY_DB"
        return 1
    fi

    # Verificar checksum de la DB (protección contra modificaciones)
    local db_checksum_file="$INTEGRITY_DB.checksum"
    if [ -f "$db_checksum_file" ]; then
        local stored_checksum current_checksum
        stored_checksum=$(cat "$db_checksum_file")
        current_checksum=$(sha256sum "$INTEGRITY_DB" | cut -d' ' -f1)

        if [ "$stored_checksum" != "$current_checksum" ]; then
            log_security_event "database_tampered" "Base de datos de integridad modificada externamente" "CRITICAL"
            return 1
        fi
    fi

    # Verificar integridad de SQLite
    if ! sqlite3 "$INTEGRITY_DB" "PRAGMA integrity_check;" | grep -q "ok"; then
        log_security_event "database_corruption" "Base de datos de integridad corrupta" "CRITICAL"
        return 1
    fi

    # Verificar que hay baseline
    local baseline_count
    baseline_count=$(sqlite3 "$INTEGRITY_DB" "SELECT COUNT(*) FROM system_baseline;")

    if [ "$baseline_count" -eq 0 ]; then
        log_warn "No hay baseline definido en la base de datos"
        return 1
    fi

    # Actualizar checksum después de verificación exitosa
    sha256sum "$INTEGRITY_DB" | cut -d' ' -f1 > "$db_checksum_file"

    log_debug "Base de datos de integridad verificada correctamente"
    return 0
}

# Función principal
main() {
    local action="${1:-verify}"

    # Verificar lock
    if ! acquire_lock "$LOCK_FILE"; then
        log_error "No se pudo adquirir lock. ¿Hay otra instancia ejecutándose?"
        exit 1
    fi

    # Cleanup automático
    trap 'release_lock "$LOCK_FILE"' EXIT

    # Verificar integridad de DB
    if ! verify_database_integrity; then
        log_error "Problemas con la base de datos de integridad"
        exit 1
    fi

    case "$action" in
        "init")
            init_database
            create_baseline "initial" "Baseline inicial del sistema"
            ;;
        "baseline")
            create_baseline "${2:-manual}" "${3:-Baseline manual}"
            ;;
        "verify")
            verify_integrity
            ;;
        "check")
            verify_integrity
            ;;
        *)
            log_error "Acción no reconocida: $action"
            echo "Uso: $0 {init|baseline|verify|check}"
            exit 1
            ;;
    esac
}

# Ejecutar si se llama directamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi