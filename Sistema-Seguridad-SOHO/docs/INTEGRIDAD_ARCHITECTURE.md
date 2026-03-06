# Arquitectura del Sistema de Monitoreo de Integridad de Archivos

## Visión General

El sistema de monitoreo de integridad de archivos proporciona protección continua contra modificaciones no autorizadas en archivos críticos del sistema SOHO. Utiliza una combinación de verificación programada, monitoreo en tiempo real y alertas inteligentes para detectar y reportar cambios.

## Componentes Principales

### 1. Base de Datos de Integridad (`/var/lib/seguridad-soho/integridad.db`)

**Estructura:**
- `file_integrity`: Almacena hashes SHA256, metadatos y estado de archivos monitoreados
- `integrity_events`: Historial de eventos de cambios detectados
- `system_baseline`: Información de baselines del sistema

**Protecciones:**
- Checksum SHA256 de la base de datos para detectar tampering
- Verificación de integridad SQLite automática
- Backups automáticos antes de modificaciones

### 2. Script de Verificación (`monitoring/verificar_integridad.sh`)

**Funcionalidades:**
- Generación de baseline inicial con hashes SHA256
- Verificación diaria de integridad
- Detección de archivos faltantes o modificados
- Actualización automática de hashes tras cambios legítimos

**Características de Seguridad:**
- Locks de archivo para prevenir ejecuciones concurrentes
- Verificación de timing constante para prevenir ataques de timing
- Delays aleatorios mínimos en verificaciones

### 3. Monitor en Tiempo Real (`monitoring/monitor_tiempo_real.sh`)

**Tecnologías:**
- inotify-tools para monitoreo de filesystem
- Detección inmediata de cambios en `/etc`
- Integración completa con sistema de logging

**Cobertura:**
- Archivos críticos: configuración de seguridad, sudoers, etc.
- Archivos importantes: passwd, hosts, servicios críticos
- Eventos monitoreados: MODIFY, CREATE, DELETE, MOVE

### 4. Herramienta de Gestión (`tools/gestionar_integridad.sh`)

**Funciones:**
- Actualización de baseline tras cambios autorizados
- Verificación bajo demanda
- Exportación/importación de baselines para backup
- Modo forense con historial completo de cambios

## Arquitectura de Seguridad

### Protección contra Amenazas

#### 1. Borrado de Base de Datos
- **Detección:** Checksum SHA256 verificado en cada acceso
- **Recuperación:** Baselines exportadas regularmente
- **Alerta:** Evento CRÍTICO generado automáticamente

#### 2. Modificaciones durante Escaneo
- **Prevención:** Locks exclusivos durante operaciones
- **Detección:** Verificación de integridad antes de cada escaneo
- **Recuperación:** Rollback automático si corrupción detectada

#### 3. Ataques de Timing
- **Mitigación:** Comparaciones de hash con timing constante
- **Ofuscación:** Delays aleatorios en verificaciones
- **Monitoreo:** Alertas para patrones de acceso sospechosos

### Niveles de Severidad

#### CRÍTICO
- Cambios en archivos binarios del sistema de seguridad
- Borrado de archivos críticos
- Modificaciones en configuración de autenticación
- Corrupción de base de datos de integridad

#### ADVERTENCIA
- Cambios en archivos de configuración importantes
- Nuevos archivos en directorios críticos
- Múltiples modificaciones en corto tiempo

## Flujo de Operación

### Inicialización
1. Creación de base de datos SQLite
2. Generación de baseline inicial
3. Configuración de checksum de protección
4. Inicio del monitor en tiempo real

### Monitoreo Continuo
1. Verificación diaria programada (cron)
2. Monitoreo en tiempo real de cambios
3. Análisis de patrones y correlaciones
4. Generación de alertas según severidad

### Mantenimiento
1. Actualización de baseline tras cambios autorizados
2. Limpieza de eventos antiguos (>90 días)
3. Verificación de integridad del sistema
4. Reportes semanales automáticos

## Recuperación de Desastres

### Escenario 1: Base de Datos Corrupta
```
1. Detectar corrupción via checksum
2. Generar alerta CRÍTICA
3. Restaurar desde backup más reciente
4. Verificar integridad restaurada
5. Regenerar baseline si necesario
```

### Escenario 2: Archivos Críticos Modificados
```
1. Detectar cambio via hash mismatch
2. Registrar evento con detalles
3. Generar alerta apropiada
4. Mantener backup del hash anterior
5. Esperar intervención manual para actualizar baseline
```

### Escenario 3: Sistema de Monitoreo Comprometido
```
1. Verificar integridad del propio sistema
2. Usar herramientas externas para validación
3. Restaurar desde medios confiables
4. Re-inicializar completamente el sistema
```

## Configuración y Despliegue

### Requisitos del Sistema
- Bash 4+
- sqlite3
- inotify-tools
- sha256sum (coreutils)
- jq (para análisis de logs)

### Instalación
```bash
# 1. Instalar dependencias
apt-get install sqlite3 inotify-tools jq

# 2. Inicializar sistema
./monitoring/verificar_integridad.sh init

# 3. Iniciar monitor en tiempo real
./monitoring/monitor_tiempo_real.sh start

# 4. Configurar cron para verificación diaria
echo "0 2 * * * /path/to/verificar_integridad.sh verify" | crontab -
```

### Configuración de Alertas
- Integración con sistema de logging existente
- Umbrales configurables para diferentes tipos de eventos
- Soporte para notificaciones por email
- Reportes semanales automáticos

## Métricas y Monitoreo

### KPIs Principales
- **Tasa de Detección:** Porcentaje de cambios detectados
- **Tiempo de Respuesta:** Latencia entre cambio y alerta
- **Falsos Positivos:** Alertas incorrectas por semana
- **Cobertura:** Porcentaje de archivos críticos monitoreados

### Logs y Auditoría
- Todos los eventos registrados en JSON estructurado
- Historial completo de cambios por archivo
- Estadísticas de rendimiento del sistema
- Reportes de cumplimiento y auditoría

## Limitaciones y Consideraciones

### Limitaciones Técnicas
- No protege contra ataques al kernel
- Dependiente de la integridad del filesystem subyacente
- Recursos limitados en sistemas embebidos

### Mejores Prácticas
- Mantener backups off-site de baselines
- Revisar regularmente alertas generadas
- Actualizar baseline solo tras cambios autorizados
- Monitorear rendimiento del sistema de monitoreo

### Mantenimiento
- Limpiar eventos antiguos regularmente
- Verificar integridad del sistema de monitoreo
- Actualizar hashes tras actualizaciones del sistema
- Probar recuperación de desastres periódicamente