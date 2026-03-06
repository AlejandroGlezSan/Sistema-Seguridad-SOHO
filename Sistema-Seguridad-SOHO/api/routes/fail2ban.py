"""
Endpoints para Fail2Ban
"""
from flask import Blueprint, request, jsonify
from flask_jwt_extended import jwt_required
from flask_limiter import Limiter
from flask_limiter.util import get_remote_address
from ..auth.jwt_handler import role_required
from ..services.command_executor import CommandExecutor
from ..config import Config

# Blueprint
fail2ban_bp = Blueprint('fail2ban', __name__, url_prefix='/api/v1/fail2ban')

# Executor
executor = CommandExecutor(Config.ALLOWED_COMMANDS)

@fail2ban_bp.route('/jails', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_jails():
    """Listar todas las jails de Fail2Ban"""
    
    result = executor.execute('fail2ban', 'fail2ban-client status')
    
    if not result['success']:
        return jsonify({'error': result.get('stderr', 'Error desconocido')}), 500
    
    # Parsear output
    lines = result['stdout'].split('\n')
    jails = []
    
    for line in lines:
        if 'Jail list' in line:
            jail_list = line.split(':')[1].strip()
            jails = [j.strip() for j in jail_list.split(',') if j.strip()]
            break
    
    return jsonify({
        'jails': jails,
        'total': len(jails)
    }), 200

@fail2ban_bp.route('/banned', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_banned_ips():
    """Listar todas las IPs baneadas"""
    
    # Obtener lista de jails
    status_result = executor.execute('fail2ban', 'fail2ban-client status')
    
    if not status_result['success']:
        return jsonify({'error': 'No se pudo obtener estado de Fail2Ban'}), 500
    
    # Extraer jails
    jails = []
    for line in status_result['stdout'].split('\n'):
        if 'Jail list' in line:
            jail_list = line.split(':')[1].strip()
            jails = [j.strip() for j in jail_list.split(',') if j.strip()]
            break
    
    banned_ips = {}
    
    for jail in jails:
        result = executor.execute('fail2ban', f"fail2ban-client status {jail}")
        
        if result['success']:
            ips = []
            for line in result['stdout'].split('\n'):
                if 'Banned IP list' in line:
                    ip_list = line.split(':')[1].strip()
                    if ip_list:
                        ips = [ip.strip() for ip in ip_list.split(' ') if ip.strip()]
                    break
            
            banned_ips[jail] = ips
    
    return jsonify({
        'banned_ips': banned_ips,
        'total': sum(len(ips) for ips in banned_ips.values())
    }), 200

@fail2ban_bp.route('/unban/<ip>', methods=['POST'])
@jwt_required()
@role_required('admin')
def unban_ip(ip):
    """Desbanear una IP de todas las jails"""
    
    data = request.get_json() or {}
    jail = data.get('jail')
    
    if jail:
        # Desbanear de jail específica
        result = executor.execute_jail_command(jail, 'unban', ip)
        
        if result['success']:
            return jsonify({
                'message': f'IP {ip} desbaneada de {jail}',
                'jail': jail,
                'ip': ip
            }), 200
        else:
            return jsonify({'error': result.get('stderr', 'Error desconocido')}), 500
    
    else:
        # Obtener lista de jails
        status_result = executor.execute('fail2ban', 'fail2ban-client status')
        
        if not status_result['success']:
            return jsonify({'error': 'No se pudo obtener estado de Fail2Ban'}), 500
        
        # Extraer jails
        jails = []
        for line in status_result['stdout'].split('\n'):
            if 'Jail list' in line:
                jail_list = line.split(':')[1].strip()
                jails = [j.strip() for j in jail_list.split(',') if j.strip()]
                break
        
        # Desbanear de todas las jails
        unbanned = []
        failed = []
        
        for jail_name in jails:
            result = executor.execute_jail_command(jail_name, 'unban', ip)
            if result['success']:
                unbanned.append(jail_name)
            else:
                failed.append(jail_name)
        
        return jsonify({
            'message': f'IP {ip} procesada',
            'unbanned_from': unbanned,
            'failed_in': failed
        }), 200

@fail2ban_bp.route('/jail/<jail>', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_jail_status(jail):
    """Obtener estado de una jail específica"""
    
    result = executor.execute_jail_command(jail, 'status')
    
    if not result['success']:
        return jsonify({'error': result.get('stderr', 'Error desconocido')}), 500
    
    # Parsear output
    status = {}
    banned_ips = []
    
    for line in result['stdout'].split('\n'):
        if 'Status' in line:
            status['status'] = line.split(':')[1].strip()
        elif 'Total banned' in line:
            status['total_banned'] = line.split(':')[1].strip()
        elif 'Total failures' in line:
            status['total_failures'] = line.split(':')[1].strip()
        elif 'Currently banned' in line:
            status['currently_banned'] = line.split(':')[1].strip()
        elif 'Banned IP list' in line:
            ip_list = line.split(':')[1].strip()
            if ip_list:
                banned_ips = [ip.strip() for ip in ip_list.split(' ') if ip.strip()]
    
    return jsonify({
        'jail': jail,
        'status': status,
        'banned_ips': banned_ips
    }), 200