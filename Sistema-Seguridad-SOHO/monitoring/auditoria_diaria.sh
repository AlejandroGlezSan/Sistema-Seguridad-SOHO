#!/bin/bash
# Script de auditoría diaria de seguridad
# Versión: 1.1
# Fecha: 2024

# Incluir librería de logging
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/logging.sh"

LOG_DIR="/var/log/seguridad-soho/monitoreo"
REPORT_FILE="$LOG_DIR/auditoria-$(date +%Y%m%d).txt"

# Función para cargar configuración desde .env
load_config() {
    # Valores por defecto
    ALERT_EMAIL="${ALERT_EMAIL:-admin@localhost}"
    SMTP_SERVER="${SMTP_SERVER:-}"
    SMTP_PORT="${SMTP_PORT:-587}"
    SMTP_USER="${SMTP_USER:-}"
    SMTP_PASSWORD="${SMTP_PASSWORD:-}"
    TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}"
    TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID:-}"
    SLACK_WEBHOOK_URL="${SLACK_WEBHOOK_URL:-}"

    # Cargar desde archivo .env si existe
    ENV_FILE="/etc/seguridad-soho/.env"
    if [ -f "$ENV_FILE" ]; then
        source "$ENV_FILE"
        log_info "Configuración cargada desde $ENV_FILE"
    else
        debug 2 "Archivo $ENV_FILE no encontrado, usando valores por defecto"
    fi
}

# Cargar configuración
load_config

# Crear directorio si no existe
mkdir -p "$LOG_DIR"

# Función para escribir reporte
write_report() {
    log_info "AUDITORIA: $1"
}

# Función para verificar integridad de archivos
check_file_integrity() {
    write_report "=== VERIFICACIÓN DE INTEGRIDAD DE ARCHIVOS ==="

    if validate_command "bash"; then
        local integrity_script="$SCRIPT_DIR/verificar_integridad.sh"
        if [ -f "$integrity_script" ]; then
            log_info "Ejecutando verificación de integridad"
            bash "$integrity_script" verify
            write_report "Verificación de integridad completada"
        else
            log_warn "Script de integridad no encontrado: $integrity_script"
            write_report "ADVERTENCIA: Script de integridad no disponible"
        fi
    else
        write_report "ERROR: No se puede ejecutar verificación de integridad"
    fi
}

# Iniciar reporte
write_report "=========================================="
write_report "AUDITORÍA DIARIA DE SEGURIDAD - $(date)"
write_report "=========================================="
write_report ""

# 1. Verificar intentos de login fallidos
write_report "1. INTENTOS DE LOGIN FALLIDOS"
write_report "------------------------------"
if validate_file_exists "/var/log/auth.log"; then
    grep "Failed password" /var/log/auth.log 2>/dev/null | tail -20 | while read line; do write_report "LOGIN_FALLIDO: $line"; done
else
    write_report "Archivo /var/log/auth.log no encontrado o no legible"
fi
write_report ""

# 2. Verificar IPs bloqueadas por Fail2Ban
write_report "2. IPS BLOQUEADAS POR FAIL2BAN"
write_report "-------------------------------"
if validate_command fail2ban-client; then
    fail2ban-client status 2>/dev/null | grep "Jail list" | cut -d: -f2 | tr ',' '\n' | while read jail; do
        if [ ! -z "$jail" ]; then
            jail=$(echo "$jail" | xargs) # Trim whitespace
            if [ ! -z "$jail" ]; then
                echo "Jail: $jail" >> "$REPORT_FILE"
                fail2ban-client status "$jail" 2>/dev/null | grep "Banned IP list" | sed 's/.*Banned IP list://' >> "$REPORT_FILE" 2>/dev/null
            fi
        fi
    done
else
    write_report "Fail2Ban no está disponible"
fi
write_report ""

# 3. Verificar procesos sospechosos
write_report "3. PROCESOS SOSPECHOSOS"
write_report "-----------------------"
ps auxf 2>/dev/null | grep -E "(nc|netcat|nmap|nikto|hydra|medusa|sqlmap|nikto|john)" | grep -v grep | head -20 >> "$REPORT_FILE"
if [ $? -ne 0 ]; then
    write_report "No se encontraron procesos sospechosos"
fi
write_report ""

# 4. Verificar puertos abiertos
write_report "4. PUERTOS ABIERTOS"
write_report "-------------------"
if validate_command netstat; then
    netstat -tulpn 2>/dev/null | grep LISTEN | head -20 | while read line; do write_report "PUERTO: $line"; done
elif validate_command ss; then
    ss -tulpn 2>/dev/null | grep LISTEN | head -20 | while read line; do write_report "PUERTO: $line"; done
else
    write_report "Comando netstat/ss no disponible"
fi
write_report ""

# 5. Verificar conexiones establecidas
write_report "5. CONEXIONES ESTABLECIDAS"
write_report "--------------------------"
if validate_command ss; then
    ss -tunap 2>/dev/null | grep ESTAB | head -20 >> "$REPORT_FILE"
elif validate_command netstat; then
    netstat -tunap 2>/dev/null | grep ESTAB | head -20 >> "$REPORT_FILE"
fi
write_report ""

# 6. Verificar cambios en archivos críticos
write_report "6. ARCHIVOS CRÍTICOS MODIFICADOS EN LAS ÚLTIMAS 24H"
write_report "----------------------------------------------------"
find /etc -type f -mtime -1 -exec ls -la {} \; 2>/dev/null | head -20 >> "$REPORT_FILE"
if [ $? -ne 0 ]; then
    write_report "No se encontraron archivos modificados en /etc"
fi
write_report ""

# 7. Verificar logs de ClamAV
write_report "7. DETECCIONES DE CLAMAV (Últimas 24h)"
write_report "--------------------------------------"
if [ -f "/var/log/clamav/clamav.log" ]; then
    grep "FOUND" /var/log/clamav/clamav.log 2>/dev/null | tail -20 >> "$REPORT_FILE"
else
    write_report "Archivo /var/log/clamav/clamav.log no encontrado"
fi
write_report ""

# 8. Verificar reglas de iptables
write_report "8. REGLAS DE IPTABLES"
write_report "---------------------"
if validate_command iptables; then
    iptables -L -n -v 2>/dev/null | head -30 >> "$REPORT_FILE"
else
    write_report "iptables no está instalado"
fi
write_report ""

# 9. Verificar espacio en disco
write_report "9. ESPACIO EN DISCO"
write_report "-------------------"
df -h 2>/dev/null | grep -E "^/dev/" >> "$REPORT_FILE"
write_report ""

# 10. Verificar últimos logins
write_report "10. ÚLTIMOS LOGINS"
write_report "------------------"
if validate_command last; then
    last -n 20 2>/dev/null >> "$REPORT_FILE"
else
    write_report "Comando last no disponible"
fi
write_report ""

# 11. Verificar servicios de seguridad
write_report "11. ESTADO DE SERVICIOS DE SEGURIDAD"
write_report "------------------------------------"
services=("fail2ban" "clamav-daemon" "clamav-freshclam" "ssh")
for service in "${services[@]}"; do
    if systemctl is-active --quiet "$service" 2>/dev/null; then
        echo "$service: ACTIVO" >> "$REPORT_FILE"
    else
        echo "$service: INACTIVO" >> "$REPORT_FILE"
    fi
done
write_report ""

# 12. Verificar intentos de sudo
write_report "12. INTENTOS DE SUDO (Últimas 24h)"
write_report "----------------------------------"
if validate_file_exists "/var/log/auth.log"; then
    grep "sudo" /var/log/auth.log 2>/dev/null | grep -E "(COMMAND|FAILED)" | tail -10 >> "$REPORT_FILE"
fi
write_report ""

# 14. Verificar integridad de archivos
check_file_integrity
write_report ""

# Contar alertas para el resumen
TOTAL_ALERTAS=0
if [ -f "$REPORT_FILE" ]; then
    FAILED_COUNT=$(grep -c "Failed password" "$REPORT_FILE" 2>/dev/null || echo 0)
    FOUND_COUNT=$(grep -c "FOUND" "$REPORT_FILE" 2>/dev/null || echo 0)
    BANNED_COUNT=$(grep -c "Banned IP" "$REPORT_FILE" 2>/dev/null || echo 0)
    INTEGRITY_ALERTS=$(grep -c "CRÍTICO\|ADVERTENCIA" "$REPORT_FILE" 2>/dev/null || echo 0)
    TOTAL_ALERTAS=$((FAILED_COUNT + FOUND_COUNT + BANNED_COUNT + INTEGRITY_ALERTS))
fi

# Resumen
write_report "=========================================="
write_report "RESUMEN DE ALERTAS"
write_report "=========================================="
write_report "Intentos fallidos: $FAILED_COUNT"
write_report "Virus detectados: $FOUND_COUNT"
write_report "IPs baneadas: $BANNED_COUNT"
write_report "Alertas de integridad: $INTEGRITY_ALERTS"
write_report "Total alertas: $TOTAL_ALERTAS"
write_report "=========================================="
write_report "FIN DE AUDITORÍA - $(date)"
write_report "=========================================="

# Enviar reporte por email si hay alertas y mail está disponible
if [ -s "$REPORT_FILE" ] && validate_command mail; then
    # Buscar alertas críticas
    ALERTAS_CRITICAS=$(grep -E "(Failed password|FOUND|Banned IP list)" "$REPORT_FILE" | head -20)
    
    if [ ! -z "$ALERTAS_CRITICAS" ]; then
        {
            echo "Se han detectado alertas críticas en la auditoría de hoy:"
            echo ""
            echo "$ALERTAS_CRITICAS"
            echo ""
            echo "Reporte completo disponible en: $REPORT_FILE"
        } | mail -s "🔴 ALERTA CRÍTICA: Auditoría de Seguridad - $(date +%Y-%m-%d)" "$ALERT_EMAIL" 2>/dev/null
    elif [ "$TOTAL_ALERTAS" -gt 0 ]; then
        {
            echo "Resumen de auditoría de seguridad:"
            echo ""
            echo "Intentos fallidos: $FAILED_COUNT"
            echo "Virus detectados: $FOUND_COUNT"
            echo "IPs baneadas: $BANNED_COUNT"
            echo ""
            echo "Reporte completo disponible en: $REPORT_FILE"
        } | mail -s "📊 Reporte de Auditoría - $(date +%Y-%m-%d)" "$ALERT_EMAIL" 2>/dev/null
    fi
    
    # Mantener solo los últimos 30 reportes
    find "$LOG_DIR" -name "auditoria-*.txt" -type f -mtime +30 -delete 2>/dev/null
fi

# Mostrar resultado en consola
echo "Auditoría completada. Reporte guardado en: $REPORT_FILE"
echo "Total de alertas detectadas: $TOTAL_ALERTAS"

# Salir con código según alertas
if [ "$TOTAL_ALERTAS" -gt 0 ]; then
    exit 1  # Alertas encontradas
else
    exit 0  # Todo OK
fi