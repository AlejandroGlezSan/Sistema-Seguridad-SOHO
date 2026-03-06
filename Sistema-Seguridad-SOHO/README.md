cat > README.md << 'EOF'
# 🛡️ Sistema de Seguridad Integral - SOHO

Sistema de seguridad completo para pequeñas oficinas y entornos domésticos que incluye:
- 🔥 **Fail2Ban**: Protección contra ataques de fuerza bruta
- 🦠 **ClamAV**: Antivirus y detección de malware
- 🛑 **Firewall iptables**: Protección perimetral
- 📊 **Monitoreo**: Scripts para supervisión de seguridad

## 🎯 Características

### 1. Fail2Ban
- Bloqueo automático de IPs maliciosas
- Protección para SSH, Apache, Nginx
- Configuración personalizable de baneos

### 2. ClamAV
- Escaneo en tiempo real de directorios críticos
- Actualizaciones automáticas de firmas
- Reportes detallados de detecciones

### 3. Firewall iptables
- Reglas básicas de seguridad
- Protección contra ataques comunes
- Logs de actividad del firewall

### 4. Monitoreo de Integridad de Archivos
- **Verificación diaria** de hashes SHA256 para archivos críticos
- **Detección en tiempo real** de cambios usando inotify
- **Alertas automáticas** para modificaciones no autorizadas
- **Base de datos SQLite** para historial de cambios
- **Herramientas forenses** para análisis de modificaciones

### 5. Sistema de Alertas Inteligente
- **Detección de patrones** en logs de seguridad
- **Alertas por email** configurables
- **Reportes semanales** automáticos
- **Correlación de eventos** entre diferentes componentes

## � Sistema de Integridad de Archivos

### Instalación del Sistema de Integridad

```bash
# Instalar dependencias
sudo apt-get install sqlite3 inotify-tools jq

# Configurar sistema de integridad
sudo ./scripts/configurar_integridad.sh install

# Iniciar monitor en tiempo real
sudo ./monitoring/monitor_tiempo_real.sh start
```

### Verificación Manual

```bash
# Verificar integridad bajo demanda
sudo ./monitoring/verificar_integridad.sh verify

# Ver historial de cambios
sudo ./tools/gestionar_integridad.sh history

# Mostrar estadísticas
sudo ./tools/gestionar_integridad.sh stats
```

### Gestión de Baseline

```bash
# Actualizar baseline tras cambios autorizados
sudo ./tools/gestionar_integridad.sh update-baseline "post-update" "Actualización del sistema"

# Exportar baseline para backup
sudo ./tools/gestionar_integridad.sh export /path/to/backup.sql

# Importar baseline
sudo ./tools/gestionar_integridad.sh import /path/to/backup.sql
```

### Alertas y Monitoreo

El sistema genera alertas automáticas:
- **CRÍTICO**: Cambios en archivos binarios o configuración crítica
- **ADVERTENCIA**: Modificaciones en archivos importantes
- **Reportes semanales**: Resumen de actividad de integridad

### Archivos Protegidos

- `/etc/fail2ban/*.conf` - Configuración Fail2Ban
- `/etc/clamav/*.conf` - Configuración ClamAV
- `/etc/iptables.rules` - Reglas de firewall
- `/etc/passwd`, `/etc/shadow`, `/etc/group` - Usuarios del sistema
- `/etc/sudoers*` - Configuración sudo

### 5. Estructura
Sistema-Seguridad-SOHO/
├── scripts/           # Scripts de instalación y mantenimiento
├── config/            # Archivos de configuración
├── logs/              # Logs del sistema de seguridad
├── backups/           # Copias de seguridad de configuraciones
├── docs/              # Documentación y manuales
├── monitoring/        # Scripts de monitoreo
└── tools/             # Herramientas auxiliares de seguridad

### ⚠️ Advertencia
Este sistema modifica configuraciones críticas de seguridad.
Siempre:

1- Realiza copias de seguridad

2- Prueba en entorno controlado

3- Comprende cada cambio antes de aplicarlo

