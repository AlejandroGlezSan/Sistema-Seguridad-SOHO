# Manual de Usuario - Sistema de Seguridad SOHO

## 📋 Índice
1. [Introducción](#introducción)
2. [Requisitos del Sistema](#requisitos-del-sistema)
3. [Instalación](#instalación)
4. [Configuración Básica](#configuración-básica)
5. [Uso Diario](#uso-diario)
6. [Monitoreo y Alertas](#monitoreo-y-alertas)
7. [Solución de Problemas](#solución-de-problemas)
8. [Preguntas Frecuentes](#preguntas-frecuentes)

## 1. Introducción

El Sistema de Seguridad SOHO es una solución integral diseñada para proteger pequeñas oficinas y entornos domésticos contra amenazas de seguridad comunes. Incluye:

- **Fail2Ban**: Protección contra ataques de fuerza bruta
- **ClamAV**: Antivirus y detección de malware
- **Firewall iptables**: Control de tráfico de red
- **Sistema de monitoreo**: Alertas y reportes automáticos

## 2. Requisitos del Sistema

### Hardware Mínimo
- CPU: 1 GHz
- RAM: 512 MB
- Disco: 5 GB libres

### Software
- Sistema Operativo: Ubuntu 20.04 LTS o superior / Debian 11 o superior
- Kernel: Linux 5.4 o superior

## 3. Instalación

### Instalación Rápida
```bash
# Clonar o copiar los archivos
cd /ruta/del/proyecto

# Dar permisos de ejecución
chmod +x scripts/*.sh

# Ejecutar instalador principal
sudo ./scripts/01_instalacion_completa.sh
Instalación Manual por Componentes
bash
# Instalar solo Fail2Ban
sudo ./scripts/02_configurar_fail2ban.sh

# Instalar solo ClamAV
sudo ./scripts/03_configurar_clamav.sh

# Configurar firewall
sudo iptables-restore < config/iptables.rules
4. Configuración Básica
Fail2Ban
Los archivos de configuración principales están en:

/etc/fail2ban/jail.local - Configuración de servicios protegidos

/etc/fail2ban/filter.d/ - Filtros personalizados

Para ver el estado:

bash
sudo fail2ban-client status
sudo fail2ban-client status sshd
ClamAV
Archivos de configuración:

/etc/clamav/clamd.conf - Configuración del daemon

/etc/clamav/freshclam.conf - Configuración de actualizaciones

Comandos útiles:

bash
# Escaneo manual
sudo clamscan -r /directorio/a/escanear

# Actualizar firmas
sudo freshclam

# Ver estado
sudo systemctl status clamav-daemon
Firewall
Las reglas se aplican desde:

/etc/iptables.rules - Reglas principales

Verificar estado:

bash
sudo iptables -L -n -v
5. Uso Diario
Tareas Automatizadas
El sistema ejecuta automáticamente:

Diario (2:00 AM): Auditoría de seguridad

Semanal (Domingo 3:00 AM): Escaneo completo

Cada 30 minutos: Monitoreo de recursos

Diario (4:00 AM): Actualización de firmas

Ver Reportes
bash
# Ver último reporte de auditoría
cat /var/log/seguridad-soho/monitoreo/auditoria-$(date +%Y%m%d).txt

# Ver logs en tiempo real
tail -f /var/log/seguridad-soho/monitoreo/recursos.log
Comandos Útiles
bash
# Ver IPs baneadas
sudo fail2ban-client banned

# Desbanear una IP
sudo fail2ban-client set sshd unbanip 192.168.1.100

# Escaneo rápido con ClamAV
sudo /usr/local/bin/seguridad-soho/clamav-scan.sh
6. Monitoreo y Alertas
Alertas por Email
Para configurar alertas por email:

Instalar sendmail:

bash
sudo apt-get install sendmail mailutils
Configurar destinatario en los scripts:
Editar ALERT_EMAIL en los scripts de monitoreo

Tipos de Alertas
Críticas: Detección de virus, intentos de intrusión

Advertencias: Uso alto de recursos, múltiples fallos de login

Informativas: Reportes diarios, actualizaciones

Dashboard Web (Opcional)
Para instalar un dashboard web básico:

bash
# Instalar dependencias
sudo apt-get install apache2 php libapache2-mod-php

# Copiar archivos del dashboard
cp -r monitoring/web/* /var/www/html/seguridad/
7. Solución de Problemas
Fail2Ban no inicia
bash
# Verificar configuración
sudo fail2ban-client -d

# Ver logs
sudo tail -f /var/log/fail2ban.log
ClamAV no escanea
bash
# Verificar servicio
sudo systemctl status clamav-daemon

# Verificar permisos
sudo ls -la /var/lib/clamav/

# Reconstruir base de datos
sudo freshclam
Firewall bloquea servicios
bash
# Ver reglas activas
sudo iptables -L -n -v

# Permitir un puerto específico
sudo iptables -A INPUT -p tcp --dport 8080 -j ACCEPT

# Guardar cambios
sudo iptables-save > /etc/iptables.rules
8. Preguntas Frecuentes
¿Cómo añadir un servicio a Fail2Ban?
Crear filtro en /etc/fail2ban/filter.d/

Añadir jail en /etc/fail2ban/jail.local

Reiniciar Fail2Ban

¿Cómo excluir directorios del escaneo de ClamAV?
Editar /etc/clamav/clamd.conf y añadir:

text
ExcludePath ^/ruta/a/excluir
¿Cómo hacer backup de la configuración?
bash
# Backup automático
sudo ./tools/backup_config.sh

# Backup manual
sudo cp -r /etc/fail2ban /backup/
sudo cp /etc/iptables.rules /backup/
¿Cómo restaurar configuración?
bash
# Restaurar Fail2Ban
sudo cp /backup/jail.local /etc/fail2ban/
sudo systemctl restart fail2ban

# Restaurar firewall
sudo iptables-restore < /backup/iptables.rules
📞 Soporte
Para problemas o consultas:

Email: soporte@seguridad-soho.local

Documentación adicional: /usr/share/doc/seguridad-soho/

Última actualización: 2024
Versión: 1.0

text

### **README.md** (actualizado)
```markdown
# 🛡️ Sistema de Seguridad Integral - SOHO

Sistema de seguridad completo para pequeñas oficinas y entornos domésticos que incluye protección contra ataques de fuerza bruta, antivirus, firewall y monitoreo continuo.

## 📋 Tabla de Contenidos
- [Características](#-características)
- [Estructura del Proyecto](#-estructura-del-proyecto)
- [Requisitos](#-requisitos)
- [Instalación Rápida](#-instalación-rápida)
- [Configuración](#-configuración)
- [Uso](#-uso)
- [Monitoreo](#-monitoreo)
- [Solución de Problemas](#-solución-de-problemas)
- [Licencia](#-licencia)

## 🎯 Características

### 🔥 Fail2Ban
- Bloqueo automático de IPs maliciosas
- Protección para SSH, web services y más
- Configuración personalizable de baneos
- Filtros personalizados para aplicaciones comunes

### 🦠 ClamAV
- Escaneo en tiempo real de directorios críticos
- Actualizaciones automáticas de firmas
- Cuarentena automática de archivos infectados
- Reportes detallados de detecciones

### 🛑 Firewall iptables
- Reglas básicas de seguridad preconfiguradas
- Protección contra ataques comunes (XMAS, NULL, etc.)
- Limitación de conexiones por IP
- Logging de actividades sospechosas

### 📊 Monitoreo
- Auditoría diaria automática
- Alertas por email (opcional)
- Monitoreo de recursos del sistema
- Escaneo completo semanal
- Análisis de logs integrado

## 📁 Estructura del Proyecto
Sistema-Seguridad-SOHO/
├── scripts/
│ ├── 01_instalacion_completa.sh
│ ├── 02_configurar_fail2ban.sh
│ └── 03_configurar_clamav.sh
├── config/
│ ├── iptables.rules
│ ├── fail2ban-sshd.conf
│ ├── fail2ban-web.conf
│ └── clamav-scan.conf
├── monitoring/
│ ├── auditoria_diaria.sh
│ ├── escaneo_completo.sh
│ ├── monitor_recursos.sh
│ └── actualizar_firmas.sh
├── tools/
│ ├── analizar_logs.sh
│ └── limpiar_sistema.sh
├── docs/
│ └── MANUAL_USUARIO.md
├── logs/ # Logs del sistema (vacío inicialmente)
├── backups/ # Backups de configuraciones (vacío inicialmente)
└── README.md

text

## 💻 Requisitos

- **Sistema Operativo**: Ubuntu 20.04+ / Debian 11+
- **RAM**: 512 MB mínimo (1 GB recomendado)
- **Disco**: 5 GB libres
- **Permisos**: Acceso root

## 🚀 Instalación Rápida

```bash
# 1. Clonar o copiar el proyecto
git clone [URL_DEL_PROYECTO]
cd Sistema-Seguridad-SOHO

# 2. Dar permisos de ejecución
chmod +x scripts/*.sh monitoring/*.sh tools/*.sh

# 3. Ejecutar instalador completo
sudo ./scripts/01_instalacion_completa.sh

# 4. Verificar instalación
sudo systemctl status fail2ban clamav-daemon
⚙️ Configuración
Configuración básica después de la instalación
Fail2Ban: Ajusta las reglas según tus necesidades

bash
sudo nano /etc/fail2ban/jail.local
sudo systemctl restart fail2ban
ClamAV: Configura los directorios a escanear

bash
sudo nano /usr/local/bin/seguridad-soho/clamav-scan.sh
# Modifica la variable SCAN_DIRS
Firewall: Personaliza las reglas

bash
sudo nano /etc/iptables.rules
sudo iptables-restore < /etc/iptables.rules
Alertas por email: Configura el destinatario

bash
# Edita los scripts de monitoreo y cambia ALERT_EMAIL
sudo nano /usr/local/bin/seguridad-soho/auditoria_diaria.sh
📊 Uso
Comandos principales
bash
# Ver estado de Fail2Ban
sudo fail2ban-client status

# Ver IPs baneadas
sudo fail2ban-client banned

# Ejecutar escaneo manual de virus
sudo /usr/local/bin/seguridad-soho/clamav-scan.sh

# Ver últimos reportes
ls -la /var/log/seguridad-soho/monitoreo/

# Analizar logs
sudo ./tools/analizar_logs.sh

# Limpiar sistema
sudo ./tools/limpiar_sistema.sh
Tareas programadas automáticas
Horario	Tarea	Descripción
2:00 AM	Auditoría diaria	Revisión completa de logs y eventos
3:00 AM (domingo)	Escaneo completo	Análisis antivirus exhaustivo
Cada 30 min	Monitor de recursos	Verificación de CPU, RAM, disco
4:00 AM	Actualización de firmas	Actualiza bases de datos de virus
📈 Monitoreo
Ver logs en tiempo real
bash
# Log de recursos
tail -f /var/log/seguridad-soho/monitoreo/recursos.log

# Log de auditoría
tail -f /var/log/seguridad-soho/monitoreo/auditoria-$(date +%Y%m%d).txt

# Log de ClamAV
tail -f /var/log/clamav/clamav.log
Reportes
Los reportes se generan automáticamente en:

/var/log/seguridad-soho/monitoreo/auditoria-YYYYMMDD.txt

/var/log/seguridad-soho/monitoreo/escaneo-completo-YYYYMMDD.log

🔧 Solución de Problemas
Problema: Fail2Ban no bloquea IPs
bash
# Verificar configuración
sudo fail2ban-client -d

# Ver logs
sudo tail -f /var/log/fail2ban.log

# Reiniciar servicio
sudo systemctl restart fail2ban
Problema: ClamAV no se actualiza
bash
# Verificar conectividad
ping database.clamav.net

# Forzar actualización
sudo freshclam --verbose

# Ver logs
sudo tail -f /var/log/clamav/freshclam.log
Problema: Firewall bloquea servicios legítimos
bash
# Ver reglas activas
sudo iptables -L -n -v

# Permitir puerto específico
sudo iptables -A INPUT -p tcp --dport 8080 -j ACCEPT
sudo iptables-save > /etc/iptables.rules
⚠️ Advertencias Importantes
Siempre realiza copias de seguridad antes de modificar configuraciones

Prueba en un entorno controlado antes de implementar en producción

Comprende cada cambio antes de aplicarlo

Mantén el sistema actualizado regularmente

Revisa los logs periódicamente para detectar anomalías

📝 Licencia
Este proyecto está bajo la Licencia MIT. Ver el archivo LICENSE para más detalles.

🤝 Contribuciones
Las contribuciones son bienvenidas. Por favor:

Haz fork del proyecto

Crea una rama para tu feature

Envía un pull request

📞 Soporte
Para problemas o consultas:

📧 Email: soporte@seguridad-soho.local

📚 Documentación: docs/MANUAL_USUARIO.md

💬 Issues: [Repositorio de Issues]

Versión: 1.0 | Última actualización: 2024

text