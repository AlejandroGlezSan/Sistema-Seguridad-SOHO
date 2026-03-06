#!/bin/bash
# Herramienta de gestión de integridad de archivos
# Versión: 1.0

# Incluir librería de logging
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/logging.sh"
source "$SCRIPT_DIR/../monitoring/verificar_integridad.sh"

# Configuración
INTEGRITY_DB="/var/lib/seguridad-soho/integridad.db"
BACKUP_DIR="/var/backups/seguridad-soho/integridad"

# Función para actualizar baseline
update_baseline() {
    local baseline_name="${1:-updated}"
    local description="${2:-Baseline actualizado}"

    log_info "Actualizando baseline: $baseline_name"

    if ! verify_database_integrity; then
        log_error "Base de datos corrupta, no se puede actualizar baseline"
        return 1
    fi

    create_baseline "$baseline_name" "$description"
    log_info "Baseline actualizado exitosamente"
}

# Función para verificar integridad bajo demanda
verify_on_demand() {
    log_info "Verificación de integridad bajo demanda iniciada"

    if ! verify_database_integrity; then
        log_error "Base de datos corrupta, no se puede verificar"
        return 1
    fi

    verify_integrity
    log_info "Verificación bajo demanda completada"
}

# Función para exportar baseline
export_baseline() {
    local output_file="${1:-integrity_baseline_$(date +%Y%m%d_%H%M%S).sql}"
    local baseline_name="${2:-}"

    log_info "Exportando baseline a: $output_file"

    mkdir -p "$(dirname "$output_file")"

    # Crear backup de la base de datos
    if [ -n "$baseline_name" ]; then
        # Exportar solo baseline específico
        sqlite3 "$INTEGRITY_DB" << EOF > "$output_file"
.mode insert system_baseline
SELECT * FROM system_baseline WHERE baseline_name='$baseline_name';
.mode insert file_integrity
SELECT fi.* FROM file_integrity fi
JOIN system_baseline sb ON fi.baseline_date >= sb.created_date
WHERE sb.baseline_name='$baseline_name'
ORDER BY fi.baseline_date DESC
LIMIT (SELECT COUNT(*) FROM file_integrity fi2
       JOIN system_baseline sb2 ON fi2.baseline_date >= sb2.created_date
       WHERE sb2.baseline_name='$baseline_name');
EOF
    else
        # Exportar toda la base de datos
        sqlite3 "$INTEGRITY_DB" .dump > "$output_file"
    fi

    if [ $? -eq 0 ]; then
        log_info "Baseline exportado exitosamente a: $output_file"
        log_info "Tamaño del archivo: $(stat -c%s "$output_file" 2>/dev/null || echo "desconocido") bytes"
    else
        log_error "Error exportando baseline"
        return 1
    fi
}

# Función para importar baseline
import_baseline() {
    local input_file="$1"

    if [ ! -f "$input_file" ]; then
        log_error "Archivo de importación no existe: $input_file"
        return 1
    fi

    log_info "Importando baseline desde: $input_file"

    # Crear backup antes de importar
    local backup_file="$BACKUP_DIR/pre_import_$(date +%Y%m%d_%H%M%S).db"
    mkdir -p "$BACKUP_DIR"
    cp "$INTEGRITY_DB" "$backup_file" 2>/dev/null || true

    # Importar
    if sqlite3 "$INTEGRITY_DB" < "$input_file"; then
        log_info "Baseline importado exitosamente"
        log_info "Backup creado en: $backup_file"

        # Verificar integridad después de importar
        if verify_database_integrity; then
            log_info "Base de datos verificada después de importación"
        else
            log_error "Base de datos corrupta después de importación. Restaurando backup..."
            cp "$backup_file" "$INTEGRITY_DB"
            return 1
        fi
    else
        log_error "Error importando baseline. Restaurando backup..."
        cp "$backup_file" "$INTEGRITY_DB" 2>/dev/null || true
        return 1
    fi
}

# Función para mostrar historial de cambios (modo forense)
show_change_history() {
    local file_path="$1"
    local limit="${2:-50}"

    log_info "Mostrando historial de cambios (últimos $limit eventos)"

    if [ -n "$file_path" ]; then
        log_info "Filtrando por archivo: $file_path"
        sqlite3 -header -column "$INTEGRITY_DB" << EOF
SELECT
    timestamp,
    event_type,
    severity,
    CASE
        WHEN old_hash != new_hash THEN 'Hash cambió'
        WHEN old_hash IS NULL THEN 'Archivo nuevo'
        WHEN new_hash IS NULL THEN 'Archivo borrado'
        ELSE 'Otro cambio'
    END as change_type,
    old_hash,
    new_hash
FROM integrity_events
WHERE file_path LIKE '%$file_path%'
ORDER BY timestamp DESC
LIMIT $limit;
EOF
    else
        sqlite3 -header -column "$INTEGRITY_DB" << EOF
SELECT
    timestamp,
    file_path,
    event_type,
    severity,
    CASE
        WHEN old_hash != new_hash THEN 'Hash cambió'
        WHEN old_hash IS NULL THEN 'Archivo nuevo'
        WHEN new_hash IS NULL THEN 'Archivo borrado'
        ELSE 'Otro cambio'
    END as change_type
FROM integrity_events
ORDER BY timestamp DESC
LIMIT $limit;
EOF
    fi
}

