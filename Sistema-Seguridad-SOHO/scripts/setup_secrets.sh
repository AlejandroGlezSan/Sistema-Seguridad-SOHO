#!/bin/bash
# Script de configuración de secretos para Sistema de Seguridad SOHO
# Versión: 1.0
# Fecha: 2024

# Incluir librería de manejo de errores
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/error_handling.sh"

CONFIG_DIR="/etc/seguridad-soho"
ENV_FILE="$CONFIG_DIR/.env"
TEMPLATE_FILE="$(dirname "$0")/../.env.template"

# Función para validar variables críticas
validate_critical_vars() {
    local missing_vars=()

    # Variables críticas que deben estar definidas
    local critical_vars=("ALERT_EMAIL" "SMTP_SERVER" "SMTP_PORT" "SMTP_USER")

    for var in "${critical_vars[@]}"; do
        if ! grep -q "^${var}=" "$ENV_FILE" 2>/dev/null || grep "^${var}=" "$ENV_FILE" | grep -q "=$"; then
            missing_vars+=("$var")
        fi
    done

    if [ ${#missing_vars[@]} -gt 0 ]; then
        error_exit "Variables críticas no definidas o vacías: ${missing_vars[*]}" $ERROR_CONFIG "Edite $ENV_FILE y configure las variables faltantes"
        return 1
    fi

    return 0
}

debug 2 "Iniciando configuración de secretos..."

# Verificar que somos root
if [ "$EUID" -ne 0 ]; then
    error_exit "Este script debe ejecutarse como root" $ERROR_PERMISOS
    exit 1
fi

# Crear directorio de configuración si no existe
if [ ! -d "$CONFIG_DIR" ]; then
    mkdir -p "$CONFIG_DIR"
    debug 2 "Directorio $CONFIG_DIR creado"
fi

# Copiar template si no existe el archivo .env
if [ ! -f "$ENV_FILE" ]; then
    if [ -f "$TEMPLATE_FILE" ]; then
        cp "$TEMPLATE_FILE" "$ENV_FILE"
        debug 2 "Archivo .env copiado desde template"
    else
        error_exit "No se encontró el archivo template .env.template" $ERROR_CONFIG
        exit 1
    fi
else
    debug 2 "Archivo .env ya existe, no se sobrescribirá"
fi

# Establecer permisos restrictivos (solo root puede leer/escribir)
chmod 600 "$ENV_FILE"
chown root:root "$ENV_FILE"
debug 2 "Permisos 600 establecidos en $ENV_FILE"

# Validar variables críticas
if validate_critical_vars; then
    debug 2 "Configuración de secretos completada exitosamente"
    warn "IMPORTANTE: Edite $ENV_FILE con sus valores reales" "Asegúrese de que las credenciales sean correctas antes de usar los scripts"
else
    error_exit "Configuración incompleta. Revise las variables críticas" $ERROR_CONFIG
    exit 1
fi