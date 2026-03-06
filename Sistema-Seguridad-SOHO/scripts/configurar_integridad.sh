#!/bin/bash
# Script de configuración del sistema de integridad
# Versión: 1.0

# Incluir librería de logging
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/logging.sh"

# Configuración
INTEGRITY_DB="/var/lib/seguridad-soho/integridad.db"
LOG_DIR="/var/log/seguridad-soho"
CONFIG_DIR="/etc/seguridad-soho"

# Función para verificar dependencias
check_dependencies() {
    log_info "Verificando dependencias del sistema de integridad"

    local missing_deps=()

    if ! command -v sqlite3 >/dev/null 2>&1; then
        missing_deps+=("sqlite3")
    fi

    if ! command -v sha256sum >/dev/null 2>&1; then
        missing_deps+=("coreutils (sha256sum)")
    fi

    if ! command -v inotifywait >/dev/null 2>&1; then
        missing_deps+=("inotify-tools")
    fi

    if ! command -v jq >/dev/null 2>&1; then
        missing_deps+=("jq")
    fi

    if [ ${#missing_deps[@]} -gt 0 ]; then
        log_error "Dependencias faltantes: ${missing_deps[*]}"
        echo "Instale las dependencias faltantes:"
        echo "  Ubuntu/Debian: apt-get install sqlite3 coreutils inotify-tools jq"
        echo "  CentOS/RHEL: yum install sqlite coreutils inotify-tools jq"
        echo "  Arch: pacman -S sqlite coreutils inotify-tools jq"
        return 1
    fi

    log_info "Todas las dependencias están instaladas"
    return 0
}

# Función para crear directorios necesarios
create_directories() {
    log_info "Creando directorios necesarios"

    mkdir -p "$LOG_DIR/integrity" 2>/dev/null
    mkdir -p "$(dirname "$INTEGRITY_DB")" 2>/dev/null
    mkdir -p "/var/run/seguridad-soho" 2>/dev/null
    mkdir -p "/var/backups/seguridad-soho/integridad" 2>/dev/null

    # Ajustar permisos
    chown root:root "$(dirname "$INTEGRITY_DB")" 2>/dev/null
    chmod 755 "$(dirname "$INTEGRITY_DB")" 2>/dev/null

    chown root:root "$LOG_DIR/integrity" 2>/dev/null
    chmod 755 "$LOG_DIR/integrity" 2>/dev/null

    log_info "Directorios creados correctamente"
}

# Función para configurar rsyslog para logs de integridad
configure_rsyslog() {
    log_info "Configurando rsyslog para logs de integridad"

    local rsyslog_config="$CONFIG_DIR/rsyslog-integridad.conf"

    cat > "$rsyslog_config" << 'EOF'
# Reglas de rsyslog para logs de integridad
if $programname == 'seguridad-integridad' then {
    action(type="omfile" file="/var/log/seguridad-soho/integrity.log")
    stop
}

# Separar logs por tipo
if $programname == 'seguridad-integridad' and $msg contains 'CRITICAL' then {
    action(type="omfile" file="/var/log/seguridad-soho/integrity-critical.log")
}

if $programname == 'seguridad-integridad' and $msg contains 'WARNING' then {
    action(type="omfile" file="/var/log/seguridad-soho/integrity-warning.log")
}
EOF

    # Instalar configuración
    if [ -f "/etc/rsyslog.d/" ]; then
        cp "$rsyslog_config" "/etc/rsyslog.d/99-seguridad-integridad.conf"
        systemctl reload rsyslog 2>/dev/null || service rsyslog reload 2>/dev/null || true
        log_info "Configuración de rsyslog instalada"
    else
        log_warn "Directorio /etc/rsyslog.d/ no encontrado, configuración manual requerida"
    fi
}

# Función para configurar logrotate
configure_logrotate() {
    log_info "Configurando logrotate para logs de integridad"

    local logrotate_config="$CONFIG_DIR/logrotate-integridad.conf"

    cat > "$logrotate_config" << 'EOF'
/var/log/seguridad-soho/integrity*.log {
    daily
    rotate 30
    compress
    delaycompress
    missingok
    notifempty
    create 644 root root
    postrotate
        systemctl reload rsyslog >/dev/null 2>&1 || true
    endscript
}
EOF

    # Instalar configuración
    if [ -f "/etc/logrotate.d/" ]; then
        cp "$logrotate_config" "/etc/logrotate.d/seguridad-integridad"
        log_info "Configuración de logrotate instalada"
    else
        log_warn "Directorio /etc/logrotate.d/ no encontrado, configuración manual requerida"
    fi
}

# Función para configurar cron jobs
configure_cron() {
    log_info "Configurando tareas programadas"

    local cron_file="/etc/cron.d/seguridad-integridad"

    cat > "$cron_file" << EOF
# Tareas programadas para el sistema de integridad
# Verificación diaria a las 2:00 AM
0 2 * * * root $SCRIPT_DIR/../monitoring/verificar_integridad.sh verify

# Limpieza semanal de eventos antiguos (domingos a las 3:00 AM)
0 3 * * 0 root $SCRIPT_DIR/../tools/gestionar_integridad.sh cleanup 90

# Reporte semanal (domingos a las 4:00 AM)
0 4 * * 0 root $SCRIPT_DIR/../tools/alertas_logs.sh weekly-report

# Backup semanal de baseline (domingos a las 5:00 AM)
0 5 * * 0 root $SCRIPT_DIR/../tools/gestionar_integridad.sh export /var/backups/seguridad-soho/integridad/baseline-\$(date +\%Y\%m\%d).sql
EOF

    chmod 644 "$cron_file"
    log_info "Tareas programadas configuradas"
}

# Función para inicializar el sistema
initialize_system() {
    log_info "Inicializando sistema de integridad"

    # Crear baseline inicial
    if "$SCRIPT_DIR/../monitoring/verificar_integridad.sh" init; then
        log_info "Sistema de integridad inicializado correctamente"
    else
        log_error "Error inicializando el sistema de integridad"
        return 1
    fi
}

# Función para verificar configuración
verify_configuration() {
    log_info "Verificando configuración del sistema"

    local issues=0

    # Verificar base de datos
    if [ ! -f "$INTEGRITY_DB" ]; then
        log_error "Base de datos de integridad no existe"
        ((issues++))
    fi

    # Verificar permisos
    if [ -f "$INTEGRITY_DB" ] && [ ! -r "$INTEGRITY_DB" ]; then
        log_error "No se puede leer la base de datos de integridad"
        ((issues++))
    fi

    # Verificar servicios
    if ! pgrep -f "monitor_tiempo_real.sh" >/dev/null 2>&1; then
        log_warn "Monitor en tiempo real no está ejecutándose"
    fi

    # Verificar archivos críticos existen
    local critical_missing=0
    for file in "/etc/passwd" "/etc/shadow" "/etc/group"; do
        if [ ! -f "$file" ]; then
            ((critical_missing++))
        fi
    done

    if [ $critical_missing -gt 0 ]; then
        log_warn "$critical_missing archivos críticos faltantes"
    fi

    if [ $issues -eq 0 ]; then
        log_info "Configuración verificada correctamente"
        return 0
    else
        log_error "Se encontraron $issues problemas de configuración"
        return 1
    fi
}

# Función para mostrar estado del sistema
show_status() {
    echo "=== ESTADO DEL SISTEMA DE INTEGRIDAD ==="
    echo ""

    # Base de datos
    if [ -f "$INTEGRITY_DB" ]; then
        echo "✓ Base de datos: $(stat -c%s "$INTEGRITY_DB" 2>/dev/null || echo "desconocido") bytes"
        local baseline_count
        baseline_count=$(sqlite3 "$INTEGRITY_DB" "SELECT COUNT(*) FROM system_baseline;" 2>/dev/null || echo "error")
        echo "✓ Baselines: $baseline_count"
    else
        echo "✗ Base de datos: NO EXISTE"
    fi

    # Monitor en tiempo real
    if pgrep -f "monitor_tiempo_real.sh" >/dev/null 2>&1; then
        local pid
        pid=$(pgrep -f "monitor_tiempo_real.sh")
        echo "✓ Monitor tiempo real: ACTIVO (PID: $pid)"
    else
        echo "✗ Monitor tiempo real: INACTIVO"
    fi

    # Logs
    local log_count
    log_count=$(find "$LOG_DIR" -name "integrity*.log" 2>/dev/null | wc -l)
    echo "✓ Archivos de log: $log_count"

    # Eventos recientes
    local recent_events
    recent_events=$(find "$LOG_DIR" -name "integrity*.log" -exec grep -h '"timestamp"' {} \; 2>/dev/null | wc -l)
    echo "✓ Eventos registrados: $recent_events"

    echo ""
    echo "=== ACCIONES DISPONIBLES ==="
    echo "Verificar integridad: $SCRIPT_DIR/../monitoring/verificar_integridad.sh verify"
    echo "Gestión manual: $SCRIPT_DIR/../tools/gestionar_integridad.sh help"
    echo "Ver logs: tail -f $LOG_DIR/integrity.log"
}

# Función principal
main() {
    local action="${1:-install}"

    case "$action" in
        "install")
            log_info "Instalando sistema de monitoreo de integridad"

            if ! check_dependencies; then
                exit 1
            fi

            create_directories
            configure_rsyslog
            configure_logrotate
            configure_cron
            initialize_system

            if verify_configuration; then
                log_info "Instalación completada exitosamente"
                echo ""
                show_status
            else
                log_error "Instalación completada con errores"
                exit 1
            fi
            ;;
        "verify")
            verify_configuration
            ;;
        "status")
            show_status
            ;;
        "reconfigure")
            log_info "Reconfigurando sistema"
            configure_rsyslog
            configure_logrotate
            configure_cron
            verify_configuration
            ;;
        *)
            echo "Uso: $0 {install|verify|status|reconfigure}"
            echo ""
            echo "install    - Instalar/configurar el sistema completo"
            echo "verify     - Verificar configuración actual"
            echo "status     - Mostrar estado del sistema"
            echo "reconfigure - Reconfigurar servicios (rsyslog, logrotate, cron)"
            exit 1
            ;;
    esac
}

# Ejecutar si se llama directamente
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi