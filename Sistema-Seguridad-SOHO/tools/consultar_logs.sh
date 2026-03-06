#!/bin/bash
# Herramienta para consultar y analizar logs de seguridad SOHO
# Versión: 1.0

# Incluir librería de logging
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/logging.sh"

LOG_DIR="${LOG_DIR:-/var/log/seguridad-soho}"
OUTPUT_CSV="${OUTPUT_CSV:-}"

# Función para mostrar ayuda
show_help() {
    cat << EOF
Herramienta de consulta de logs de Seguridad SOHO

Uso: $0 [opciones]

Opciones:
    -l, --level LEVEL     Filtrar por nivel (ERROR, WARN, INFO, DEBUG)
    -s, --script SCRIPT   Filtrar por script
    -d, --date DATE       Filtrar por fecha (YYYY-MM-DD)
    -f, --from DATE       Desde fecha (YYYY-MM-DD)
    -t, --to DATE         Hasta fecha (YYYY-MM-DD)
    -e, --event EVENT     Filtrar por tipo de evento
    -c, --csv FILE        Exportar a CSV
    --stats               Mostrar estadísticas
    --tail N              Mostrar últimas N entradas
    --grep PATTERN        Buscar patrón en mensajes
    -h, --help            Mostrar esta ayuda

Ejemplos:
    $0 --level ERROR --stats
    $0 --script auditoria_diaria.sh --date 2024-01-15
    $0 --from 2024-01-01 --to 2024-01-31 --csv report.csv
EOF
}

# Función para parsear argumentos
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -l|--level)
                LEVEL_FILTER="$2"
                shift 2
                ;;
            -s|--script)
                SCRIPT_FILTER="$2"
                shift 2
                ;;
            -d|--date)
                DATE_FILTER="$2"
                shift 2
                ;;
            -f|--from)
                DATE_FROM="$2"
                shift 2
                ;;
            -t|--to)
                DATE_TO="$2"
                shift 2
                ;;
            -e|--event)
                EVENT_FILTER="$2"
                shift 2
                ;;
            -c|--csv)
                OUTPUT_CSV="$2"
                shift 2
                ;;
            --stats)
                SHOW_STATS=true
                shift
                ;;
            --tail)
                TAIL_COUNT="$2"
                shift 2
                ;;
            --grep)
                GREP_PATTERN="$2"
                shift 2
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            *)
                echo "Opción desconocida: $1"
                show_help
                exit 1
                ;;
        esac
    done
}

# Función para filtrar logs
filter_logs() {
    local jq_filter="."

    # Filtros
    if [ -n "$LEVEL_FILTER" ]; then
        jq_filter="$jq_filter | select(.level == \"$LEVEL_FILTER\")"
    fi

    if [ -n "$SCRIPT_FILTER" ]; then
        jq_filter="$jq_filter | select(.script == \"$SCRIPT_FILTER\")"
    fi

    if [ -n "$DATE_FILTER" ]; then
        jq_filter="$jq_filter | select(.timestamp | startswith(\"$DATE_FILTER\"))"
    fi

    if [ -n "$DATE_FROM" ]; then
        jq_filter="$jq_filter | select(.timestamp >= \"$DATE_FROM\")"
    fi

    if [ -n "$DATE_TO" ]; then
        jq_filter="$jq_filter | select(.timestamp <= \"$DATE_TO\" + \"T23:59:59Z\")"
    fi

    if [ -n "$EVENT_FILTER" ]; then
        jq_filter="$jq_filter | select(.data.event_type == \"$EVENT_FILTER\")"
    fi

    if [ -n "$GREP_PATTERN" ]; then
        jq_filter="$jq_filter | select(.message | contains(\"$GREP_PATTERN\"))"
    fi

    echo "$jq_filter"
}

