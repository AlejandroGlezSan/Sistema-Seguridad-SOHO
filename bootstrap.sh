#!/bin/bash
# Script de aprovisionamiento para Vagrant
set -e

echo "=========================================="
echo "🚀 Instalando Sistema de Seguridad SOHO"
echo "=========================================="

# Actualizar sistema
echo "📦 Actualizando sistema..."
apt-get update
apt-get upgrade -y

# Instalar herramientas básicas
echo "🔧 Instalando herramientas básicas..."
apt-get install -y \
    curl \
    wget \
    git \
    vim \
    net-tools \
    htop \
    tree \
    jq \
    sqlite3

# Crear enlaces simbólicos para facilitar el acceso
echo "🔗 Configurando accesos..."
ln -sf /home/vagrant/seguridad-soho /vagrant/proyecto

# Ejecutar instalación completa
echo "📥 Instalando sistema de seguridad..."
cd /home/vagrant/seguridad-soho

# Dar permisos de ejecución
chmod +x scripts/*.sh
chmod +x monitoring/*.sh
chmod +x tools/*.sh
chmod +x api/*.sh 2>/dev/null || true

# Instalar sistema base
sudo ./scripts/01_instalacion_completa.sh

# Configurar secretos
sudo ./scripts/setup_secrets.sh

# Configurar integridad de archivos
sudo ./scripts/configurar_integridad.sh install

# Iniciar monitor en tiempo real
sudo ./monitoring/monitor_tiempo_real.sh start

# Instalar API REST
echo "🌐 Instalando API REST..."
cd /home/vagrant/seguridad-soho/api

# Verificar que existe install.sh
if [ -f "install.sh" ]; then
    sudo ./install.sh
else
    echo "⚠️  install.sh no encontrado, instalando API manualmente..."
    
    # Instalar dependencias
    apt-get install -y python3 python3-pip python3-venv nginx redis-server
    
    # Crear estructura
    mkdir -p /opt/seguridad-soho-api
    cp -r . /opt/seguridad-soho-api/
    
    # Crear entorno virtual
    cd /opt/seguridad-soho-api
    python3 -m venv venv
    source venv/bin/activate
    pip install -r requirements.txt
    pip install gunicorn
    deactivate
    
    # Configurar servicio
    cat > /etc/systemd/system/seguridad-api.service << EOF
[Unit]
Description=Sistema de Seguridad SOHO API
After=network.target

[Service]
Type=simple
User=vagrant
Group=vagrant
WorkingDirectory=/opt/seguridad-soho-api
Environment=JWT_SECRET_KEY=dev-key-for-testing
ExecStart=/opt/seguridad-soho-api/venv/bin/python /opt/seguridad-soho-api/app.py
Restart=always

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable seguridad-api
    systemctl start seguridad-api
fi

# Verificar servicios
echo "🔍 Verificando servicios..."
services=("fail2ban" "clamav-daemon" "clamav-freshclam" "seguridad-api")
for service in "${services[@]}"; do
    if systemctl is-active --quiet "$service"; then
        echo "✅ $service: ACTIVO"
    else
        echo "❌ $service: INACTIVO"
    fi
done

# Configurar alias para facilitar uso
echo "📝 Configurando alias..."
cat >> /home/vagrant/.bashrc << 'EOF'

# Alias para Sistema de Seguridad
alias soho-status='sudo systemctl status fail2ban clamav-daemon seguridad-api'
alias soho-logs='sudo journalctl -u seguridad-api -f'
alias soho-scan='sudo /usr/local/bin/seguridad-soho/clamav-scan.sh'
alias soho-integrity='sudo /usr/local/bin/seguridad-soho/verificar_integridad.sh verify'
alias soho-api='curl -k -H "Authorization: Bearer $SOHO_TOKEN" https://localhost/api/v1'
alias soho-login='SOHO_TOKEN=$(curl -sk -X POST https://localhost/api/v1/auth/login -H "Content-Type: application/json" -d "{\"username\":\"admin\",\"password\":\"admin123\"}" | jq -r .access_token) && echo "Token: $SOHO_TOKEN"'
EOF

# Mostrar información de acceso
echo "=========================================="
echo "✅ INSTALACIÓN COMPLETADA"
echo "=========================================="
echo ""
echo "📱 Accede a la VM:"
echo "   $ vagrant ssh"
echo ""
echo "🌐 API REST:"
echo "   URL: https://192.168.56.10"
echo "   Documentación: https://192.168.56.10/api/docs"
echo ""
echo "🔑 Credenciales:"
echo "   Usuario: admin"
echo "   Password: admin123"
echo ""
echo "📋 Comandos útiles (ya configurados):"
echo "   soho-status    - Ver estado de servicios"
echo "   soho-logs      - Ver logs de la API"
echo "   soho-login     - Obtener token JWT"
echo "   soho-api /status - Consultar API"
echo ""
echo "🦠 Archivos de prueba EICAR:"
echo "   echo 'X5O!P%@AP[4\PZX54(P^)7CC)7}\$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!\$HH*' > /tmp/eicar.com"
echo ""
echo "=========================================="