# Función para mostrar estadísticas
show_statistics() {
    log_info "Estadísticas de integridad del sistema"

    echo "=== BASELINES ==="
    sqlite3 -header -column "$INTEGRITY_DB" "SELECT id, baseline_name, created_date, description FROM system_baseline ORDER BY created_date DESC;"

    echo -e "\n=== ARCHIVOS MONITOREADOS ==="
    sqlite3 "$INTEGRITY_DB" "SELECT COUNT(*) as total_files FROM file_integrity WHERE status='active';" | xargs echo "Total archivos:"

    echo -e "\n=== EVENTOS RECIENTES ==="
    sqlite3 -header -column "$INTEGRITY_DB" << EOF
SELECT
    DATE(timestamp) as fecha,
    severity,
    COUNT(*) as cantidad
FROM integrity_events
WHERE timestamp >= date('now', '-7 days')
GROUP BY DATE(timestamp), severity
ORDER BY fecha DESC, severity;
EOF

    echo -e "\n=== ARCHIVOS MÁS MODIFICADOS ==="
    sqlite3 -header -column "$INTEGRITY_DB" << EOF
SELECT
    file_path,
    COUNT(*) as modificaciones
FROM integrity_events
WHERE event_type LIKE '%modified%'
GROUP BY file_path
ORDER BY modificaciones DESC
LIMIT 10;
EOF
}

# Función para limpiar eventos antiguos
cleanup_old_events() {
    local days="${1:-90}"

    log_info "Limpiando eventos anteriores a $days días"

    local deleted_count
    deleted_count=$(sqlite3 "$INTEGRITY_DB" "DELETE FROM integrity_events WHERE timestamp < date('now', '-$days days'); SELECT changes();")

    log_info "Eliminados $deleted_count eventos antiguos"

    # Vacuum para reducir tamaño de DB
    sqlite3 "$INTEGRITY_DB" "VACUUM;"
    log_info "Base de datos optimizada"
}

# Función para verificar estado del sistema
system_status() {
    log_info "Verificando estado del sistema de integridad"

    # Verificar base de datos
    if [ ! -f "$INTEGRITY_DB" ]; then
        log_error "Base de datos no existe: $INTEGRITY_DB"
        return 1
    fi

    # Verificar integridad
    if ! verify_database_integrity; then
        return 1
    fi

    # Verificar monitor en tiempo real
    if [ -f "/var/run/seguridad-soho/integrity_monitor.pid" ]; then
        local pid
        pid=$(cat "/var/run/seguridad-soho/integrity_monitor.pid")
        if kill -0 "$pid" 2>/dev/null; then
            log_info "Monitor en tiempo real: ACTIVO (PID: $pid)"
        else
            log_warn "Monitor en tiempo real: PID file existe pero proceso no responde"
        fi
    else
        log_warn "Monitor en tiempo real: INACTIVO"
    fi

    # Estadísticas rápidas
    local total_files total_events
    total_files=$(sqlite3 "$INTEGRITY_DB" "SELECT COUNT(*) FROM file_integrity WHERE status='active';")
    total_events=$(sqlite3 "$INTEGRITY_DB" "SELECT COUNT(*) FROM integrity_events WHERE timestamp >= date('now', '-1 day');")

    log_info "Archivos monitoreados: $total_files"
    log_info "Eventos en las últimas 24h: $total_events"

    # Verificar archivos críticos
    local missing_critical=0
    while IFS='|' read -r file_path; do
        if [ ! -f "$file_path" ]; then
            ((missing_critical++))
        fi
    done < <(sqlite3 "$INTEGRITY_DB" "SELECT file_path FROM file_integrity WHERE status='active' AND file_path LIKE '/etc/%';")

    if [ $missing_critical -gt 0 ]; then
        log_warn "$missing_critical archivos críticos faltantes"
    else
        log_info "Todos los archivos críticos presentes"
    fi

    log_info "Estado del sistema: OK"
}

# Función principal
main() {
    local action="$1"
    shift

    case "$action" in
        "update-baseline")
            update_baseline "$@"
            ;;
        "verify")
            verify_on_demand
            ;;
        "export")
            export_baseline "$@"
            ;;
        "import")
            import_baseline "$@"
            ;;
        "history")
            show_change_history "$@"
            ;;
        "stats")
            show_statistics
            ;;
        "cleanup")
            cleanup_old_events "$@"
            ;;
        "status")
            system_status
            ;;
        "help"|*)
            echo "Herramienta de gestión de integridad de archivos"
            echo ""
            echo "Uso: $0 <acción> [opciones]"
            echo ""
            echo "Acciones:"
            echo "  update-baseline [nombre] [descripción]  - Actualizar baseline"
            echo "  verify                                 - Verificar integridad bajo demanda"
            echo "  export [archivo] [baseline]            - Exportar baseline"
            echo "  import <archivo>                       - Importar baseline"
            echo "  history [archivo] [límite]             - Mostrar historial de cambios"
            echo "  stats                                  - Mostrar estadísticas"
            echo "  cleanup [días]                         - Limpiar eventos antiguos"
            echo "  status                                 - Verificar estado del sistema"
            echo "  help                                   - Mostrar esta ayuda"
            ;;
    esac
}

# Ejecutar si se llama directamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi