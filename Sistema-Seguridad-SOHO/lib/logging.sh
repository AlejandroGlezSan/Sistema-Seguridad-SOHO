#!/bin/bash
# Librería de logging centralizado para Sistema de Seguridad SOHO
# Compatible con bash 4+
# Versión: 1.0

# Configuración de logging
LOG_DIR="${LOG_DIR:-/var/log/seguridad-soho}"
LOG_FILE="${LOG_FILE:-$LOG_DIR/seguridad.log}"
MAX_LOG_SIZE=${MAX_LOG_SIZE:-10485760}  # 10MB en bytes
LOG_LEVEL=${LOG_LEVEL:-3}  # 1=ERROR, 2=WARN, 3=INFO, 4=DEBUG
LOG_TO_SYSLOG=${LOG_TO_SYSLOG:-true}
LOG_TO_FILE=${LOG_TO_FILE:-true}
LOG_COMPRESS_OLD=${LOG_COMPRESS_OLD:-true}

# Crear directorio de logs si no existe
mkdir -p "$LOG_DIR" 2>/dev/null || true

# Función para obtener timestamp ISO 8601
get_timestamp() {
    date -u +"%Y-%m-%dT%H:%M:%SZ"
}

# Función para rotar logs si exceden el tamaño máximo
rotate_log() {
    if [ ! -f "$LOG_FILE" ]; then
        return 0
    fi

    local current_size
    current_size=$(stat -f%z "$LOG_FILE" 2>/dev/null || stat -c%s "$LOG_FILE" 2>/dev/null || echo 0)

    if [ "$current_size" -gt "$MAX_LOG_SIZE" ]; then
        local timestamp
        timestamp=$(date +%Y%m%d_%H%M%S)
        local rotated_file="${LOG_FILE}.${timestamp}"

        mv "$LOG_FILE" "$rotated_file"

        if [ "$LOG_COMPRESS_OLD" = true ]; then
            gzip "$rotated_file" &
        fi

        # Mantener solo los últimos 10 logs comprimidos
        ls -t "${LOG_FILE}".*.gz 2>/dev/null | tail -n +11 | xargs rm -f 2>/dev/null || true

        return 0
    fi
}

# Función base para logging
# Uso: _log "level" "message" [data_json]
_log() {
    local level="$1"
    local message="$2"
    local data="${3:-}"

    # Verificar si el nivel está habilitado
    local level_num
    case "$level" in
        ERROR) level_num=1 ;;
        WARN) level_num=2 ;;
        INFO) level_num=3 ;;
        DEBUG) level_num=4 ;;
        *) level_num=3 ;;
    esac

    if [ "$level_num" -gt "$LOG_LEVEL" ]; then
        return 0
    fi

    local timestamp
    timestamp=$(get_timestamp)

    local script_name="${SCRIPT_NAME:-${BASH_SOURCE[-1]##*/}}"
    local pid="${PID:-$$}"
    local user="${USER:-$(whoami)}"

    # Construir JSON
    local json_log
    json_log=$(cat <<EOF
{
  "timestamp": "$timestamp",
  "level": "$level",
  "script": "$script_name",
  "pid": $pid,
  "user": "$user",
  "message": "$message"
EOF
)

    if [ -n "$data" ]; then
        json_log="$json_log,
  \"data\": $data"
    fi

    json_log="$json_log
}"

    # Rotar si necesario
    rotate_log

    # Escribir a archivo
    if [ "$LOG_TO_FILE" = true ]; then
        echo "$json_log" >> "$LOG_FILE"
    fi

    # Escribir a syslog
    if [ "$LOG_TO_SYSLOG" = true ]; then
        local syslog_priority
        case "$level" in
            ERROR) syslog_priority="user.err" ;;
            WARN) syslog_priority="user.warning" ;;
            INFO) syslog_priority="user.info" ;;
            DEBUG) syslog_priority="user.debug" ;;
            *) syslog_priority="user.info" ;;
        esac

        logger -t "seguridad-soho" -p "$syslog_priority" "$message"
    fi

    # Para DEBUG e INFO, también mostrar en stderr si no es producción
    if [ "$level_num" -ge 3 ] && [ "${DEBUG_MODE:-false}" = true ]; then
        echo "[$level] $message" >&2
    fi
}

# Funciones públicas de logging
log_error() {
    local message="$1"
    local data="${2:-}"
    _log "ERROR" "$message" "$data"
}

log_warn() {
    local message="$1"
    local data="${2:-}"
    _log "WARN" "$message" "$data"
}

log_info() {
    local message="$1"
    local data="${2:-}"
    _log "INFO" "$message" "$data"
}

log_debug() {
    local message="$1"
    local data="${2:-}"
    _log "DEBUG" "$message" "$data"
}

# Función para loggear entrada a función
log_function_entry() {
    local function_name="${FUNCNAME[1]}"
    log_debug "Entrando a función: $function_name"
}

# Función para loggear salida de función
log_function_exit() {
    local function_name="${FUNCNAME[1]}"
    local exit_code="${1:-0}"
    log_debug "Saliendo de función: $function_name (código: $exit_code)"
}

# Función para loggear eventos de seguridad
log_security_event() {
    local event_type="$1"
    local details="$2"
    local severity="${3:-INFO}"

    local data
    data=$(cat <<EOF
{
  "event_type": "$event_type",
  "details": "$details",
  "severity": "$severity"
}
EOF
)

    case "$severity" in
        CRITICAL|ERROR) log_error "Evento de seguridad: $event_type - $details" "$data" ;;
        WARN) log_warn "Evento de seguridad: $event_type - $details" "$data" ;;
        *) log_info "Evento de seguridad: $event_type - $details" "$data" ;;
    esac
}

# Función para inicializar logging
init_logging() {
    log_info "Sistema de logging inicializado" "{\"log_dir\": \"$LOG_DIR\", \"log_file\": \"$LOG_FILE\", \"max_size\": $MAX_LOG_SIZE}"
}

# Inicializar al cargar
init_logging