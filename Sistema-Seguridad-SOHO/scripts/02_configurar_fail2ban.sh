#!/bin/bash
# Script de configuración específica de Fail2Ban
# Versión: 1.0

# Incluir librería de manejo de errores
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/error_handling.sh"

# Colores
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${GREEN}=== Configuración de Fail2Ban ===${NC}"

# Verificar root
if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}Este script debe ejecutarse como root${NC}"
    exit 1
fi

# Backup de configuración original
echo -e "${YELLOW}Creando backup de configuración original...${NC}"
cp /etc/fail2ban/jail.conf /etc/fail2ban/jail.conf.backup.$(date +%Y%m%d)

# Configurar jail.local
cat > /etc/fail2ban/jail.local << 'EOF'
[DEFAULT]
# Ignorar IPs locales
ignoreip = 127.0.0.1/8 ::1 192.168.1.0/24 10.0.0.0/8
# Tiempo de baneo: 1 hora
bantime = 3600
# Ventana de tiempo para contar fallos: 10 minutos
findtime = 600
# Número máximo de fallos antes del baneo
maxretry = 3
# Acción de baneo
banaction = iptables-multiport
# Email de notificaciones (opcional)
destemail = root@localhost
sender = fail2ban@localhost
# Enviar email en baneo
action = %(action_mwl)s

[sshd]
enabled = true
port = ssh
filter = sshd
logpath = /var/log/auth.log
maxretry = 3
bantime = 3600

[sshd-ddos]
enabled = true
port = ssh
filter = sshd-ddos
logpath = /var/log/auth.log
maxretry = 5
bantime = 7200

[apache-auth]
enabled = false
port = http,https
filter = apache-auth
logpath = /var/log/apache*/error.log

[apache-badbots]
enabled = false
port = http,https
filter = apache-badbots
logpath = /var/log/apache*/access.log

[apache-noscript]
enabled = false
port = http,https
filter = apache-noscript
logpath = /var/log/apache*/error.log

[proftpd]
enabled = true
port = ftp,ftp-data,ftps,ftps-data
filter = proftpd
logpath = /var/log/proftpd/proftpd.log
maxretry = 3
bantime = 3600

[postfix]
enabled = true
port = smtp,ssmtp,submission
filter = postfix
logpath = /var/log/mail.log
maxretry = 3
bantime = 3600

[courierlogin]
enabled = false
port = imap,imaps,pop3,pop3s
filter = courierlogin
logpath = /var/log/mail.log
EOF

# Crear filtros personalizados
echo -e "${YELLOW}Creando filtros personalizados...${NC}"

# Filtro para WordPress
cat > /etc/fail2ban/filter.d/wordpress.conf << 'EOF'
[Definition]
failregex = ^<HOST> .* "POST /wp-login.php
            ^<HOST> .* "POST /xmlrpc.php
ignoreregex =
EOF

# Filtro para ataques de fuerza bruta en formularios
cat > /etc/fail2ban/filter.d/web-form.conf << 'EOF'
[Definition]
failregex = ^<HOST> .* "POST /(login|signin|auth)
            ^<HOST> .* "POST .* HTTP/\d\.\d" 401
            ^<HOST> .* "POST .* HTTP/\d\.\d" 403
ignoreregex =
EOF

# Configurar jail para WordPress
cat >> /etc/fail2ban/jail.local << 'EOF'

[wordpress]
enabled = true
port = http,https
filter = wordpress
logpath = /var/log/apache*/access.log
maxretry = 5
bantime = 3600

[web-form]
enabled = true
port = http,https
filter = web-form
logpath = /var/log/apache*/access.log
maxretry = 3
bantime = 7200
EOF

# Reiniciar servicio
echo -e "${YELLOW}Reiniciando Fail2Ban...${NC}"
systemctl restart fail2ban

# Mostrar estado
echo -e "${GREEN}Estado de Fail2Ban:${NC}"
fail2ban-client status

echo -e "${GREEN}Configuración de Fail2Ban completada${NC}"
echo -e "${YELLOW}Backup guardado en: /etc/fail2ban/jail.conf.backup.$(date +%Y%m%d)${NC}"