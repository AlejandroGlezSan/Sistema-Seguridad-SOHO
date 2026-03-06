"""
Endpoints para ClamAV
"""
from flask import Blueprint, request, jsonify
from flask_jwt_extended import jwt_required
from ..auth.jwt_handler import role_required
from ..services.command_executor import CommandExecutor
from ..config import Config
import os
import subprocess
from datetime import datetime

# Blueprint
clamav_bp = Blueprint('clamav', __name__, url_prefix='/api/v1/clamav')

# Executor
executor = CommandExecutor(Config.ALLOWED_COMMANDS)

@clamav_bp.route('/status', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_status():
    """Obtener estado de ClamAV"""
    
    # Verificar servicio clamav-daemon
    result = executor.execute('clamav', 'systemctl status clamav-daemon')
    
    if not result['success']:
        return jsonify({'error': 'ClamAV no está funcionando'}), 500
    
    # Verificar freshclam
    freshclam_result = executor.execute('clamav', 'systemctl status clamav-freshclam')
    
    # Obtener versión
    version_result = executor.execute('clamav', 'clamscan --version')
    
    status = {
        'daemon': 'active' if result['success'] else 'inactive',
        'freshclam': 'active' if freshclam_result['success'] else 'inactive',
        'version': version_result['stdout'].split('\n')[0] if version_result['success'] else 'unknown'
    }
    
    return jsonify(status), 200

@clamav_bp.route('/last-scan', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_last_scan():
    """Obtener información del último escaneo"""
    
    scan_log = "/var/log/seguridad-soho/clamav/scheduled-scan.log"
    
    if not os.path.exists(scan_log):
        return jsonify({'error': 'No hay logs de escaneo'}), 404
    
    try:
        with open(scan_log, 'r') as f:
            lines = f.readlines()
        
        # Buscar último escaneo
        last_scan = {}
        for line in reversed(lines):
            if '=== Escaneo programado:' in line:
                last_scan['timestamp'] = line.split('=== Escaneo programado:')[1].strip()
                break
        
        # Buscar resultados
        infected = 0
        scanned = 0
        for line in reversed(lines):
            if 'Infected files:' in line:
                infected = int(line.split(':')[1].strip())
            if 'Scanned files:' in line:
                scanned = int(line.split(':')[1].strip())
        
        last_scan['scanned_files'] = scanned
        last_scan['infected_files'] = infected
        
        return jsonify(last_scan), 200
        
    except Exception as e:
        return jsonify({'error': str(e)}), 500

@clamav_bp.route('/scan', methods=['POST'])
@jwt_required()
@role_required('admin')
def start_scan():
    """Iniciar escaneo bajo demanda"""
    
    data = request.get_json() or {}
    scan_type = data.get('type', 'quick')
    directory = data.get('directory', '/home')
    
    # Validar directorio
    if not os.path.exists(directory):
        return jsonify({'error': f'Directorio no existe: {directory}'}), 400
    
    # Construir comando según tipo
    if scan_type == 'quick':
        cmd = f"clamscan -r --bell -i {directory} --exclude-dir='^/proc' --exclude-dir='^/sys'"
    elif scan_type == 'full':
        cmd = f"clamscan -r --bell -i /home /var/www /etc /tmp /var/tmp --exclude-dir='^/proc' --exclude-dir='^/sys'"
    else:
        return jsonify({'error': 'Tipo de escaneo inválido'}), 400
    
    # Ejecutar en background (no esperar resultado)
    scan_id = datetime.now().strftime('%Y%m%d_%H%M%S')
    log_file = f"/var/log/seguridad-soho/clamav/scan_{scan_id}.log"
    
    # Ejecutar en proceso separado
    import threading
    
    def run_scan():
        with open(log_file, 'w') as f:
            subprocess.run(cmd, shell=True, stdout=f, stderr=subprocess.STDOUT)
    
    thread = threading.Thread(target=run_scan)
    thread.daemon = True
    thread.start()
    
    return jsonify({
        'message': 'Escaneo iniciado',
        'scan_id': scan_id,
        'type': scan_type,
        'directory': directory,
        'log_file': log_file
    }), 202

@clamav_bp.route('/scan/<scan_id>', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_scan_status(scan_id):
    """Obtener estado de un escaneo específico"""
    
    log_file = f"/var/log/seguridad-soho/clamav/scan_{scan_id}.log"
    
    if not os.path.exists(log_file):
        return jsonify({'error': f'Escaneo no encontrado: {scan_id}'}), 404
    
    try:
        with open(log_file, 'r') as f:
            content = f.read()
        
        # Determinar si está completo
        is_complete = '----------- SCAN SUMMARY -----------' in content
        
        # Extraer estadísticas si está completo
        stats = {}
        if is_complete:
            for line in content.split('\n'):
                if ':' in line:
                    key, value = line.split(':', 1)
                    stats[key.strip()] = value.strip()
        
        return jsonify({
            'scan_id': scan_id,
            'status': 'completed' if is_complete else 'running',
            'stats': stats,
            'log': content[-1000:] if not is_complete else content  # Últimas 1000 líneas si está corriendo
        }), 200
        
    except Exception as e:
        return jsonify({'error': str(e)}), 500

@clamav_bp.route('/signatures', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_signatures_info():
    """Obtener información de firmas de virus"""
    
    # Obtener fecha de última actualización
    freshclam_log = "/var/log/clamav/freshclam.log"
    
    if not os.path.exists(freshclam_log):
        return jsonify({'error': 'Log de freshclam no encontrado'}), 404
    
    try:
        with open(freshclam_log, 'r') as f:
            lines = f.readlines()
        
        # Buscar última actualización
        last_update = None
        signature_count = 0
        
        for line in reversed(lines):
            if 'Database updated' in line:
                last_update = line.strip()
                # Extraer número de firmas
                import re
                match = re.search(r'(\d+)', line)
                if match:
                    signature_count = int(match.group(1))
                break
        
        return jsonify({
            'last_update': last_update,
            'signature_count': signature_count,
            'database_version': signature_count
        }), 200
        
    except Exception as e:
        return jsonify({'error': str(e)}), 500