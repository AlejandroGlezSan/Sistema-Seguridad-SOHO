#!/bin/bash
# Herramienta para análisis de logs de seguridad
# Versión: 1.0

set -euo pipefail

# Función cleanup para trap
cleanup() {
    # Limpiar archivos temporales si existen
    # Remover directorio temporal
    if [ -d "$OUTPUT_DIR" ]; then
        rm -rf "$OUTPUT_DIR"
    fi
    echo "Limpieza completada para analizar_logs.sh"
}

trap cleanup EXIT

# Incluir librería de validación
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/validation.sh"

LOG_DIR="/var/log/seguridad-soho"
OUTPUT_DIR="/tmp/analisis-seguridad"

mkdir -p "$OUTPUT_DIR"

echo "=== ANÁLISIS DE LOGS DE SEGURIDAD ==="
echo "Fecha: $(date)"
echo "====================================="

# Analizar logs de Fail2Ban
echo -e "\n1. ANÁLISIS DE FAIL2BAN"
echo "----------------------"
if [ -f "/var/log/fail2ban.log" ]; then
    echo "IPs más baneadas:"
    grep "Ban" /var/log/fail2ban.log | awk '{print $NF}' | sort | uniq -c | sort -nr | head -10
    
    echo -e "\nÚltimos 10 baneos:"
    grep "Ban" /var/log/fail2ban.log | tail -10
else
    echo "No se encontró log de Fail2Ban"
fi

# Analizar logs de ClamAV
echo -e "\n2. ANÁLISIS DE CLAMAV"
echo "---------------------"
if [ -f "/var/log/clamav/clamav.log" ]; then
    echo "Virus detectados (últimos 30 días):"
    grep "FOUND" /var/log/clamav/clamav.log | awk '{print $NF}' | sort | uniq -c | sort -nr
    
    echo -e "\nEstadísticas de escaneo:"
    grep "Infected files" /var/log/clamav/clamav.log | tail -5
else
    echo "No se encontró log de ClamAV"
fi

# Analizar logs de firewall
echo -e "\n3. ANÁLISIS DE FIREWALL"
echo "------------------------"
if [ -f "/var/log/kern.log" ]; then
    echo "Paquetes rechazados por IP:"
    grep "IPTables-Dropped" /var/log/kern.log | grep -oE "\b([0-9]{1,3}\.){3}[0-9]{1,3}\b" | sort | uniq -c | sort -nr | head -10
else
    echo "No se encontró log de firewall"
fi

# Analizar intentos de autenticación
echo -e "\n4. ANÁLISIS DE AUTENTICACIÓN"
echo "-----------------------------"
if [ -f "/var/log/auth.log" ]; then
    echo "Intentos de login fallidos por IP:"
    grep "Failed password" /var/log/auth.log | grep -oE "\b([0-9]{1,3}\.){3}[0-9]{1,3}\b" | sort | uniq -c | sort -nr | head -10
    
    echo -e "\nUsuarios más atacados:"
    grep "Failed password" /var/log/auth.log | awk '{for(i=1;i<=NF;i++) if($i=="invalid") print $(i+1); else if($i=="for") print $(i+2)}' | sort | uniq -c | sort -nr | head -10
else
    echo "No se encontró auth.log"
fi

# Analizar conexiones de red
echo -e "\n5. ANÁLISIS DE RED"
echo "-------------------"
echo "Conexiones actuales por estado:"
ss -tunap | awk '{print $1}' | sort | uniq -c

echo -e "\nPuertos en escucha:"
netstat -tulpn | grep LISTEN

# Generar reporte completo
REPORT_FILE="$OUTPUT_DIR/reporte-$(date +%Y%m%d-%H%M%S).txt"
{
    echo "=== REPORTE COMPLETO DE SEGURIDAD ==="
    echo "Fecha: $(date)"
    echo "Hostname: $(hostname)"
    echo "======================================"
    echo ""
    echo "1. SERVICIOS DE SEGURIDAD"
    echo "-------------------------"
    systemctl status fail2ban --no-pager
    systemctl status clamav-daemon --no-pager
    
    echo ""
    echo "2. ESTADO DEL FIREWALL"
    echo "----------------------"
    iptables -L -n -v
    
    echo ""
    echo "3. PROCESOS SOSPECHOSOS"
    echo "-----------------------"
    ps auxf | grep -E "(nc|netcat|nmap|nikto|hydra|medusa|sqlmap)" | grep -v grep
    
    echo ""
    echo "4. ÚLTIMOS LOGINS"
    echo "-----------------"
    last -n 20
    
    echo ""
    echo "5. CRON JOBS"
    echo "------------"
    cat /etc/crontab
    ls -la /etc/cron.*/
    
    echo ""
    echo "6. USUARIOS DEL SISTEMA"
    echo "-----------------------"
    cat /etc/passwd | grep -v nologin | grep -v false
    
    echo ""
    echo "======================================"
    echo "FIN DEL REPORTE"
} > "$REPORT_FILE"

echo -e "\nReporte completo generado en: $REPORT_FILE"