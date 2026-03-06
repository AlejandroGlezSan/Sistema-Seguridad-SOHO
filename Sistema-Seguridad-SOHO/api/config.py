"""
Configuración de la API REST
"""
import os
from datetime import timedelta

class Config:
    """Configuración base"""
    # JWT
    JWT_SECRET_KEY = os.environ.get('JWT_SECRET_KEY', 'dev-secret-key-change-in-production')
    JWT_ACCESS_TOKEN_EXPIRES = timedelta(hours=1)
    JWT_REFRESH_TOKEN_EXPIRES = timedelta(days=30)
    
    # Rate limiting
    RATELIMIT_DEFAULT = "100 per day; 20 per hour; 5 per minute"
    RATELIMIT_STORAGE_URL = "memory://"
    
    # API
    API_TITLE = "Sistema de Seguridad SOHO API"
    API_VERSION = "v1"
    
    # Logging
    LOG_DIR = "/var/log/seguridad-soho/api"
    AUDIT_LOG = f"{LOG_DIR}/audit.log"
    
    # Comandos permitidos (whitelist)
    ALLOWED_COMMANDS = {
        'fail2ban': [
            'fail2ban-client status',
            'fail2ban-client status JAIL',
            'fail2ban-client set JAIL unbanip IP'
        ],
        'clamav': [
            'clamscan --version',
            'freshclam --version',
            'systemctl status clamav-daemon'
        ],
        'firewall': [
            'iptables -L -n -v',
            'iptables-save'
        ]
    }

class DevelopmentConfig(Config):
    """Configuración de desarrollo"""
    DEBUG = True
    JWT_SECRET_KEY = 'dev-secret-key'

class ProductionConfig(Config):
    """Configuración de producción"""
    DEBUG = False
    # En producción, JWT_SECRET_KEY debe venir de variable de entorno
    JWT_SECRET_KEY = os.environ.get('JWT_SECRET_KEY')
    
    # Rate limiting con Redis en producción
    RATELIMIT_STORAGE_URL = os.environ.get('REDIS_URL', 'redis://localhost:6379/0')

# Mapa de configuraciones
config = {
    'development': DevelopmentConfig,
    'production': ProductionConfig,
    'default': DevelopmentConfig
}