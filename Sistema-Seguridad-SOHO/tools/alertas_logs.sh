#!/bin/bash
# Sistema de alertas basado en patrones de log para Seguridad SOHO
# Versión: 1.0

# Incluir librería de logging
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/logging.sh"

LOG_DIR="${LOG_DIR:-/var/log/seguridad-soho}"
ALERT_CONFIG="${ALERT_CONFIG:-/etc/seguridad-soho/alerts.conf}"

# Configuración por defecto de alertas
ERROR_THRESHOLD=${ERROR_THRESHOLD:-5}  # Errores por minuto
WARN_THRESHOLD=${WARN_THRESHOLD:-10}  # Advertencias por minuto
FAILED_LOGIN_THRESHOLD=${FAILED_LOGIN_THRESHOLD:-3}  # Logins fallidos por IP por minuto

# Función para detectar errores recurrentes
detect_recurring_errors() {
    local time_window=${1:-5}  # minutos
    local threshold=${2:-$ERROR_THRESHOLD}

    log_debug "Verificando errores recurrentes en los últimos $time_window minutos"

    local cutoff_time
    cutoff_time=$(date -u -d "$time_window minutes ago" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-"$time_window"M +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)

    local error_count
    error_count=$(find "$LOG_DIR" -name "*.log" -exec grep -h '"level": "ERROR"' {} \; 2>/dev/null | \
                  jq -r "select(.timestamp > \"$cutoff_time\") | .message" 2>/dev/null | \
                  wc -l)

    if [ "$error_count" -gt "$threshold" ]; then
        log_security_event "recurring_errors" "Detectados $error_count errores en $time_window minutos (umbral: $threshold)" "CRITICAL"
        return 1
    fi

    return 0
}

# Función para detectar umbrales de eventos por minuto
detect_event_thresholds() {
    local time_window=${1:-1}  # minutos

    log_debug "Verificando umbrales de eventos en los últimos $time_window minutos"

    local cutoff_time
    cutoff_time=$(date -u -d "$time_window minutes ago" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-"$time_window"M +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)

    # Contar eventos por nivel
    local error_count warn_count info_count

    error_count=$(find "$LOG_DIR" -name "*.log" -exec grep -h '"level": "ERROR"' {} \; 2>/dev/null | \
                 jq -r "select(.timestamp > \"$cutoff_time\") | .timestamp" 2>/dev/null | wc -l)

    warn_count=$(find "$LOG_DIR" -name "*.log" -exec grep -h '"level": "WARN"' {} \; 2>/dev/null | \
                jq -r "select(.timestamp > \"$cutoff_time\") | .timestamp" 2>/dev/null | wc -l)

    if [ "$error_count" -gt "$ERROR_THRESHOLD" ]; then
        log_security_event "error_threshold_exceeded" "$error_count errores en $time_window minutos (umbral: $ERROR_THRESHOLD)" "CRITICAL"
    fi

    if [ "$warn_count" -gt "$WARN_THRESHOLD" ]; then
        log_security_event "warn_threshold_exceeded" "$warn_count advertencias en $time_window minutos (umbral: $WARN_THRESHOLD)" "WARN"
    fi
}

# Función para detectar ataques de fuerza bruta
detect_brute_force() {
    local time_window=${1:-10}  # minutos

    log_debug "Verificando ataques de fuerza bruta en los últimos $time_window minutos"

    local cutoff_time
    cutoff_time=$(date -u -d "$time_window minutes ago" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-"$time_window"M +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)

    # Buscar IPs con múltiples logins fallidos
    local suspicious_ips
    suspicious_ips=$(find "$LOG_DIR" -name "*auth*.log" -exec grep -h "Failed password" {} \; 2>/dev/null | \
                    jq -r "select(.timestamp > \"$cutoff_time\") | .data.ip // empty" 2>/dev/null | \
                    sort | uniq -c | awk "\$1 > $FAILED_LOGIN_THRESHOLD {print \$2}")

    for ip in $suspicious_ips; do
        local count
        count=$(find "$LOG_DIR" -name "*auth*.log" -exec grep -h "Failed password" {} \; 2>/dev/null | \
               jq -r "select(.timestamp > \"$cutoff_time\" and (.data.ip == \"$ip\")) | .data.ip" 2>/dev/null | wc -l)

        log_security_event "brute_force_attempt" "Posible ataque de fuerza bruta desde IP $ip: $count intentos fallidos en $time_window minutos" "CRITICAL"
    done
}

