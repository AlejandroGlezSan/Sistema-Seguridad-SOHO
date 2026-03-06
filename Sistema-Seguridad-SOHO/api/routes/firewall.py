"""
Endpoints para firewall iptables
"""
from flask import Blueprint, request, jsonify
from flask_jwt_extended import jwt_required
from ..auth.jwt_handler import role_required
from ..services.command_executor import CommandExecutor
from ..config import Config
import re

# Blueprint
firewall_bp = Blueprint('firewall', __name__, url_prefix='/api/v1/firewall')

# Executor
executor = CommandExecutor(Config.ALLOWED_COMMANDS)

@firewall_bp.route('/rules', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_rules():
    """Obtener reglas activas de iptables"""
    
    result = executor.execute('firewall', 'iptables -L -n -v')
    
    if not result['success']:
        return jsonify({'error': result.get('stderr', 'Error desconocido')}), 500
    
    # Parsear reglas
    rules = []
    current_chain = None
    
    for line in result['stdout'].split('\n'):
        line = line.strip()
        
        if not line:
            continue
        
        # Detectar cadena
        if line.startswith('Chain '):
            current_chain = line.split()[1]
            policy = line.split('policy')[1].split()[0] if 'policy' in line else 'unknown'
            rules.append({
                'chain': current_chain,
                'policy': policy,
                'rules': []
            })
        elif current_chain and re.match(r'^\d+', line):
            # Es una regla
            parts = line.split()
            if len(parts) >= 8:
                rule = {
                    'target': parts[0],
                    'prot': parts[1],
                    'opt': parts[2],
                    'source': parts[3],
                    'destination': parts[4],
                    'description': ' '.join(parts[7:]) if len(parts) > 7 else ''
                }
                rules[-1]['rules'].append(rule)
    
    return jsonify({
        'chains': rules,
        'total_rules': sum(len(chain['rules']) for chain in rules)
    }), 200

@firewall_bp.route('/rules', methods=['POST'])
@jwt_required()
@role_required('admin')
def add_rule():
    """Añadir regla al firewall"""
    
    data = request.get_json()
    
    if not data:
        return jsonify({'error': 'Datos requeridos'}), 400
    
    # Validar campos requeridos
    required = ['chain', 'protocol', 'dport', 'action']
    for field in required:
        if field not in data:
            return jsonify({'error': f'Campo requerido: {field}'}), 400
    
    # Construir comando
    cmd = f"iptables -A {data['chain']} -p {data['protocol']} --dport {data['dport']} -j {data['action']}"
    
    if 'source' in data:
        cmd += f" -s {data['source']}"
    
    # Ejecutar
    result = executor.execute('firewall', cmd)
    
    if not result['success']:
        return jsonify({'error': result.get('stderr', 'Error añadiendo regla')}), 500
    
    # Guardar reglas
    save_result = executor.execute('firewall', 'iptables-save > /etc/iptables.rules')
    
    return jsonify({
        'message': 'Regla añadida correctamente',
        'rule': data
    }), 201

@firewall_bp.route('/rules/<int:rule_num>', methods=['DELETE'])
@jwt_required()
@role_required('admin')
def delete_rule(rule_num):
    """Eliminar regla del firewall"""
    
    data = request.get_json() or {}
    chain = data.get('chain', 'INPUT')
    
    cmd = f"iptables -D {chain} {rule_num}"
    
    result = executor.execute('firewall', cmd)
    
    if not result['success']:
        return jsonify({'error': result.get('stderr', 'Error eliminando regla')}), 500
    
    # Guardar reglas
    executor.execute('firewall', 'iptables-save > /etc/iptables.rules')
    
    return jsonify({
        'message': f'Regla {rule_num} eliminada de cadena {chain}'
    }), 200

@firewall_bp.route('/stats', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_stats():
    """Obtener estadísticas del firewall"""
    
    result = executor.execute('firewall', 'iptables -L -n -v -x')
    
    if not result['success']:
        return jsonify({'error': 'No se pudo obtener estadísticas'}), 500
    
    stats = {
        'packets': 0,
        'bytes': 0,
        'chains': {}
    }
    
    current_chain = None
    
    for line in result['stdout'].split('\n'):
        if line.startswith('Chain '):
            current_chain = line.split()[1]
            stats['chains'][current_chain] = {
                'packets': 0,
                'bytes': 0,
                'rules': 0
            }
        elif current_chain and re.match(r'^\s*\d+', line):
            parts = line.strip().split()
            if len(parts) >= 2 and parts[0].isdigit():
                stats['chains'][current_chain]['packets'] += int(parts[0])
                stats['chains'][current_chain]['bytes'] += int(parts[1])
                stats['chains'][current_chain]['rules'] += 1
                stats['packets'] += int(parts[0])
                stats['bytes'] += int(parts[1])
    
    return jsonify(stats), 200