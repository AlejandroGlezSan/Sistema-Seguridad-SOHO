#!/bin/bash
# Script de diagnóstico del sistema de seguridad SOHO
# Versión: 1.0
# Fecha: 2024

# Incluir librería de manejo de errores
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/error_handling.sh"

REPORT_FILE="/tmp/diagnostico-seguridad-$(date +%Y%m%d-%H%M%S).txt"
register_temp_file "$REPORT_FILE"

# Función para escribir en reporte
write_report() {
    echo "$1" >> "$REPORT_FILE"
    debug 2 "$1"
}

# Función para verificar servicio
check_service() {
    local service="$1"
    local description="$2"

    write_report "Verificando $description ($service)..."

    if systemctl is-active --quiet "$service" 2>/dev/null; then
        write_report "  ✓ ACTIVO"
        return 0
    else
        write_report "  ✗ INACTIVO/NO INSTALADO"
        return 1
    fi
}

# Función para verificar conectividad
check_connectivity() {
    local host="$1"
    local description="$2"

    write_report "Verificando conectividad a $description ($host)..."

    if retry 3 ping -c 1 -W 2 "$host" >/dev/null 2>&1; then
        write_report "  ✓ CONECTADO"
        return 0
    else
        write_report "  ✗ NO CONECTADO"
        return 1
    fi
}

# Función para verificar permisos de archivo
check_file_permissions() {
    local file="$1"
    local expected_perms="$2"
    local description="$3"

    write_report "Verificando permisos de $description ($file)..."

    if [ ! -e "$file" ]; then
        write_report "  ✗ ARCHIVO NO EXISTE"
        return 1
    fi

    local actual_perms
    actual_perms=$(stat -c "%a" "$file" 2>/dev/null || echo "unknown")

    if [ "$actual_perms" = "$expected_perms" ]; then
        write_report "  ✓ PERMISOS CORRECTOS ($expected_perms)"
        return 0
    else
        write_report "  ✗ PERMISOS INCORRECTOS (esperado: $expected_perms, actual: $actual_perms)"
        return 1
    fi
}

# Función para verificar directorio
check_directory() {
    local dir="$1"
    local description="$2"

    write_report "Verificando directorio $description ($dir)..."

    if validate_directory "$dir"; then
        write_report "  ✓ DIRECTORIO VÁLIDO"
        return 0
    else
        write_report "  ✗ DIRECTORIO INVÁLIDO"
        return 1
    fi
}

# Inicio del diagnóstico
write_report "=========================================="
write_report "DIAGNÓSTICO DEL SISTEMA DE SEGURIDAD SOHO"
write_report "Fecha: $(date)"
write_report "=========================================="
write_report ""

# Verificar pre-requisitos del sistema
write_report "1. PRE-REQUISITOS DEL SISTEMA"
write_report "-----------------------------"

# Verificar usuario root
if [ "$EUID" -eq 0 ]; then
    write_report "✓ Ejecutándose como root"
else
    write_report "⚠ Ejecutándose como usuario normal (algunas verificaciones pueden fallar)"
fi

# Verificar comandos críticos
critical_commands=("systemctl" "ping" "stat" "grep" "awk")
for cmd in "${critical_commands[@]}"; do
    if validate_command "$cmd"; then
        write_report "✓ Comando $cmd disponible"
    else
        write_report "✗ Comando $cmd no disponible"
    fi
done

write_report ""

# Verificar servicios de seguridad
write_report "2. SERVICIOS DE SEGURIDAD"
write_report "-------------------------"

services_ok=0
total_services=0

check_service "fail2ban" "Fail2Ban (protección contra ataques de fuerza bruta)" && ((services_ok++))
((total_services++))
check_service "clamav-daemon" "ClamAV Daemon (antivirus)" && ((services_ok++))
((total_services++))
check_service "clamav-freshclam" "ClamAV Freshclam (actualización de firmas)" && ((services_ok++))
((total_services++))
check_service "ssh" "SSH Server" && ((services_ok++))
((total_services++))
check_service "ufw" "UFW Firewall" && ((services_ok++))
((total_services++))
check_service "rsyslog" "RSyslog (logging)" && ((services_ok++))
((total_services++))

write_report ""
write_report "Resumen servicios: $services_ok/$total_services activos"

write_report ""

