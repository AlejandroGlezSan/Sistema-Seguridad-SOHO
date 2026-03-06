#!/bin/bash
# Script para hacer backup de configuraciones de seguridad
# Versión: 1.0

set -euo pipefail

# Función cleanup para trap
cleanup() {
    # Limpiar archivos temporales si existen
    echo "Limpieza completada para backup_config.sh"
}

trap cleanup EXIT

# Incluir librería de validación
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/validation.sh"

BACKUP_DIR="/root/backups-seguridad/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP_DIR"

echo "Creando backup en: $BACKUP_DIR"

# Backup de configuraciones de Fail2Ban
cp -r /etc/fail2ban "$BACKUP_DIR/fail2ban-backup"

# Backup de configuraciones de ClamAV
cp -r /etc/clamav "$BACKUP_DIR/clamav-backup"

# Backup de reglas de firewall
iptables-save > "$BACKUP_DIR/iptables.rules"

# Backup de scripts personalizados
cp -r /usr/local/bin/seguridad-soho "$BACKUP_DIR/scripts-backup"

# Backup de crontab
crontab -l > "$BACKUP_DIR/crontab.txt"

echo "Backup completado en: $BACKUP_DIR"
echo "Para restaurar:"
echo "  sudo cp -r $BACKUP_DIR/fail2ban-backup/* /etc/fail2ban/"
echo "  sudo iptables-restore < $BACKUP_DIR/iptables.rules"