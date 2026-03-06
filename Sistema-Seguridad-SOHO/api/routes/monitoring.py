"""
Endpoints para monitoreo y logs
"""
from flask import Blueprint, request, jsonify
from flask_jwt_extended import jwt_required
from ..auth.jwt_handler import role_required
from ..services.log_aggregator import LogAggregator
from ..services.command_executor import CommandExecutor
from ..config import Config
from prometheus_client import generate_latest, Counter, Gauge, Histogram
import psutil
import platform
from datetime import datetime

# Blueprint
monitoring_bp = Blueprint('monitoring', __name__, url_prefix='/api/v1')

# Servicios
log_aggregator = LogAggregator()
executor = CommandExecutor(Config.ALLOWED_COMMANDS)

# Métricas Prometheus
request_count = Counter('api_requests_total', 'Total de requests a la API', ['method', 'endpoint'])
active_users = Gauge('active_users', 'Usuarios activos')
request_duration = Histogram('request_duration_seconds', 'Duración de requests')

@monitoring_bp.route('/status', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_system_status():
    """Obtener estado de todos los servicios"""
    
    request_count.labels(method='GET', endpoint='/status').inc()
    
    status = {
        'timestamp': datetime.utcnow().isoformat(),
        'hostname': platform.node(),
        'services': {},
        'system': {}
    }
    
    # Servicios de seguridad
    services = ['fail2ban', 'clamav-daemon', 'clamav-freshclam', 'ssh']
    
    for service in services:
        result = executor.execute('fail2ban' if service == 'fail2ban' else 'clamav', 
                                   f"systemctl is-active {service}")
        status['services'][service] = 'active' if result['success'] else 'inactive'
    
    # Sistema
    status['system']['cpu'] = psutil.cpu_percent(interval=1)
    status['system']['memory'] = psutil.virtual_memory()._asdict()
    status['system']['disk'] = psutil.disk_usage('/')._asdict()
    status['system']['uptime'] = psutil.boot_time()
    
    return jsonify(status), 200

@monitoring_bp.route('/logs/<log_type>', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_logs(log_type):
    """Consultar logs por tipo"""
    
    request_count.labels(method='GET', endpoint=f'/logs/{log_type}').inc()
    
    # Parámetros de consulta
    hours = request.args.get('hours', default=24, type=int)
    level = request.args.get('level')
    script = request.args.get('script')
    limit = request.args.get('limit', default=100, type=int)
    
    logs = log_aggregator.get_logs(
        log_type=log_type,
        hours=hours,
        level=level,
        script=script,
        limit=limit
    )
    
    return jsonify({
        'log_type': log_type,
        'hours': hours,
        'total': len(logs),
        'logs': logs
    }), 200

@monitoring_bp.route('/logs/search', methods=['GET'])
@jwt_required()
@role_required('viewer')
def search_logs():
    """Buscar en logs"""
    
    pattern = request.args.get('q')
    hours = request.args.get('hours', default=24, type=int)
    
    if not pattern:
        return jsonify({'error': 'Patrón de búsqueda requerido (q)'}), 400
    
    results = log_aggregator.search_logs(pattern, hours)
    
    return jsonify({
        'pattern': pattern,
        'hours': hours,
        'total': len(results),
        'results': results
    }), 200

@monitoring_bp.route('/logs/stats', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_logs_stats():
    """Obtener estadísticas de logs"""
    
    days = request.args.get('days', default=7, type=int)
    
    stats = log_aggregator.get_statistics(days=days)
    
    return jsonify(stats), 200

@monitoring_bp.route('/metrics', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_metrics():
    """Obtener métricas Prometheus"""
    
    return generate_latest(), 200, {'Content-Type': 'text/plain'}

@monitoring_bp.route('/health', methods=['GET'])
def health_check():
    """Health check para balanceadores de carga"""
    
    return jsonify({
        'status': 'healthy',
        'timestamp': datetime.utcnow().isoformat()
    }), 200

@monitoring_bp.route('/resources', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_resources():
    """Obtener recursos del sistema en tiempo real"""
    
    resources = {
        'timestamp': datetime.utcnow().isoformat(),
        'cpu': {
            'percent': psutil.cpu_percent(interval=1),
            'count': psutil.cpu_count(),
            'load_avg': psutil.getloadavg()
        },
        'memory': {
            'total': psutil.virtual_memory().total,
            'available': psutil.virtual_memory().available,
            'percent': psutil.virtual_memory().percent,
            'used': psutil.virtual_memory().used,
            'free': psutil.virtual_memory().free
        },
        'disk': {
            'total': psutil.disk_usage('/').total,
            'used': psutil.disk_usage('/').used,
            'free': psutil.disk_usage('/').free,
            'percent': psutil.disk_usage('/').percent
        },
        'network': {
            'connections': len(psutil.net_connections()),
            'stats': psutil.net_io_counters()._asdict()
        }
    }
    
    return jsonify(resources), 200

@monitoring_bp.route('/alerts', methods=['GET'])
@jwt_required()
@role_required('viewer')
def get_alerts():
    """Obtener alertas recientes"""
    
    hours = request.args.get('hours', default=24, type=int)
    
    # Buscar logs de alertas
    alert_logs = log_aggregator.get_logs(
        log_type='all',
        hours=hours,
        level='ERROR'
    )
    
    # Filtrar solo alertas de seguridad
    security_alerts = [
        log for log in alert_logs 
        if 'event_type' in log.get('data', {})
    ]
    
    return jsonify({
        'hours': hours,
        'total': len(security_alerts),
        'alerts': security_alerts
    }), 200