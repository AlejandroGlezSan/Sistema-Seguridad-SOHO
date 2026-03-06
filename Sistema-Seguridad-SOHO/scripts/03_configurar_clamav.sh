#!/bin/bash
# Script de configuración específica de ClamAV
# Versión: 1.0

# Incluir librería de manejo de errores
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/error_handling.sh"

# Colores
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${GREEN}=== Configuración de ClamAV ===${NC}"

# Verificar root
if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}Este script debe ejecutarse como root${NC}"
    exit 1
fi

# Directorios a escanear
SCAN_DIRS="/home /var/www /etc /tmp /var/tmp"
EXCLUDE_DIRS="/proc /sys /dev /run"

# Configurar ClamAV Daemon
echo -e "${YELLOW}Configurando ClamAV Daemon...${NC}"
cat > /etc/clamav/clamd.conf << 'EOF'
# Configuración de ClamAV Daemon
LogFile /var/log/clamav/clamav.log
LogTime yes
LogVerbose yes
LogSyslog yes
PidFile /var/run/clamav/clamd.pid
TemporaryDirectory /tmp
DatabaseDirectory /var/lib/clamav
LocalSocket /var/run/clamav/clamd.ctl
FixStaleSocket yes
TCPSocket 3310
TCPAddr 127.0.0.1
MaxConnectionQueueLength 30
StreamMaxLength 50M
MaxThreads 20
ReadTimeout 30
User clamav
AllowSupplementaryGroups yes
ScanPE yes
ScanELF yes
ScanOLE2 yes
ScanPDF yes
ScanHTML yes
ScanMail yes
ScanArchive yes
ArchiveBlockEncrypted no
MaxScanSize 100M
MaxFileSize 25M
MaxRecursion 10
MaxFiles 10000
EOF

# Configurar Freshclam (actualizador de firmas)
echo -e "${YELLOW}Configurando Freshclam...${NC}"
cat > /etc/clamav/freshclam.conf << 'EOF'
# Configuración de Freshclam
DatabaseDirectory /var/lib/clamav
UpdateLogFile /var/log/clamav/freshclam.log
LogVerbose yes
LogSyslog yes
PidFile /var/run/clamav/freshclam.pid
DatabaseOwner clamav
DatabaseMirror database.clamav.net
DatabaseMirror db.local.clamav.net
Checks 24
NotifyClamd /etc/clamav/clamd.conf
ScriptedUpdates yes
Foreground no
Debug no
MaxAttempts 5
ConnectTimeout 30
ReceiveTimeout 30
TestDatabases yes
CompressLocalDatabase no
SafeBrowsing yes
Bytecode yes
EOF

# Script de escaneo en tiempo real
echo -e "${YELLOW}Configurando escaneo en tiempo real...${NC}"
cat > /usr/local/bin/seguridad-soho/clamav-onaccess.sh << 'EOF'
#!/bin/bash
# Script para escaneo en tiempo real con ClamAV
# Monitorea directorios específicos y escanea archivos nuevos/modificados

LOG_FILE="/var/log/seguridad-soho/clamav/onaccess.log"
QUARANTINE_DIR="/var/quarantine/clamav"
SCAN_DIRS="/home /var/www /tmp"

mkdir -p "$QUARANTINE_DIR"
mkdir -p "$(dirname "$LOG_FILE")"

# Función para escanear archivo
scan_file() {
    local file="$1"
    local event="$2"
    
    # Verificar si el archivo existe y es regular
    if [ ! -f "$file" ]; then
        return
    fi
    
    # Escanear con ClamAV
    clamdscan --fdpass --quiet "$file" > /tmp/scan_result.$$
    
    if grep -q "FOUND" /tmp/scan_result.$$; then
        TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
        VIRUS_NAME=$(grep "FOUND" /tmp/scan_result.$$ | awk '{print $NF}')
        
        echo "$TIMESTAMP - ALERTA: Virus detectado en $file ($event) - $VIRUS_NAME" >> "$LOG_FILE"
        
        # Mover a cuarentena
        mv "$file" "$QUARANTINE_DIR/$(basename "$file").$(date +%s).infected"
        
        # Enviar alerta por email
        echo "Virus detectado en $file ($VIRUS_NAME)" | mail -s "Alerta de Virus - SOHO Security" root
    fi
    
    rm -f /tmp/scan_result.$$
}

