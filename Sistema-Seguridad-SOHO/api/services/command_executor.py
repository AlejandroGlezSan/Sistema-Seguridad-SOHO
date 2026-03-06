"""
Ejecución segura de comandos del sistema
"""
import subprocess
import shlex
import re
from flask import current_app
import logging

logger = logging.getLogger(__name__)

class CommandExecutor:
    """Ejecutor seguro de comandos del sistema"""
    
    def __init__(self, allowed_commands):
        self.allowed_commands = allowed_commands
        self.command_cache = {}
    
    def _sanitize_input(self, command):
        """Sanitizar entrada de comando"""
        # Eliminar caracteres peligrosos
        dangerous = [';', '&&', '||', '`', '$', '|', '>', '<', '&']
        for char in dangerous:
            if char in command:
                raise ValueError(f"Carácter peligroso detectado: {char}")
        
        # Escapar el comando
        return shlex.quote(command)
    
    def _check_command_allowed(self, command_type, command):
        """Verificar si el comando está permitido"""
        if command_type not in self.allowed_commands:
            return False
        
        # Verificar contra whitelist
        base_command = command.split()[0] if command else ""
        for allowed in self.allowed_commands[command_type]:
            if allowed.startswith(base_command):
                return True
        
        return False
    
    def execute(self, command_type, command, timeout=30):
        """Ejecutar comando de forma segura"""
        
        # Verificar whitelist
        if not self._check_command_allowed(command_type, command):
            raise PermissionError(f"Comando no permitido: {command}")
        
        # Sanitizar
        safe_command = self._sanitize_input(command)
        
        logger.info(f"Ejecutando comando: {command_type} - {command}")
        
        try:
            # Ejecutar con timeout
            result = subprocess.run(
                command,
                shell=True,
                capture_output=True,
                text=True,
                timeout=timeout,
                check=False
            )
            
            return {
                'success': result.returncode == 0,
                'stdout': result.stdout,
                'stderr': result.stderr,
                'returncode': result.returncode
            }
            
        except subprocess.TimeoutExpired:
            logger.error(f"Timeout ejecutando comando: {command}")
            return {
                'success': False,
                'error': f'Timeout después de {timeout} segundos'
            }
        except Exception as e:
            logger.error(f"Error ejecutando comando: {str(e)}")
            return {
                'success': False,
                'error': str(e)
            }
    
    def execute_jail_command(self, jail, action, ip=None):
        """Ejecutar comandos específicos de jail"""
        if action == 'status':
            cmd = f"fail2ban-client status {jail}"
        elif action == 'unban' and ip:
            cmd = f"fail2ban-client set {jail} unbanip {ip}"
        else:
            raise ValueError(f"Acción no válida: {action}")
        
        return self.execute('fail2ban', cmd)