#!/bin/bash
# Script de instalación de la API REST
# Versión: 1.0

set -e

# Colores
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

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

# Verificar root
if [[ $EUID -ne 0 ]]; then
    print_error "Este script debe ejecutarse como root"
    exit 1
fi

# Directorios
API_DIR="/opt/seguridad-soho-api"
VENV_DIR="$API_DIR/venv"
CONFIG_DIR="/etc/seguridad-soho/api"
LOG_DIR="/var/log/seguridad-soho/api"
SSL_DIR="/etc/ssl/seguridad-soho"

print_message "Instalando API REST para Sistema de Seguridad SOHO"

# 1. Instalar dependencias del sistema
print_message "Instalando dependencias del sistema..."
apt-get update
apt-get install -y python3 python3-pip python3-venv nginx certbot python3-certbot-nginx redis-server
print_success "Dependencias instaladas"

# 2. Crear directorios
print_message "Creando directorios..."
mkdir -p "$API_DIR"
mkdir -p "$CONFIG_DIR"
mkdir -p "$LOG_DIR"
mkdir -p "$SSL_DIR"
print_success "Directorios creados"

# 3. Copiar archivos de la API
print_message "Copiando archivos de la API..."
cp -r . "$API_DIR/"
print_success "Archivos copiados"

# 4. Crear entorno virtual
print_message "Creando entorno virtual Python..."
python3 -m venv "$VENV_DIR"
source "$VENV_DIR/bin/activate"
pip install --upgrade pip
pip install -r "$API_DIR/requirements.txt"
pip install gunicorn
deactivate
print_success "Entorno virtual creado"

# 5. Crear archivo de configuración
print_message "Creando archivo de configuración..."
cat > "$CONFIG_DIR/api.env" << EOF
# Configuración de la API
FLASK_ENV=production
JWT_SECRET_KEY=$(openssl rand -hex 32)
REDIS_URL=redis://localhost:6379/0

# Logging
LOG_LEVEL=INFO
AUDIT_LOG=$LOG_DIR/audit.log
EOF

chmod 600 "$CONFIG_DIR/api.env"
print_success "Configuración creada"

# 6. Generar certificados SSL auto-firmados
print_message "Generando certificados SSL auto-firmados..."
if [ ! -f "$SSL_DIR/server.key" ] || [ ! -f "$SSL_DIR/server.crt" ]; then
    openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
        -keyout "$SSL_DIR/server.key" \
        -out "$SSL_DIR/server.crt" \
        -subj "/C=ES/ST=Madrid/L=Madrid/O=Seguridad SOHO/CN=localhost"
    print_success "Certificados SSL generados"
else
    print_warning "Los certificados ya existen"
fi

# 7. Crear servicio systemd
print_message "Creando servicio systemd..."
cat > /etc/systemd/system/seguridad-api.service << EOF
[Unit]
Description=Sistema de Seguridad SOHO API
After=network.target redis-server.service
Wants=redis-server.service

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=$API_DIR
EnvironmentFile=$CONFIG_DIR/api.env
ExecStart=$VENV_DIR/bin/gunicorn -w 4 -b 127.0.0.1:5000 app:create_app
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
print_success "Servicio systemd creado"

# 8. Configurar nginx como proxy reverso
print_message "Configurando nginx..."
cat > /etc/nginx/sites-available/seguridad-api << EOF
server {
    listen 80;
    server_name _;
    
    # Redirigir a HTTPS
    return 301 https://\$server_name\$request_uri;
}

server {
    listen 443 ssl http2;
    server_name _;

    ssl_certificate $SSL_DIR/server.crt;
    ssl_certificate_key $SSL_DIR/server.key;
    
    # Logs
    access_log /var/log/nginx/seguridad-api-access.log;
    error_log /var/log/nginx/seguridad-api-error.log;

    # Proxy reverso a Gunicorn
    location / {
        proxy_pass http://127.0.0.1:5000;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        
        # Rate limiting
        limit_req zone=api burst=20 nodelay;
    }

    # Swagger UI
    location /api/docs {
        proxy_pass http://127.0.0.1:5000/api/docs;
        proxy_set_header Host \$host;
    }

    # Estadísticas
    location /api/v1/metrics {
        proxy_pass http://127.0.0.1:5000/api/v1/metrics;
        proxy_set_header Host \$host;
    }
}
EOF

ln -sf /etc/nginx/sites-available/seguridad-api /etc/nginx/sites-enabled/
rm -f /etc/nginx/sites-enabled/default

# Verificar configuración de nginx
nginx -t

# 9. Configurar firewall
print_message "Configurando firewall..."
if command -v ufw >/dev/null 2>&1; then
    ufw allow 80/tcp comment 'HTTP - API'
    ufw allow 443/tcp comment 'HTTPS - API'
    ufw allow 22/tcp comment 'SSH'
    ufw --force enable
    print_success "Firewall configurado"
fi

# 10. Configurar logrotate
print_message "Configurando logrotate..."
cat > /etc/logrotate.d/seguridad-api << EOF
$LOG_DIR/*.log {
    daily
    rotate 30
    compress
    delaycompress
    missingok
    notifempty
    create 644 www-data www-data
    sharedscripts
    postrotate
        systemctl reload nginx >/dev/null 2>&1 || true
    endscript
}
EOF
print_success "Logrotate configurado"

# 11. Iniciar servicios
print_message "Iniciando servicios..."
systemctl enable redis-server
systemctl start redis-server
systemctl enable seguridad-api
systemctl start seguridad-api
systemctl restart nginx
print_success "Servicios iniciados"

# 12. Verificar instalación
print_message "Verificando instalación..."
sleep 5

if systemctl is-active --quiet seguridad-api; then
    print_success "API funcionando correctamente"
else
    print_error "La API no se inició correctamente. Verificar logs: journalctl -u seguridad-api"
fi

# Resumen final
print_success "=========================================="
print_success "INSTALACIÓN COMPLETADA EXITOSAMENTE"
print_success "=========================================="
print_message "API URL: https://localhost"
print_message "Documentación: https://localhost/api/docs"
print_message ""
print_message "Credenciales por defecto:"
print_message "  Usuario: admin"
print_message "  Contraseña: admin123"
print_message ""
print_message "Usuarios disponibles:"
print_message "  admin: Todos los permisos"
print_message "  viewer: Solo lectura"
print_message ""
print_message "Para obtener Let's Encrypt SSL (producción):"
print_message "  certbot --nginx -d tu-dominio.com"
print_message ""
print_message "Comandos útiles:"
print_message "  Ver logs: journalctl -u seguridad-api -f"
print_message "  Ver estado: systemctl status seguridad-api"
print_message "  Reiniciar: systemctl restart seguridad-api"
print_success "=========================================="