# Usar inotifywait para monitorear directorios
if command -v inotifywait >/dev/null 2>&1; then
    echo "Iniciando monitoreo en tiempo real..." >> "$LOG_FILE"
    inotifywait -m -r -e create,modify,moved_to --format '%w%f' $SCAN_DIRS | while read FILE
    do
        scan_file "$FILE" "modified"
    done
else
    echo "Error: inotifywait no está instalado" >> "$LOG_FILE"
    exit 1
fi
EOF

chmod +x /usr/local/bin/seguridad-soho/clamav-onaccess.sh

# Script de escaneo programado
cat > /usr/local/bin/seguridad-soho/clamav-scan.sh << 'EOF'
#!/bin/bash
# Script para escaneo programado con ClamAV

LOG_FILE="/var/log/seguridad-soho/clamav/scheduled-scan.log"
SCAN_DIRS="/home /var/www /etc /tmp"
REPORT_FILE="/var/log/seguridad-soho/clamav/report-$(date +%Y%m%d).txt"

echo "=== Escaneo programado: $(date) ===" > "$REPORT_FILE"
echo "Directorios escaneados: $SCAN_DIRS" >> "$REPORT_FILE"
echo "==================================" >> "$REPORT_FILE"

# Actualizar firmas antes del escaneo
echo "Actualizando firmas..." >> "$REPORT_FILE"
freshclam >> "$REPORT_FILE" 2>&1

# Realizar escaneo
echo "Iniciando escaneo..." >> "$REPORT_FILE"
clamscan -r --log="$LOG_FILE" --move=/var/quarantine/clamav $SCAN_DIRS >> "$REPORT_FILE" 2>&1

# Enviar reporte por email
if [ -s "$REPORT_FILE" ]; then
    mail -s "Reporte de Escaneo ClamAV - $(date +%Y-%m-%d)" root < "$REPORT_FILE"
fi

echo "Escaneo completado: $(date)" >> "$REPORT_FILE"
EOF

chmod +x /usr/local/bin/seguridad-soho/clamav-scan.sh

# Crear directorio de cuarentena
mkdir -p /var/quarantine/clamav
chown clamav:clamav /var/quarantine/clamav

# Configurar servicio on-access (requiere inotify-tools)
echo -e "${YELLOW}Instalando inotify-tools...${NC}"
apt-get install -y inotify-tools

# Crear servicio systemd para on-access scanning
cat > /etc/systemd/system/clamav-onaccess.service << 'EOF'
[Unit]
Description=ClamAV On-Access Scanning
After=clamav-daemon.service
Requires=clamav-daemon.service

[Service]
Type=simple
User=root
ExecStart=/usr/local/bin/seguridad-soho/clamav-onaccess.sh
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

# Recargar systemd y habilitar servicio
systemctl daemon-reload
systemctl enable clamav-onaccess.service

# Actualizar firmas iniciales
echo -e "${YELLOW}Actualizando firmas de virus...${NC}"
systemctl stop clamav-freshclam
freshclam --verbose
systemctl start clamav-freshclam

# Reiniciar servicios
echo -e "${YELLOW}Reiniciando servicios de ClamAV...${NC}"
systemctl restart clamav-daemon
systemctl restart clamav-freshclam
systemctl start clamav-onaccess.service

# Verificar estado
echo -e "${GREEN}Estado de ClamAV:${NC}"
systemctl status clamav-daemon --no-pager
systemctl status clamav-freshclam --no-pager

echo -e "${GREEN}Configuración de ClamAV completada${NC}"
echo -e "${YELLOW}Los logs están en: /var/log/seguridad-soho/clamav/${NC}"