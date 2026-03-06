#!/bin/bash
# Librería de validación común para scripts de seguridad SOHO
# Versión: 1.0
# Fecha: 2024

# Función para validar que un archivo existe y es legible
# Uso: validate_file_exists "/ruta/al/archivo"
# Retorna: 0 si válido, 1 si no
validate_file_exists() {
    local file_path="$1"

    if [ -z "$file_path" ]; then
        log_secure "ERROR: validate_file_exists - ruta de archivo vacía"
        return 1
    fi

    if [ ! -f "$file_path" ]; then
        log_secure "ERROR: validate_file_exists - archivo no existe: $file_path"
        return 1
    fi

    if [ ! -r "$file_path" ]; then
        log_secure "ERROR: validate_file_exists - archivo no es legible: $file_path"
        return 1
    fi

    return 0
}

# Función para validar directorio y permisos
# Uso: validate_directory "/ruta/al/directorio" [permisos_esperados]
# Retorna: 0 si válido, 1 si no
validate_directory() {
    local dir_path="$1"
    local expected_perms="$2"  # Opcional, ej: "755"

    if [ -z "$dir_path" ]; then
        log_secure "ERROR: validate_directory - ruta de directorio vacía"
        return 1
    fi

    if [ ! -d "$dir_path" ]; then
        log_secure "ERROR: validate_directory - directorio no existe: $dir_path"
        return 1
    fi

    if [ ! -r "$dir_path" ] || [ ! -x "$dir_path" ]; then
        log_secure "ERROR: validate_directory - directorio no tiene permisos de lectura/ejecución: $dir_path"
        return 1
    fi

    if [ -n "$expected_perms" ]; then
        local actual_perms
        actual_perms=$(stat -c "%a" "$dir_path" 2>/dev/null || echo "")
        if [ "$actual_perms" != "$expected_perms" ]; then
            log_secure "ADVERTENCIA: validate_directory - permisos esperados $expected_perms, actuales $actual_perms: $dir_path"
        fi
    fi

    return 0
}

# Función para validar formato de dirección IP
# Uso: validate_ip "192.168.1.1"
# Retorna: 0 si válido, 1 si no
validate_ip() {
    local ip="$1"

    if [ -z "$ip" ]; then
        return 1
    fi

    # Regex para IPv4
    if [[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
        # Verificar que cada octeto esté entre 0-255
        IFS='.' read -ra octets <<< "$ip"
        for octet in "${octets[@]}"; do
            if [ "$octet" -gt 255 ] || [ "$octet" -lt 0 ]; then
                return 1
            fi
        done
        return 0
    fi

    return 1
}

# Función para sanitizar entrada (escapar caracteres especiales)
# Uso: sanitized=$(sanitize_input "$input")
sanitize_input() {
    local input="$1"

    # Usar printf para escapar caracteres especiales
    printf '%q' "$input"
}

# Función para validar que un comando existe
# Uso: validate_command "comando"
# Retorna: 0 si existe, 1 si no
validate_command() {
    local cmd="$1"

    if [ -z "$cmd" ]; then
        log_secure "ERROR: validate_command - nombre de comando vacío"
        return 1
    fi

    if ! command -v "$cmd" >/dev/null 2>&1; then
        log_secure "ERROR: validate_command - comando no encontrado: $cmd"
        return 1
    fi

    return 0
}

# Función auxiliar para logging seguro (debe estar definida en el script principal)
# Si no está definida, definir una básica
if ! declare -f log_secure >/dev/null; then
    log_secure() {
        echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" >&2
    }
fi

# Ejemplos de uso y casos de prueba (comentados)
# Para probar las funciones, descomentar y ejecutar:
#
# # Prueba validate_file_exists
# validate_file_exists "/etc/passwd" && echo "Archivo válido" || echo "Archivo inválido"
# validate_file_exists "/no/existe" && echo "OK" || echo "ERROR esperado"
#
# # Prueba validate_directory
# validate_directory "/tmp" && echo "Directorio válido" || echo "Directorio inválido"
#
# # Prueba validate_ip
# validate_ip "192.168.1.1" && echo "IP válida" || echo "IP inválida"
# validate_ip "256.1.1.1" && echo "OK" || echo "ERROR esperado"
#
# # Prueba sanitize_input
# dangerous_input="; rm -rf / ;"
# safe_input=$(sanitize_input "$dangerous_input")
# echo "Original: $dangerous_input"
# echo "Sanitizado: $safe_input"
#
# # Prueba validate_command
# validate_command "ls" && echo "Comando existe" || echo "Comando no existe"
# validate_command "comando_inexistente" && echo "OK" || echo "ERROR esperado"