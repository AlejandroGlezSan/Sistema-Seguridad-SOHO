#!/bin/bash
# Librería unificada de manejo de errores para scripts de seguridad SOHO
# Compatible con bash 4+
# Versión: 1.0

# Códigos de salida estandarizados
readonly ERROR_GENERAL=1
readonly ERROR_CONFIG=2
readonly ERROR_PERMISOS=3
readonly ERROR_DEPENDENCIAS=4
readonly ERROR_RED=5
readonly ERROR_VALIDACION=6
readonly ERROR_LIMPIEZA=7

# Variables globales
DEBUG_LEVEL=${DEBUG_LEVEL:-0}  # 0=off, 1=warn, 2=info, 3=debug
LOG_TO_SYSLOG=${LOG_TO_SYSLOG:-true}
SCRIPT_NAME="${BASH_SOURCE[-1]##*/}"
TEMP_FILES=()  # Array para archivos temporales a limpiar

# Función para registrar archivos temporales para limpieza automática
# Uso: register_temp_file "/tmp/tempfile"
register_temp_file() {
    local file="$1"
    TEMP_FILES+=("$file")
}

# Función de limpieza automática (llamada por trap)
cleanup_on_error() {
    local exit_code=$?
    local signal=${1:-}

    # Limpiar archivos temporales
    for file in "${TEMP_FILES[@]}"; do
        if [ -f "$file" ]; then
            rm -f "$file" 2>/dev/null || true
        elif [ -d "$file" ]; then
            rm -rf "$file" 2>/dev/null || true
        fi
    done

    # Log del error si no fue exit normal
    if [ $exit_code -ne 0 ] && [ "$signal" != "EXIT" ]; then
        local context
        context=$(get_error_context)
        error_exit "Script terminó con error (código: $exit_code, señal: $signal). $context" $exit_code
    fi
}

# Configurar traps
trap 'cleanup_on_error ERR' ERR
trap 'cleanup_on_error EXIT' EXIT
trap 'cleanup_on_error TERM' TERM
trap 'cleanup_on_error INT' INT

# Función para obtener contexto del error
get_error_context() {
    local frame=1
    local context=""

    # Obtener información del stack trace
    while [ $frame -lt ${#FUNCNAME[@]} ]; do
        if [ "${FUNCNAME[$frame]}" != "error_exit" ] && [ "${FUNCNAME[$frame]}" != "get_error_context" ]; then
            context="${context}En ${FUNCNAME[$frame]}() línea ${BASH_LINENO[$((frame-1))]}: "
            break
        fi
        ((frame++))
    done

    echo "$context"
}

# Función para salir con error
# Uso: error_exit "mensaje" [codigo_salida] [sugerencia]
error_exit() {
    local message="$1"
    local exit_code=${2:-$ERROR_GENERAL}
    local suggestion="$3"

    local context
    context=$(get_error_context)

    local full_message="$SCRIPT_NAME: ERROR: $message"
    [ -n "$context" ] && full_message="$full_message $context"
    [ -n "$suggestion" ] && full_message="$full_message Sugerencia: $suggestion"

    # Log a stderr
    echo "$full_message" >&2

    # Log a syslog si está habilitado
    if [ "$LOG_TO_SYSLOG" = true ]; then
        logger -t "$SCRIPT_NAME" -p user.err "$full_message"
    fi

    # Limpiar y salir
    cleanup_on_error "EXIT"
    exit "$exit_code"
}

# Función para advertencias
# Uso: warn "mensaje" [sugerencia]
warn() {
    local message="$1"
    local suggestion="$2"

    local full_message="$SCRIPT_NAME: ADVERTENCIA: $message"
    [ -n "$suggestion" ] && full_message="$full_message Sugerencia: $suggestion"

    echo "$full_message" >&2

    if [ "$LOG_TO_SYSLOG" = true ]; then
        logger -t "$SCRIPT_NAME" -p user.warning "$full_message"
    fi
}

# Función para debug/logs condicionales
# Uso: debug nivel "mensaje"
# Niveles: 1=warn, 2=info, 3=debug
debug() {
    local level=$1
    local message="$2"

    if [ "$DEBUG_LEVEL" -ge "$level" ]; then
        local level_name
        case $level in
            1) level_name="WARN" ;;
            2) level_name="INFO" ;;
            3) level_name="DEBUG" ;;
            *) level_name="LOG" ;;
        esac

        local full_message="$SCRIPT_NAME: $level_name: $message"
        echo "$full_message" >&2

        if [ "$LOG_TO_SYSLOG" = true ]; then
            logger -t "$SCRIPT_NAME" -p user.info "$full_message"
        fi
    fi
}

# Función para reintentos en operaciones de red
# Uso: retry max_attempts comando [args...]
retry() {
    local max_attempts=$1
    shift
    local attempt=1
    local exit_code=0

    while [ $attempt -le $max_attempts ]; do
        debug 2 "Intento $attempt/$max_attempts: $@"
        "$@" && return 0

        exit_code=$?
        debug 1 "Intento $attempt falló (código: $exit_code)"

        if [ $attempt -lt $max_attempts ]; then
            local delay=$((attempt * 2))  # Backoff exponencial simple
            debug 2 "Esperando ${delay}s antes del siguiente intento..."
            sleep $delay
        fi

        ((attempt++))
    done

    error_exit "Comando falló después de $max_attempts intentos: $*" $exit_code
}

# Función para validar pre-requisitos
# Uso: validate_prerequisites
validate_prerequisites() {
    debug 2 "Validando pre-requisitos..."

    # Verificar que somos root si es necesario
    if [ "$EUID" -ne 0 ]; then
        warn "Script ejecutándose sin privilegios de root" "Ejecutar con sudo si es necesario"
    fi

    # Verificar bash versión
    if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
        error_exit "Requiere bash 4+ (versión actual: ${BASH_VERSINFO[0]})" $ERROR_DEPENDENCIAS
    fi

    # Verificar comandos críticos
    local critical_commands=("logger" "mktemp" "grep" "sed")
    for cmd in "${critical_commands[@]}"; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            error_exit "Comando crítico no encontrado: $cmd" $ERROR_DEPENDENCIAS
        fi
    done

    debug 2 "Pre-requisitos validados correctamente"
}

# Función para mostrar ayuda de códigos de error
# Uso: show_error_codes
show_error_codes() {
    cat << EOF
Códigos de salida del sistema de seguridad SOHO:
$ERROR_GENERAL - Error general
$ERROR_CONFIG - Error de configuración
$ERROR_PERMISOS - Error de permisos
$ERROR_DEPENDENCIAS - Dependencias faltantes
$ERROR_RED - Error de conectividad de red
$ERROR_VALIDACION - Error de validación
$ERROR_LIMPIEZA - Error en limpieza de recursos
EOF
}

# Inicializar validación de pre-requisitos
validate_prerequisites