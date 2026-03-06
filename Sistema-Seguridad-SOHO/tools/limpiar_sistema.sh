#!/bin/bash
# Script de limpieza y mantenimiento del sistema de seguridad
# Versión: 1.0

set -euo pipefail

# Función cleanup para trap
cleanup() {
    # Limpiar archivos temporales si existen
    echo "Limpieza completada para limpiar_sistema.sh"
}

trap cleanup EXIT

# Incluir librería de validación
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/validation.sh"

# Colores
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${GREEN}=== LIMPIEZA Y MANTENIMIENTO DEL SISTEMA ===${NC}"

# Verificar root
if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}Este script debe ejecutarse como root${NC}"
    exit 1
fi

# 1. Limpiar logs antiguos
echo -e "${YELLOW}1. Limpiando logs antiguos...${NC}"
find /var/log -name "*.log.*" -type f -mtime +30 -delete
find /var/log -name "*.gz" -type f -mtime +30 -delete
find /var/log/seguridad-soho -type f -mtime +90 -delete
echo -e "${GREEN}Logs antiguos eliminados${NC}"

# 2. Limpiar cuarentena de ClamAV
echo -e "${YELLOW}2. Limpiando archivos en cuarentena...${NC}"
if [ -d "/var/quarantine/clamav" ]; then
    find /var/quarantine/clamav -type f -mtime +30 -delete
    echo -e "${GREEN}Archivos en cuarentena con más de 30 días eliminados${NC}"
fi

# 3. Vaciar caché de paquetes
echo -e "${YELLOW}3. Limpiando caché de paquetes...${NC}"
apt-get clean
apt-get autoclean
apt-get autoremove -y
echo -e "${GREEN}Caché de paquetes limpiado${NC}"

# 4. Limpiar archivos temporales
echo -e "${YELLOW}4. Limpiando archivos temporales...${NC}"
find /tmp -type f -atime +7 -delete 2>/dev/null
find /var/tmp -type f -atime +7 -delete 2>/dev/null
echo -e "${GREEN}Archivos temporales limpiados${NC}"

# 5. Rotar logs manualmente
echo -e "${YELLOW}5. Rotando logs...${NC}"
logrotate -f /etc/logrotate.conf
echo -e "${GREEN}Logs rotados${NC}"

# 6. Optimizar bases de datos de ClamAV
echo -e "${YELLOW}6. Optimizando bases de datos de ClamAV...${NC}"
if [ -f "/var/lib/clamav/daily.cld" ]; then
    systemctl stop clamav-daemon
    freshclam --quiet
    systemctl start clamav-daemon
    echo -e "${GREEN}Bases de datos de ClamAV optimizadas${NC}"
fi

# 7. Verificar espacio en disco después de limpieza
echo -e "${YELLOW}7. Espacio en disco después de limpieza:${NC}"
df -h /

echo -e "${GREEN}=== LIMPIEZA COMPLETADA ===${NC}"