# Función para correlacionar eventos entre logs
correlate_events() {
    local time_window=${1:-5}  # minutos

    log_debug "Correlacionando eventos entre logs en los últimos $time_window minutos"

    local cutoff_time
    cutoff_time=$(date -u -d "$time_window minutes ago" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-"$time_window"M +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)

    # Buscar patrones de correlación
    # Ejemplo: Error en auth seguido de error en firewall

    local auth_errors firewall_errors

    auth_errors=$(find "$LOG_DIR" -name "*auth*.log" -exec grep -h '"level": "ERROR"' {} \; 2>/dev/null | \
                 jq -r "select(.timestamp > \"$cutoff_time\") | .timestamp" 2>/dev/null | wc -l)

    firewall_errors=$(find "$LOG_DIR" -name "*firewall*.log" -exec grep -h '"level": "ERROR"' {} \; 2>/dev/null | \
                     jq -r "select(.timestamp > \"$cutoff_time\") | .timestamp" 2>/dev/null | wc -l)

    if [ "$auth_errors" -gt 2 ] && [ "$firewall_errors" -gt 2 ]; then
        log_security_event "correlated_attack" "Posible ataque coordinado: $auth_errors errores de auth y $firewall_errors errores de firewall en $time_window minutos" "CRITICAL"
    fi

    # Correlación de recursos altos con errores
    local resource_warnings
    resource_warnings=$(find "$LOG_DIR" -name "*resources*.log" -exec grep -h '"level": "WARN"' {} \; 2>/dev/null | \
                       jq -r "select(.timestamp > \"$cutoff_time\") | .timestamp" 2>/dev/null | wc -l)

    if [ "$resource_warnings" -gt 5 ] && [ "$error_count" -gt 2 ]; then
        log_security_event "resource_correlation" "Recursos altos ($resource_warnings warnings) correlacionados con errores ($error_count) en $time_window minutos" "WARN"
    fi
}

# Función para detectar cambios críticos en integridad de archivos
detect_integrity_changes() {
    local time_window=${1:-60}  # minutos

    log_debug "Verificando cambios críticos de integridad en los últimos $time_window minutos"

    local cutoff_time
    cutoff_time=$(date -u -d "$time_window minutes ago" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-"$time_window"M +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)

    # Buscar eventos críticos de integridad
    local critical_integrity_events
    critical_integrity_events=$(find "$LOG_DIR" -name "*integrity*.log" -exec grep -h '"level": "SECURITY"' {} \; 2>/dev/null | \
                              jq -r "select(.timestamp > \"$cutoff_time\" and (.data.severity == \"CRITICAL\")) | .message" 2>/dev/null)

    local critical_count
    critical_count=$(echo "$critical_integrity_events" | wc -l)

    if [ "$critical_count" -gt 0 ]; then
        log_security_event "integrity_critical_changes" "Detectados $critical_count cambios críticos en integridad de archivos" "CRITICAL"
        # Incluir detalles en el log
        echo "$critical_integrity_events" | while read -r event; do
            log_security_event "integrity_detail" "$event" "CRITICAL"
        done
    fi

    # Buscar eventos de advertencia de integridad
    local warning_integrity_events
    warning_integrity_events=$(find "$LOG_DIR" -name "*integrity*.log" -exec grep -h '"level": "SECURITY"' {} \; 2>/dev/null | \
                              jq -r "select(.timestamp > \"$cutoff_time\" and (.data.severity == \"WARNING\")) | .message" 2>/dev/null)

    local warning_count
    warning_count=$(echo "$warning_integrity_events" | wc -l)

    if [ "$warning_count" -gt 3 ]; then  # Umbral para warnings
        log_security_event "integrity_warning_changes" "Detectados $warning_count cambios de advertencia en integridad de archivos" "WARNING"
    fi
}

