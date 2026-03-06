#!/bin/bash
# Monitor de integridad en tiempo real usando inotify
# Versión: 1.0

# Incluir librería de logging
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/logging.sh"

# Configuración
INTEGRITY_DB="/var/lib/seguridad-soho/integridad.db"
MONITORED_DIR="/etc"
PID_FILE="/var/run/seguridad-soho/integrity_monitor.pid"

# Archivos críticos que requieren alerta inmediata
CRITICAL_PATTERNS=(
    "fail2ban/*"
    "clamav/*"
    "iptables.rules"
    "sudoers"
    "sudoers.d/*"
    "passwd"
    "shadow"
    "group"
)

# Función para verificar si archivo es crítico
is_critical_file() {
    local file="$1"

    for pattern in "${CRITICAL_PATTERNS[@]}"; do
        if [[ "$file" =~ $pattern ]]; then
            return 0
        fi
    done
    return 1
}

# Función para manejar evento de archivo
handle_file_event() {
    local event="$1"
    local file="$2"

    # Solo procesar eventos relevantes
    case "$event" in
        "MODIFY"|"CREATE"|"DELETE"|"MOVED_TO"|"MOVED_FROM")
            ;;
        *)
            return 0
            ;;
    esac

    local full_path="$MONITORED_DIR/$file"

    # Verificar si está en baseline
    local in_baseline
    in_baseline=$(sqlite3 "$INTEGRITY_DB" "SELECT COUNT(*) FROM file_integrity WHERE file_path='$full_path' AND status='active';")

    if [ "$in_baseline" -eq 0 ]; then
        # Archivo no en baseline, solo loggear si es crítico
        if is_critical_file "$file"; then
            log_security_event "new_critical_file" "Nuevo archivo crítico detectado: $full_path" "WARNING"
        fi
        return 0
    fi

    # Verificar integridad
    local expected_hash
    expected_hash=$(sqlite3 "$INTEGRITY_DB" "SELECT sha256_hash FROM file_integrity WHERE file_path='$full_path';")

    if [ -f "$full_path" ]; then
        local current_hash
        current_hash=$(sha256sum "$full_path" 2>/dev/null | cut -d' ' -f1)

        if [ "$current_hash" != "$expected_hash" ]; then
            local severity="WARNING"
            if is_critical_file "$file"; then
                severity="CRITICAL"
            fi

            log_security_event "realtime_integrity_change" "Cambio detectado en tiempo real: $full_path ($event)" "$severity"

            # Registrar evento
            sqlite3 "$INTEGRITY_DB" "INSERT INTO integrity_events (file_path, event_type, old_hash, new_hash, severity) VALUES ('$full_path', 'realtime_$event', '$expected_hash', '$current_hash', '$severity');"

            # Actualizar hash en DB
            local metadata
            metadata=$(stat -c"%s|%Y" "$full_path" 2>/dev/null || echo "0|0")
            IFS='|' read -r size mtime <<< "$metadata"

            sqlite3 "$INTEGRITY_DB" "UPDATE file_integrity SET sha256_hash='$current_hash', file_size=$size, mtime=$mtime, last_check=CURRENT_TIMESTAMP WHERE file_path='$full_path';"
        fi
    else
        # Archivo borrado
        local severity="WARNING"
        if is_critical_file "$file"; then
            severity="CRITICAL"
        fi

        log_security_event "realtime_file_deleted" "Archivo borrado en tiempo real: $full_path" "$severity"
        sqlite3 "$INTEGRITY_DB" "INSERT INTO integrity_events (file_path, event_type, old_hash, severity) VALUES ('$full_path', 'realtime_deleted', '$expected_hash', '$severity');"
    fi
}

# Función para verificar dependencias
check_dependencies() {
    if ! command -v inotifywait >/dev/null 2>&1; then
        log_error "inotifywait no está instalado. Instale inotify-tools"
        exit 1
    fi

    if ! command -v sqlite3 >/dev/null 2>&1; then
        log_error "sqlite3 no está instalado"
        exit 1
    fi
}

# Función para iniciar monitor
start_monitor() {
    log_info "Iniciando monitor de integridad en tiempo real"

    # Verificar que no esté ya ejecutándose
    if [ -f "$PID_FILE" ]; then
        local existing_pid
        existing_pid=$(cat "$PID_FILE")
        if kill -0 "$existing_pid" 2>/dev/null; then
            log_error "Monitor ya está ejecutándose (PID: $existing_pid)"
            exit 1
        else
            log_warn "Eliminando PID file obsoleto"
            rm -f "$PID_FILE"
        fi
    fi

    # Crear directorio para PID
    mkdir -p "$(dirname "$PID_FILE")"

    # Guardar PID
    echo $$ > "$PID_FILE"

    log_info "Monitor iniciado (PID: $$). Monitoreando: $MONITORED_DIR"

    # Monitorear con inotify
    inotifywait -m -r -e modify,create,delete,move "$MONITORED_DIR" --format '%e %f' | while read -r event file; do
        handle_file_event "$event" "$file"
    done
}

# Función para detener monitor
stop_monitor() {
    log_info "Deteniendo monitor de integridad"

    if [ -f "$PID_FILE" ]; then
        local pid
        pid=$(cat "$PID_FILE")
        if kill -TERM "$pid" 2>/dev/null; then
            log_info "Monitor detenido (PID: $pid)"
        else
            log_warn "No se pudo detener el monitor (PID: $pid)"
        fi
        rm -f "$PID_FILE"
    else
        log_warn "No se encontró archivo PID del monitor"
    fi
}

# Función para verificar estado
status_monitor() {
    if [ -f "$PID_FILE" ]; then
        local pid
        pid=$(cat "$PID_FILE")
        if kill -0 "$pid" 2>/dev/null; then
            log_info "Monitor ejecutándose (PID: $pid)"
            return 0
        else
            log_warn "PID file existe pero proceso no está ejecutándose"
            return 1
        fi
    else
        log_info "Monitor no está ejecutándose"
        return 1
    fi
}

# Función principal
main() {
    local action="${1:-start}"

    check_dependencies

    case "$action" in
        "start")
            start_monitor
            ;;
        "stop")
            stop_monitor
            ;;
        "restart")
            stop_monitor
            sleep 2
            start_monitor
            ;;
        "status")
            status_monitor
            ;;
        *)
            log_error "Acción no reconocida: $action"
            echo "Uso: $0 {start|stop|restart|status}"
            exit 1
            ;;
    esac
}

# Ejecutar si se llama directamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi