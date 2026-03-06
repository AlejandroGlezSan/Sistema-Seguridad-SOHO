#!/usr/bin/env python3
"""
API REST para Sistema de Seguridad SOHO
Punto de entrada principal
"""
import os
import logging
from flask import Flask, jsonify
from flask_jwt_extended import JWTManager
from flask_limiter import Limiter
from flask_limiter.util import get_remote_address
from flask_cors import CORS
from flask_swagger_ui import get_swaggerui_blueprint

# Importar configuración
from config import config

# Importar blueprints
from routes.fail2ban import fail2ban_bp
from routes.clamav import clamav_bp
from routes.firewall import firewall_bp
from routes.monitoring import monitoring_bp
from auth.jwt_handler import init_auth_routes

def create_app(config_name='default'):
    """Factory de aplicación Flask"""
    
    app = Flask(__name__)
    
    # Cargar configuración
    app.config.from_object(config[config_name])
    
    # Configurar logging
    if not os.path.exists(app.config['LOG_DIR']):
        os.makedirs(app.config['LOG_DIR'], exist_ok=True)
    
    logging.basicConfig(
        filename=app.config['AUDIT_LOG'],
        level=logging.INFO,
        format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
    )
    
    # Inicializar extensiones
    CORS(app)
    
    jwt = JWTManager(app)
    
    limiter = Limiter(
        app=app,
        key_func=get_remote_address,
        default_limits=[app.config['RATELIMIT_DEFAULT']],
        storage_uri=app.config['RATELIMIT_STORAGE_URL']
    )
    
    # Configurar Swagger UI
    SWAGGER_URL = '/api/docs'
    API_URL = '/static/swagger.json'
    
    swaggerui_blueprint = get_swaggerui_blueprint(
        SWAGGER_URL,
        API_URL,
        config={
            'app_name': "Sistema de Seguridad SOHO API"
        }
    )
    
    app.register_blueprint(swaggerui_blueprint, url_prefix=SWAGGER_URL)
    
    # Registrar blueprints
    app.register_blueprint(fail2ban_bp)
    app.register_blueprint(clamav_bp)
    app.register_blueprint(firewall_bp)
    app.register_blueprint(monitoring_bp)
    
    # Registrar rutas de autenticación
    init_auth_routes(app, jwt)
    
    # Manejador de errores global
    @app.errorhandler(404)
    def not_found(error):
        return jsonify({'error': 'Recurso no encontrado'}), 404
    
    @app.errorhandler(429)
    def ratelimit_handler(e):
        return jsonify({
            'error': 'Demasiadas solicitudes',
            'description': str(e.description)
        }), 429
    
    @app.errorhandler(500)
    def internal_error(error):
        app.logger.error(f'Error interno: {str(error)}')
        return jsonify({'error': 'Error interno del servidor'}), 500
    
    # Endpoint raíz
    @app.route('/')
    def index():
        return jsonify({
            'name': app.config['API_TITLE'],
            'version': app.config['API_VERSION'],
            'status': 'running',
            'documentation': '/api/docs',
            'endpoints': {
                'auth': '/api/v1/auth/login',
                'fail2ban': '/api/v1/fail2ban/jails',
                'clamav': '/api/v1/clamav/status',
                'firewall': '/api/v1/firewall/rules',
                'monitoring': '/api/v1/status',
                'logs': '/api/v1/logs/'
            }
        }), 200
    
    return app

if __name__ == '__main__':
    app = create_app(os.environ.get('FLASK_ENV', 'development'))
    app.run(host='0.0.0.0', port=5000, debug=app.config.get('DEBUG', False))