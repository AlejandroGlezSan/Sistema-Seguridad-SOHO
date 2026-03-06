#!/bin/bash
# Script de escaneo completo semanal
# Versión: 1.0

# Incluir librería de manejo de errores
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/error_handling.sh"

LOG_DIR="/var/log/seguridad-soho/monitoreo"
SCAN_LOG="$LOG_DIR/escaneo-completo-$(date +%Y%m%d).log"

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

mkdir -p "$LOG_DIR"

echo "=== INICIO DE ESCANEO COMPLETO: $(date) ===" > "$SCAN_LOG"

# 1. Escaneo completo de virus
echo "1. ESCANEANDO SISTEMA CON CLAMAV..." >> "$SCAN_LOG"
clamscan -r --bell -i /home /var/www /etc /tmp /var/tmp --exclude-dir="^/proc" --exclude-dir="^/sys" --exclude-dir="^/dev" >> "$SCAN_LOG" 2>&1

# 2. Buscar rootkits
echo "2. BUSCANDO ROOTKITS..." >> "$SCAN_LOG"
if command -v rkhunter >/dev/null 2>&1; then
    rkhunter --check --skip-keypress --report-warnings-only >> "$SCAN_LOG" 2>&1
else
    echo "rkhunter no está instalado" >> "$SCAN_LOG"
fi

if command -v chkrootkit >/dev/null 2>&1; then
    chkrootkit >> "$SCAN_LOG" 2>&1
else
    echo "chkrootkit no está instalado" >> "$SCAN_LOG"
fi

# 3. Verificar integridad de archivos de sistema
echo "3. VERIFICANDO INTEGRIDAD DE ARCHIVOS DEL SISTEMA..." >> "$SCAN_LOG"
if command -v debsums >/dev/null 2>&1; then
    debsums -c >> "$SCAN_LOG" 2>&1
else
    echo "debsums no está instalado" >> "$SCAN_LOG"
fi

# 4. Buscar archivos SUID/SGID sospechosos
echo "4. BUSCANDO ARCHIVOS SUID/SGID..." >> "$SCAN_LOG"
find / -type f \( -perm -4000 -o -perm -2000 \) -exec ls -la {} \; 2>/dev/null >> "$SCAN_LOG"

# 5. Buscar archivos sin propietario
echo "5. BUSCANDO ARCHIVOS SIN PROPIETARIO..." >> "$SCAN_LOG"
find / -nouser -o -nogroup 2>/dev/null | head -50 >> "$SCAN_LOG"

# 6. Verificar puertos en escucha no autorizados
echo "6. VERIFICANDO PUERTOS EN ESCUCHA..." >> "$SCAN_LOG"
netstat -tulpn | grep LISTEN >> "$SCAN_LOG"

# 7. Buscar tareas cron sospechosas
echo "7. REVISANDO TAREAS CRON..." >> "$SCAN_LOG"
for user in $(cut -f1 -d: /etc/passwd); do
    crontab -u "$user" -l 2>/dev/null | grep -v "^#" | while read cron; do
        echo "$user: $cron" >> "$SCAN_LOG"
    done
done

# 8. Verificar servicios en ejecución
echo "8. SERVICIOS EN EJECUCIÓN..." >> "$SCAN_LOG"
systemctl list-units --type=service --state=running >> "$SCAN_LOG"

# Enviar reporte por email
if [ -s "$SCAN_LOG" ]; then
    # Buscar amenazas críticas
    THREATS=$(grep -E "(FOUND|INFECTED|ALERT)" "$SCAN_LOG")
    if [ ! -z "$THREATS" ]; then
        mail -s "ALERTA CRÍTICA: Escaneo Completo - $(date +%Y-%m-%d)" "$ALERT_EMAIL" < "$SCAN_LOG"
    else
        mail -s "Reporte de Escaneo Completo - $(date +%Y-%m-%d)" "$ALERT_EMAIL" < "$SCAN_LOG"
    fi
fi

echo "=== FIN DE ESCANEO COMPLETO: $(date) ===" >> "$SCAN_LOG"
echo "Escaneo completo finalizado. Log guardado en: $SCAN_LOG"