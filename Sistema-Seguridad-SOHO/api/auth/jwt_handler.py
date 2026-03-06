"""
Manejo de autenticación JWT y roles de usuario
"""
from flask import request, jsonify
from flask_jwt_extended import create_access_token, create_refresh_token, jwt_required, get_jwt_identity
from functools import wraps
import hashlib
import hmac
import os

# Usuarios simulados (en producción usar base de datos)
USERS = {
    'admin': {
        'password_hash': hashlib.sha256('admin123'.encode()).hexdigest(),
        'role': 'admin'
    },
    'viewer': {
        'password_hash': hashlib.sha256('viewer123'.encode()).hexdigest(),
        'role': 'viewer'
    }
}

def authenticate_user(username, password):
    """Autenticar usuario"""
    if username not in USERS:
        return None
    
    password_hash = hashlib.sha256(password.encode()).hexdigest()
    if not hmac.compare_digest(password_hash, USERS[username]['password_hash']):
        return None
    
    return {
        'username': username,
        'role': USERS[username]['role']
    }

def role_required(required_role):
    """Decorador para verificar roles"""
    def decorator(f):
        @wraps(f)
        @jwt_required()
        def decorated_function(*args, **kwargs):
            current_user = get_jwt_identity()
            
            # Obtener rol del usuario (debería venir del token)
            # En implementación real, el rol estaría en los claims del JWT
            user_role = current_user.get('role', 'viewer')
            
            if required_role == 'admin' and user_role != 'admin':
                return jsonify({'error': 'Se requieren privilegios de administrador'}), 403
            
            return f(*args, **kwargs)
        return decorated_function
    return decorator

def init_auth_routes(app, jwt):
    """Inicializar rutas de autenticación"""
    
    @app.route('/api/v1/auth/login', methods=['POST'])
    def login():
        """Login de usuario"""
        data = request.get_json()
        
        if not data or 'username' not in data or 'password' not in data:
            return jsonify({'error': 'Usuario y contraseña requeridos'}), 400
        
        user = authenticate_user(data['username'], data['password'])
        
        if not user:
            return jsonify({'error': 'Credenciales inválidas'}), 401
        
        # Crear tokens
        access_token = create_access_token(
            identity={'username': user['username'], 'role': user['role']}
        )
        refresh_token = create_refresh_token(
            identity={'username': user['username'], 'role': user['role']}
        )
        
        return jsonify({
            'access_token': access_token,
            'refresh_token': refresh_token,
            'token_type': 'bearer',
            'expires_in': 3600,  # 1 hora
            'user': user
        }), 200
    
    @app.route('/api/v1/auth/refresh', methods=['POST'])
    @jwt_required(refresh=True)
    def refresh():
        """Refrescar token de acceso"""
        current_user = get_jwt_identity()
        new_token = create_access_token(identity=current_user)
        
        return jsonify({
            'access_token': new_token,
            'token_type': 'bearer',
            'expires_in': 3600
        }), 200
    
    @app.route('/api/v1/auth/me', methods=['GET'])
    @jwt_required()
    def me():
        """Obtener información del usuario actual"""
        current_user = get_jwt_identity()
        return jsonify({'user': current_user}), 200