# Función para enviar alertas por email (si está configurado)
send_email_alert() {
    local subject="$1"
    local message="$2"

    if [ -f "/etc/seguridad-soho/.env" ]; then
        source "/etc/seguridad-soho/.env" 2>/dev/null

        if [ -n "$ALERT_EMAIL" ] && [ -n "$SMTP_SERVER" ]; then
            echo "$message" | mail -s "$subject" "$ALERT_EMAIL" 2>/dev/null || \
            log_warn "No se pudo enviar alerta por email"
        fi
    fi
}

# Función para generar reporte semanal de integridad
weekly_integrity_report() {
    log_info "Generando reporte semanal de integridad"

    local week_start
    week_start=$(date -u -d "7 days ago" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-7d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)

    # Estadísticas de integridad de la semana
    local total_checks critical_changes warning_changes missing_files
    total_checks=$(find "$LOG_DIR" -name "*integrity*.log" -exec grep -h '"event": "integrity_check_summary"' {} \; 2>/dev/null | \
                  jq -r "select(.timestamp > \"$week_start\") | .message" 2>/dev/null | wc -l)

    critical_changes=$(find "$LOG_DIR" -name "*integrity*.log" -exec grep -h '"level": "SECURITY"' {} \; 2>/dev/null | \
                      jq -r "select(.timestamp > \"$week_start\" and (.data.severity == \"CRITICAL\")) | .message" 2>/dev/null | wc -l)

    warning_changes=$(find "$LOG_DIR" -name "*integrity*.log" -exec grep -h '"level": "SECURITY"' {} \; 2>/dev/null | \
                     jq -r "select(.timestamp > \"$week_start\" and (.data.severity == \"WARNING\")) | .message" 2>/dev/null | wc -l)

    missing_files=$(find "$LOG_DIR" -name "*integrity*.log" -exec grep -h '"event": "file_missing"' {} \; 2>/dev/null | \
                   jq -r "select(.timestamp > \"$week_start\") | .data.file_path" 2>/dev/null | sort | uniq | wc -l)

    # Crear reporte
    local report="=== REPORTE SEMANAL DE INTEGRIDAD ===
Periodo: $(date -u -d "$week_start" +%Y-%m-%d) a $(date +%Y-%m-%d)

Verificaciones realizadas: $total_checks
Cambios críticos detectados: $critical_changes
Cambios de advertencia: $warning_changes
Archivos faltantes únicos: $missing_files

Estado general: $([ $critical_changes -gt 0 ] && echo "CRÍTICO" || [ $warning_changes -gt 5 ] && echo "ADVERTENCIA" || echo "NORMAL")
"

    # Archivos más modificados
    local top_modified
    top_modified=$(find "$LOG_DIR" -name "*integrity*.log" -exec grep -h '"event": "file_modified"' {} \; 2>/dev/null | \
                  jq -r "select(.timestamp > \"$week_start\") | .data.file_path" 2>/dev/null | \
                  sort | uniq -c | sort -nr | head -5 | \
                  awk '{print $2 ": " $1 " cambios"}')

    if [ -n "$top_modified" ]; then
        report="$report

Archivos más modificados:
$top_modified"
    fi

    # Enviar reporte por email si está configurado
    send_email_alert "Reporte Semanal de Integridad - $(date +%Y-%m-%d)" "$report"

    # Log del reporte
    log_info "Reporte semanal generado y enviado"
    log_debug "$report"
}

# Función principal
main() {
    local action="${1:-check}"

    case "$action" in
        "check")
            log_info "Iniciando verificación de alertas"

            # Verificar errores recurrentes
            detect_recurring_errors

            # Verificar umbrales de eventos
            detect_event_thresholds

            # Verificar ataques de fuerza bruta
            detect_brute_force

            # Correlacionar eventos
            correlate_events

            # Verificar alertas críticas
            check_critical_alerts

            # Verificar cambios de integridad
            detect_integrity_changes

            log_info "Verificación de alertas completada"
            ;;
        "weekly-report")
            weekly_integrity_report
            ;;
        *)
            echo "Uso: $0 {check|weekly-report}"
            exit 1
            ;;
    esac
}

# Ejecutar si se llama directamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi