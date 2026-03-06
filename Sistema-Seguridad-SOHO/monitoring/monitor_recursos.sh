#!/bin/bash
# Script de monitoreo de recursos del sistema
# Versión: 1.0

# Incluir librería de manejo de errores
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/error_handling.sh"

LOG_FILE="/var/log/seguridad-soho/monitoreo/recursos.log"
ALERT_LOG="/var/log/seguridad-soho/monitoreo/alertas.log"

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
        debug 2 "Configuración cargada desde $ENV_FILE"
    else
        debug 2 "Archivo $ENV_FILE no encontrado, usando valores por defecto"
    fi
}

# Cargar configuración
load_config

# Umbrales de alerta
CPU_THRESHOLD=80
MEM_THRESHOLD=90
DISK_THRESHOLD=85
INODES_THRESHOLD=80
LOAD_THRESHOLD=5

mkdir -p "$(dirname "$LOG_FILE")"

TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
ALERT=""

# Monitoreo de CPU
CPU_USAGE=$(top -bn1 | grep "Cpu(s)" | awk '{print $2}' | cut -d'%' -f1)
if (( $(echo "$CPU_USAGE > $CPU_THRESHOLD" | bc -l) )); then
    ALERT="${ALERT}ALERTA: CPU al ${CPU_USAGE}%\n"
    echo "$TIMESTAMP - ALERTA: CPU al ${CPU_USAGE}%" >> "$ALERT_LOG"
fi

# Monitoreo de memoria
MEM_USAGE=$(free | grep Mem | awk '{print $3/$2 * 100.0}')
if (( $(echo "$MEM_USAGE > $MEM_THRESHOLD" | bc -l) )); then
    ALERT="${ALERT}ALERTA: Memoria al ${MEM_USAGE}%\n"
    echo "$TIMESTAMP - ALERTA: Memoria al ${MEM_USAGE}%" >> "$ALERT_LOG"
fi

# Monitoreo de disco
DISK_USAGE=$(df -h / | awk 'NR==2 {print $5}' | cut -d'%' -f1)
if [ "$DISK_USAGE" -gt "$DISK_THRESHOLD" ]; then
    ALERT="${ALERT}ALERTA: Disco raíz al ${DISK_USAGE}%\n"
    echo "$TIMESTAMP - ALERTA: Disco raíz al ${DISK_USAGE}%" >> "$ALERT_LOG"
fi

# Monitoreo de inodos
INODES_USAGE=$(df -i / | awk 'NR==2 {print $5}' | cut -d'%' -f1)
if [ "$INODES_USAGE" -gt "$INODES_THRESHOLD" ]; then
    ALERT="${ALERT}ALERTA: Inodos al ${INODES_USAGE}%\n"
    echo "$TIMESTAMP - ALERTA: Inodos al ${INODES_USAGE}%" >> "$ALERT_LOG"
fi

# Monitoreo de load average
LOAD_AVG=$(uptime | awk -F'load average:' '{print $2}' | cut -d, -f1 | tr -d ' ')
LOAD_AVG_INT=$(echo "$LOAD_AVG" | cut -d. -f1)
if [ "$LOAD_AVG_INT" -gt "$LOAD_THRESHOLD" ]; then
    ALERT="${ALERT}ALERTA: Load average alto: $LOAD_AVG\n"
    echo "$TIMESTAMP - ALERTA: Load average: $LOAD_AVG" >> "$ALERT_LOG"
fi

# Log normal
echo "$TIMESTAMP - CPU: ${CPU_USAGE}% | MEM: ${MEM_USAGE}% | DISK: ${DISK_USAGE}% | LOAD: ${LOAD_AVG}" >> "$LOG_FILE"

# Enviar alerta por email si es necesario
if [ ! -z "$ALERT" ]; then
    echo -e "Alertas del sistema en $TIMESTAMP:\n\n$ALERT" | mail -s "ALERTA: Recursos del Sistema" "$ALERT_EMAIL"
fi

# Mantener solo últimos 1000 logs
tail -n 1000 "$LOG_FILE" > "$LOG_FILE.tmp" && mv "$LOG_FILE.tmp" "$LOG_FILE"

# Verificar procesos zombis
ZOMBIES=$(ps aux | grep -c 'Z')
if [ "$ZOMBIES" -gt 0 ]; then
    echo "$TIMESTAMP - ADVERTENCIA: $ZOMBIES procesos zombi detectados" >> "$ALERT_LOG"
fi