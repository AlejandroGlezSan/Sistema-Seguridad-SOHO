#!/bin/bash
# Script de actualización de firmas de seguridad
# Versión: 1.0

# Incluir librería de manejo de errores
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/error_handling.sh"

LOG_FILE="/var/log/seguridad-soho/monitoreo/actualizaciones.log"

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

mkdir -p "$(dirname "$LOG_FILE")"

echo "=== INICIO DE ACTUALIZACIÓN: $(date) ===" >> "$LOG_FILE"

# Actualizar firmas de ClamAV
echo "Actualizando firmas de ClamAV..." >> "$LOG_FILE"
systemctl stop clamav-freshclam
if freshclam --verbose >> "$LOG_FILE" 2>&1; then
    echo "Firmas de ClamAV actualizadas correctamente" >> "$LOG_FILE"
else
    echo "ERROR: Fallo al actualizar firmas de ClamAV" >> "$LOG_FILE"
    echo "Fallo en actualización de ClamAV" | mail -s "ERROR: Actualización de firmas" "$ALERT_EMAIL"
fi
systemctl start clamav-freshclam

# Actualizar sistema
echo "Actualizando paquetes del sistema..." >> "$LOG_FILE"
apt-get update >> "$LOG_FILE" 2>&1
apt-get upgrade -y >> "$LOG_FILE" 2>&1

# Actualizar reglas de Fail2Ban (reiniciar para aplicar cambios)
echo "Reiniciando Fail2Ban..." >> "$LOG_FILE"
systemctl restart fail2ban

# Verificar estado de servicios después de actualización
echo "Verificando servicios..." >> "$LOG_FILE"
SERVICES=("fail2ban" "clamav-daemon" "clamav-freshclam" "ssh")
for service in "${SERVICES[@]}"; do
    if systemctl is-active --quiet "$service"; then
        echo "$service: OK" >> "$LOG_FILE"
    else
        echo "$service: FALLÓ" >> "$LOG_FILE"
        echo "Servicio $service no responde después de actualización" | mail -s "ALERTA: Servicio caído" "$ALERT_EMAIL"
    fi
done

echo "=== FIN DE ACTUALIZACIÓN: $(date) ===" >> "$LOG_FILE"