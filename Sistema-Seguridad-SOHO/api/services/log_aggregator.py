"""
Agregación y consulta de logs del sistema
"""
import os
import json
import gzip
from datetime import datetime, timedelta
import glob
import re

class LogAggregator:
    """Agregador de logs del sistema de seguridad"""
    
    def __init__(self, log_dir="/var/log/seguridad-soho"):
        self.log_dir = log_dir
    
    def _parse_json_log(self, line):
        """Parsear línea de log JSON"""
        try:
            return json.loads(line.strip())
        except:
            return None
    
    def _parse_timestamp(self, timestamp_str):
        """Parsear timestamp ISO"""
        try:
            return datetime.fromisoformat(timestamp_str.replace('Z', '+00:00'))
        except:
            return None
    
    def get_logs(self, log_type='all', hours=24, level=None, script=None, limit=100):
        """Obtener logs con filtros"""
        
        # Determinar archivos a buscar
        if log_type == 'all':
            pattern = f"{self.log_dir}/**/*.log"
        else:
            pattern = f"{self.log_dir}/**/{log_type}*.log"
        
        log_files = glob.glob(pattern, recursive=True)
        
        # También buscar archivos comprimidos
        gz_files = glob.glob(f"{pattern}.gz", recursive=True)
        log_files.extend(gz_files)
        
        # Límite de tiempo
        cutoff_time = datetime.utcnow() - timedelta(hours=hours)
        
        logs = []
        
        for log_file in log_files:
            try:
                # Abrir archivo (comprimido o normal)
                if log_file.endswith('.gz'):
                    f = gzip.open(log_file, 'rt')
                else:
                    f = open(log_file, 'r')
                
                with f:
                    for line in f:
                        log_entry = self._parse_json_log(line)
                        
                        if not log_entry:
                            continue
                        
                        # Filtrar por timestamp
                        timestamp = self._parse_timestamp(log_entry.get('timestamp', ''))
                        if timestamp and timestamp < cutoff_time:
                            continue
                        
                        # Filtrar por nivel
                        if level and log_entry.get('level') != level:
                            continue
                        
                        # Filtrar por script
                        if script and log_entry.get('script') != script:
                            continue
                        
                        logs.append(log_entry)
                        
                        if len(logs) >= limit:
                            break
                
                if len(logs) >= limit:
                    break
                    
            except Exception as e:
                print(f"Error leyendo {log_file}: {str(e)}")
                continue
        
        return sorted(logs, key=lambda x: x.get('timestamp', ''), reverse=True)[:limit]
    
    def get_statistics(self, days=7):
        """Obtener estadísticas de logs"""
        cutoff_time = datetime.utcnow() - timedelta(days=days)
        
        stats = {
            'total_events': 0,
            'by_level': {'ERROR': 0, 'WARN': 0, 'INFO': 0, 'DEBUG': 0},
            'by_script': {},
            'by_type': {}
        }
        
        pattern = f"{self.log_dir}/**/*.log"
        log_files = glob.glob(pattern, recursive=True)
        
        for log_file in log_files:
            try:
                with open(log_file, 'r') as f:
                    for line in f:
                        log_entry = self._parse_json_log(line)
                        
                        if not log_entry:
                            continue
                        
                        timestamp = self._parse_timestamp(log_entry.get('timestamp', ''))
                        if timestamp and timestamp < cutoff_time:
                            continue
                        
                        stats['total_events'] += 1
                        
                        # Por nivel
                        level = log_entry.get('level', 'UNKNOWN')
                        stats['by_level'][level] = stats['by_level'].get(level, 0) + 1
                        
                        # Por script
                        script = log_entry.get('script', 'unknown')
                        stats['by_script'][script] = stats['by_script'].get(script, 0) + 1
                        
                        # Por tipo de evento
                        event_type = log_entry.get('data', {}).get('event_type', 'unknown')
                        stats['by_type'][event_type] = stats['by_type'].get(event_type, 0) + 1
                        
            except Exception as e:
                continue
        
        return stats
    
    def search_logs(self, pattern, hours=24):
        """Buscar patrón en logs"""
        cutoff_time = datetime.utcnow() - timedelta(hours=hours)
        results = []
        
        pattern_re = re.compile(pattern, re.IGNORECASE)
        
        log_files = glob.glob(f"{self.log_dir}/**/*.log", recursive=True)
        
        for log_file in log_files:
            try:
                with open(log_file, 'r') as f:
                    for line in f:
                        if pattern_re.search(line):
                            log_entry = self._parse_json_log(line)
                            if log_entry:
                                timestamp = self._parse_timestamp(log_entry.get('timestamp', ''))
                                if timestamp and timestamp >= cutoff_time:
                                    results.append(log_entry)
            except Exception as e:
                continue
        
        return results