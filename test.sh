#!/bin/bash
# Script de prueba rápida del sistema

echo "=========================================="
echo "🧪 TEST RÁPIDO - Sistema de Seguridad SOHO"
echo "=========================================="

# 1. Verificar servicios
echo -e "\n1. Verificando servicios..."
sudo systemctl status fail2ban --no-pager | grep Active
sudo systemctl status clamav-daemon --no-pager | grep Active
sudo systemctl status seguridad-api --no-pager | grep Active

# 2. Probar API
echo -e "\n2. Probando API REST..."

# Login
echo "   - Obteniendo token..."
TOKEN=$(curl -sk -X POST https://localhost/api/v1/auth/login \
  -H "Content-Type: application/json" \
  -d '{"username":"admin", "password":"admin123"}' | jq -r .access_token)

if [ -n "$TOKEN" ] && [ "$TOKEN" != "null" ]; then
    echo "   ✅ Token obtenido correctamente"
    
    # Status
    echo "   - Consultando estado del sistema..."
    curl -sk -X GET https://localhost/api/v1/status \
      -H "Authorization: Bearer $TOKEN" | jq '.services, .system.cpu'
else
    echo "   ❌ Error obteniendo token"
fi

# 3. Probar Fail2Ban
echo -e "\n3. Probando Fail2Ban..."
if command -v fail2ban-client >/dev/null; then
    JAILS=$(sudo fail2ban-client status | grep "Jail list" | cut -d: -f2)
    echo "   Jails activas: $JAILS"
else
    echo "   ❌ Fail2Ban no instalado"
fi

# 4. Probar ClamAV
echo -e "\n4. Probando ClamAV..."
if command -v clamscan >/dev/null; then
    VERSION=$(clamscan --version | head -1)
    echo "   Versión: $VERSION"
    
    # Crear archivo de prueba EICAR
    echo 'X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$HH*' > /tmp/eicar.com
    echo "   Archivo de prueba creado: /tmp/eicar.com"
    
    # Escanear
    echo "   Escaneando archivo de prueba..."
    clamscan /tmp/eicar.com | grep FOUND
else
    echo "   ❌ ClamAV no instalado"
fi

# 5. Probar integridad de archivos
echo -e "\n5. Probando sistema de integridad..."
if [ -f "/usr/local/bin/seguridad-soho/verificar_integridad.sh" ]; then
    echo "   Sistema de integridad instalado"
    sudo /usr/local/bin/seguridad-soho/verificar_integridad.sh status 2>/dev/null || echo "   Ejecutando verificación..."
else
    echo "   ❌ Sistema de integridad no encontrado"
fi

# 6. Mostrar resumen
echo -e "\n=========================================="
echo "📊 RESUMEN"
echo "=========================================="
echo "✅ API: $(curl -sk https://localhost/api/v1/health | jq -r .status)"
echo "✅ Fail2Ban: $(sudo systemctl is-active fail2ban)"
echo "✅ ClamAV: $(sudo systemctl is-active clamav-daemon)"
echo "✅ Monitor tiempo real: $(pgrep -f monitor_tiempo_real.sh >/dev/null && echo "ACTIVO" || echo "INACTIVO")"
echo "=========================================="