# Verificar conectividad de red
write_report "3. CONECTIVIDAD DE RED"
write_report "----------------------"

connectivity_ok=0
total_connectivity=0

check_connectivity "8.8.8.8" "Google DNS" && ((connectivity_ok++))
((total_connectivity++))
check_connectivity "1.1.1.1" "Cloudflare DNS" && ((connectivity_ok++))
((total_connectivity++))
check_connectivity "github.com" "GitHub" && ((connectivity_ok++))
((total_connectivity++))

write_report ""
write_report "Resumen conectividad: $connectivity_ok/$total_connectivity exitosa"

write_report ""

# Verificar archivos críticos
write_report "4. ARCHIVOS CRÍTICOS"
write_report "--------------------"

files_ok=0
total_files=0

check_file_permissions "/etc/passwd" "644" "archivo passwd" && ((files_ok++))
((total_files++))
check_file_permissions "/etc/shadow" "640" "archivo shadow" && ((files_ok++))
((total_files++))
check_file_permissions "/etc/ssh/sshd_config" "644" "configuración SSH" && ((files_ok++))
((total_files++))

# Verificar archivo de configuración de seguridad
if [ -f "/etc/seguridad-soho/.env" ]; then
    check_file_permissions "/etc/seguridad-soho/.env" "600" "archivo de configuración .env" && ((files_ok++))
    ((total_files++))
else
    write_report "⚠ Archivo /etc/seguridad-soho/.env no existe"
fi

write_report ""
write_report "Resumen archivos: $files_ok/$total_files con permisos correctos"

write_report ""

# Verificar directorios críticos
write_report "5. DIRECTORIOS CRÍTICOS"
write_report "-----------------------"

dirs_ok=0
total_dirs=0

check_directory "/var/log/seguridad-soho" "logs de seguridad" && ((dirs_ok++))
((total_dirs++))
check_directory "/etc/seguridad-soho" "configuración de seguridad" && ((dirs_ok++))
((total_dirs++))
check_directory "/var/lib/clamav" "base de datos ClamAV" && ((dirs_ok++))
((total_dirs++))

write_report ""
write_report "Resumen directorios: $dirs_ok/$total_dirs válidos"

write_report ""

# Verificar estado de firewall
write_report "6. ESTADO DEL FIREWALL"
write_report "----------------------"

if validate_command "ufw"; then
    write_report "Estado de UFW:"
    ufw status | head -20 >> "$REPORT_FILE" 2>/dev/null || write_report "  Error al obtener estado de UFW"
elif validate_command "iptables"; then
    write_report "Reglas de iptables:"
    iptables -L -n | head -20 >> "$REPORT_FILE" 2>/dev/null || write_report "  Error al obtener reglas de iptables"
else
    write_report "⚠ No se encontró UFW ni iptables"
fi

write_report ""

# Calcular puntuación general
total_checks=$((total_services + total_connectivity + total_files + total_dirs))
passed_checks=$((services_ok + connectivity_ok + files_ok + dirs_ok))
health_percentage=$((passed_checks * 100 / total_checks))

write_report "=========================================="
write_report "RESUMEN GENERAL"
write_report "=========================================="
write_report "Servicios: $services_ok/$total_services"
write_report "Conectividad: $connectivity_ok/$total_connectivity"
write_report "Archivos: $files_ok/$total_files"
write_report "Directorios: $dirs_ok/$total_dirs"
write_report ""
write_report "SALUD GENERAL: $health_percentage% ($passed_checks/$total_checks verificaciones exitosas)"

if [ $health_percentage -ge 80 ]; then
    write_report "Estado: EXCELENTE"
elif [ $health_percentage -ge 60 ]; then
    write_report "Estado: BUENO"
elif [ $health_percentage -ge 40 ]; then
    write_report "Estado: REGULAR"
else
    write_report "Estado: CRÍTICO - Requiere atención inmediata"
fi

write_report "=========================================="
write_report "Reporte completo guardado en: $REPORT_FILE"

# Mostrar resumen en pantalla
echo "Diagnóstico completado. Reporte guardado en: $REPORT_FILE"
echo "Salud del sistema: $health_percentage%"

# Salir con código basado en salud
if [ $health_percentage -ge 80 ]; then
    exit 0
elif [ $health_percentage -ge 50 ]; then
    exit $ERROR_GENERAL
else
    exit $ERROR_CONFIG
fi