#!/bin/bash
# Script principal de instalación del Sistema de Seguridad SOHO
# Versión: 1.1
# Fecha: 2024

# Incluir librería de manejo de errores
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/error_handling.sh"

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Función para imprimir mensajes
print_message() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[OK]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Verificar que se ejecuta como root
if [[ $EUID -ne 0 ]]; then
   print_error "Este script debe ejecutarse como root"
   exit 1
fi

# Obtener directorio del script para rutas absolutas
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

print_message "Directorio del proyecto: $PROJECT_DIR"

# Crear estructura de directorios
print_message "Creando estructura de directorios..."
mkdir -p /etc/seguridad-soho/{config,scripts,logs,backups}
mkdir -p /var/log/seguridad-soho/{fail2ban,clamav,firewall,monitoreo}
mkdir -p /usr/local/bin/seguridad-soho
mkdir -p /var/quarantine/clamav

print_success "Estructura de directorios creada"

# Actualizar sistema
print_message "Actualizando sistema..."
apt-get update && apt-get upgrade -y
print_success "Sistema actualizado"

# Instalar dependencias
print_message "Instalando dependencias básicas..."
apt-get install -y wget curl git vim net-tools sendmail mailutils bc inotify-tools
print_success "Dependencias básicas instaladas"

# Instalar Fail2Ban
print_message "Instalando Fail2Ban..."
apt-get install -y fail2ban
systemctl enable fail2ban
print_success "Fail2Ban instalado"

# Instalar ClamAV
print_message "Instalando ClamAV..."
apt-get install -y clamav clamav-daemon clamav-freshclam
systemctl stop clamav-freshclam 2>/dev/null
freshclam || print_warning "Actualización inicial de firmas falló, continuando..."
systemctl start clamav-freshclam 2>/dev/null
systemctl enable clamav-daemon 2>/dev/null
print_success "ClamAV instalado"

# Configurar firewall básico
print_message "Configurando firewall iptables..."
if [ -f "$PROJECT_DIR/config/iptables.rules" ]; then
    cp "$PROJECT_DIR/config/iptables.rules" /etc/iptables.rules
    cat > /etc/network/if-pre-up.d/iptables << 'EOF'
#!/bin/sh
iptables-restore < /etc/iptables.rules 2>/dev/null || true
EOF
    chmod +x /etc/network/if-pre-up.d/iptables
    iptables-restore < /etc/iptables.rules 2>/dev/null || print_warning "Error al aplicar reglas de firewall"
    print_success "Firewall configurado"
else
    print_warning "Archivo iptables.rules no encontrado en $PROJECT_DIR/config/"
fi

# Copiar archivos de configuración
print_message "Copiando archivos de configuración..."

# Configuración de Fail2Ban
if [ -f "$PROJECT_DIR/config/fail2ban-sshd.conf" ]; then
    cp "$PROJECT_DIR/config/fail2ban-sshd.conf" /etc/fail2ban/
fi
if [ -f "$PROJECT_DIR/config/fail2ban-web.conf" ]; then
    cp "$PROJECT_DIR/config/fail2ban-web.conf" /etc/fail2ban/
fi

# Configuración de ClamAV
if [ -f "$PROJECT_DIR/config/clamav-scan.conf" ]; then
    cp "$PROJECT_DIR/config/clamav-scan.conf" /etc/clamav/
fi

# Copiar scripts de monitoreo
if [ -d "$PROJECT_DIR/monitoring" ]; then
    cp "$PROJECT_DIR/monitoring/"*.sh /usr/local/bin/seguridad-soho/ 2>/dev/null || true
    chmod +x /usr/local/bin/seguridad-soho/*.sh 2>/dev/null || true
    print_success "Scripts de monitoreo copiados"
else
    print_warning "Directorio monitoring no encontrado"
fi

# Copiar herramientas
if [ -d "$PROJECT_DIR/tools" ]; then
    cp "$PROJECT_DIR/tools/"*.sh /usr/local/bin/seguridad-soho/ 2>/dev/null || true
    chmod +x /usr/local/bin/seguridad-soho/*.sh 2>/dev/null || true
    print_success "Herramientas copiadas"
fi

# Configurar permisos de cuarentena
chown clamav:clamav /var/quarantine/clamav 2>/dev/null || true

# Configurar cron jobs
print_message "Configurando tareas programadas..."
cat > /etc/cron.d/seguridad-soho << EOF
# Tareas programadas para seguridad SOHO
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin

# Auditoría diaria a las 2:00 AM
0 2 * * * root /usr/local/bin/seguridad-soho/auditoria_diaria.sh >/dev/null 2>&1

# Escaneo completo los domingos a las 3:00 AM
0 3 * * 0 root /usr/local/bin/seguridad-soho/escaneo_completo.sh >/dev/null 2>&1

# Monitoreo de recursos cada 30 minutos
*/30 * * * * root /usr/local/bin/seguridad-soho/monitor_recursos.sh >/dev/null 2>&1

# Actualización de firmas diaria a las 4:00 AM
0 4 * * * root /usr/local/bin/seguridad-soho/actualizar_firmas.sh >/dev/null 2>&1
EOF

chmod 644 /etc/cron.d/seguridad-soho
print_success "Cron jobs configurados"

# Configurar logging
print_message "Configurando sistema de logs..."
cat > /etc/logrotate.d/seguridad-soho << EOF
/var/log/seguridad-soho/*/*.log {
    daily
    rotate 30
    compress
    delaycompress
    missingok
    notifempty
    create 644 root root
    sharedscripts
    postrotate
        systemctl restart rsyslog >/dev/null 2>&1 || true
    endscript
}
EOF

print_success "Logrotate configurado"

# Configurar servicio on-access para ClamAV (si existe)
if [ -f "/usr/local/bin/seguridad-soho/clamav-onaccess.sh" ]; then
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

    systemctl daemon-reload
    systemctl enable clamav-onaccess.service 2>/dev/null || true
    systemctl start clamav-onaccess.service 2>/dev/null || true
    print_success "Servicio on-access de ClamAV configurado"
fi

# Verificar instalación
print_message "Verificando servicios..."
services=("fail2ban" "clamav-daemon" "clamav-freshclam")
for service in "${services[@]}"; do
    if systemctl is-active --quiet $service 2>/dev/null; then
        print_success "$service está activo"
    else
        print_warning "$service no está activo"
    fi
done

# Resumen final
print_success "=========================================="
print_success "INSTALACIÓN COMPLETADA EXITOSAMENTE"
print_success "=========================================="
print_message "Directorios creados:"
print_message "  - /etc/seguridad-soho/ (configuraciones)"
print_message "  - /var/log/seguridad-soho/ (logs)"
print_message "  - /usr/local/bin/seguridad-soho/ (scripts)"
print_message "  - /var/quarantine/clamav (cuarentena)"
echo ""
print_message "Comandos útiles:"
print_message "  - Ver estado: systemctl status fail2ban clamav-daemon"
print_message "  - Ver logs: tail -f /var/log/seguridad-soho/monitoreo/*.log"
print_message "  - Analizar logs: /usr/local/bin/seguridad-soho/analizar_logs.sh"
print_message "  - Limpiar sistema: /usr/local/bin/seguridad-soho/limpiar_sistema.sh"
print_message "  - Hacer backup: /usr/local/bin/seguridad-soho/backup_config.sh"
echo ""
print_warning "Revisa los logs en /var/log/seguridad-soho/ para verificar el funcionamiento"
print_success "=========================================="