# Función para mostrar estadísticas
show_stats() {
    local log_files
    mapfile -t log_files < <(find "$LOG_DIR" -name "*.log" -o -name "*.gz" | sort)

    echo "=== ESTADÍSTICAS DE LOGS ==="
    echo "Directorio: $LOG_DIR"
    echo "Archivos encontrados: ${#log_files[@]}"
    echo ""

    local total_entries=0
    local error_count=0
    local warn_count=0
    local info_count=0
    local debug_count=0

    for log_file in "${log_files[@]}"; do
        if [[ "$log_file" == *.gz ]]; then
            local content
            content=$(zcat "$log_file" 2>/dev/null || echo "")
        else
            local content
            content=$(cat "$log_file" 2>/dev/null || echo "")
        fi

        if [ -n "$content" ]; then
            local entries
            entries=$(echo "$content" | jq -r '.level' 2>/dev/null | wc -l)
            total_entries=$((total_entries + entries))

            error_count=$((error_count + $(echo "$content" | jq -r 'select(.level == "ERROR") | .level' 2>/dev/null | wc -l)))
            warn_count=$((warn_count + $(echo "$content" | jq -r 'select(.level == "WARN") | .level' 2>/dev/null | wc -l)))
            info_count=$((info_count + $(echo "$content" | jq -r 'select(.level == "INFO") | .level' 2>/dev/null | wc -l)))
            debug_count=$((debug_count + $(echo "$content" | jq -r 'select(.level == "DEBUG") | .level' 2>/dev/null | wc -l)))
        fi
    done

    echo "Total de entradas: $total_entries"
    echo "Errores: $error_count"
    echo "Advertencias: $warn_count"
    echo "Información: $info_count"
    echo "Debug: $debug_count"
    echo ""

    # Scripts más activos
    echo "Scripts más activos:"
    for log_file in "${log_files[@]}"; do
        if [[ "$log_file" == *.gz ]]; then
            zcat "$log_file" 2>/dev/null || echo ""
        else
            cat "$log_file" 2>/dev/null || echo ""
        fi
    done | jq -r '.script' 2>/dev/null | sort | uniq -c | sort -nr | head -10

    echo ""

    # Eventos de seguridad
    echo "Eventos de seguridad recientes:"
    for log_file in "${log_files[@]}"; do
        if [[ "$log_file" == *.gz ]]; then
            zcat "$log_file" 2>/dev/null || echo ""
        else
            cat "$log_file" 2>/dev/null || echo ""
        fi
    done | jq -r 'select(.data.event_type) | "\(.timestamp) \(.level) \(.data.event_type): \(.data.details)"' 2>/dev/null | tail -10
}

# Función para exportar a CSV
export_csv() {
    local output_file="$1"
    local jq_filter="$2"

    echo "timestamp,level,script,pid,user,message,event_type,details,severity" > "$output_file"

    for log_file in "${log_files[@]}"; do
        if [[ "$log_file" == *.gz ]]; then
            zcat "$log_file" 2>/dev/null || echo ""
        else
            cat "$log_file" 2>/dev/null || echo ""
        fi
    done | jq -r "$jq_filter | [.timestamp, .level, .script, .pid, .user, .message, (.data.event_type // \"\"), (.data.details // \"\"), (.data.severity // \"\")] | @csv" 2>/dev/null >> "$output_file"

    echo "Exportado a $output_file"
}

# Función principal
main() {
    # Variables
    LEVEL_FILTER=""
    SCRIPT_FILTER=""
    DATE_FILTER=""
    DATE_FROM=""
    DATE_TO=""
    EVENT_FILTER=""
    SHOW_STATS=false
    TAIL_COUNT=""
    GREP_PATTERN=""

    # Parsear argumentos
    parse_args "$@"

    # Encontrar archivos de log
    mapfile -t log_files < <(find "$LOG_DIR" -name "*.log" -o -name "*.gz" | sort -r)

    if [ ${#log_files[@]} -eq 0 ]; then
        echo "No se encontraron archivos de log en $LOG_DIR"
        exit 1
    fi

    # Mostrar estadísticas si solicitado
    if [ "$SHOW_STATS" = true ]; then
        show_stats
        exit 0
    fi

    # Construir filtro jq
    local jq_filter
    jq_filter=$(filter_logs)

    # Procesar logs
    local log_data=""
    for log_file in "${log_files[@]}"; do
        if [[ "$log_file" == *.gz ]]; then
            log_data="$log_data$(zcat "$log_file" 2>/dev/null || echo "")"
        else
            log_data="$log_data$(cat "$log_file" 2>/dev/null || echo "")"
        fi
        log_data="$log_data
"
    done

    # Aplicar filtros y formato
    local result
    result=$(echo "$log_data" | jq "$jq_filter" 2>/dev/null || echo "")

    if [ -n "$TAIL_COUNT" ]; then
        result=$(echo "$result" | jq -s '.' | jq ".[- $TAIL_COUNT :]" | jq -c '.[]')
    fi

    # Exportar a CSV si solicitado
    if [ -n "$OUTPUT_CSV" ]; then
        export_csv "$OUTPUT_CSV" "$jq_filter"
    else
        # Mostrar en formato legible
        echo "$result" | jq -r '"\(.timestamp) [\(.level)] \(.script) (\(.user):\(.pid)): \(.message)"' 2>/dev/null
    fi
}

# Ejecutar función principal
main "$@"