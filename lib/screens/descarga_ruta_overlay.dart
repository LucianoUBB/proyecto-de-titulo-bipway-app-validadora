import 'dart:async';
import 'package:flutter/material.dart';
import '../services/ruta_cache.dart';
import '../services/local_node_tracker.dart';
import '../services/chofer_service.dart';

/// Overlay de descarga de ruta con barra de progreso.
/// Se muestra cuando se están descargando los nodos de una ruta.
class DescargaRutaOverlay extends StatefulWidget {
  final int rutaId;
  final String nombreRuta;
  final Future<List<Checkpoint>> Function() onDescarga;
  final Function(List<Checkpoint>) onDescargaCompleta;
  final Function(String error)? onError;
  final int version;
  final Map<String, dynamic> config;

  const DescargaRutaOverlay({
    super.key,
    required this.rutaId,
    required this.nombreRuta,
    required this.onDescarga,
    required this.onDescargaCompleta,
    this.onError,
    this.version = 1,
    this.config = const {},
  });

  /// Mostrar el overlay de descarga
  static Future<void> mostrar({
    required BuildContext context,
    required int rutaId,
    required String nombreRuta,
    required Future<List<Checkpoint>> Function() onDescarga,
    required Function(List<Checkpoint>) onDescargaCompleta,
    Function(String error)? onError,
    int version = 1,
    Map<String, dynamic> config = const {},
  }) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => DescargaRutaOverlay(
        rutaId: rutaId,
        nombreRuta: nombreRuta,
        onDescarga: onDescarga,
        onDescargaCompleta: onDescargaCompleta,
        onError: onError,
        version: version,
        config: config,
      ),
    );
  }

  @override
  State<DescargaRutaOverlay> createState() => _DescargaRutaOverlayState();
}

class _DescargaRutaOverlayState extends State<DescargaRutaOverlay>
    with SingleTickerProviderStateMixin {
  double _progreso = 0.0;
  String _mensaje = 'Preparando descarga...';
  int _bytesDescargados = 0;
  int _bytesTotal = 0;
  bool _completado = false;
  bool _error = false;
  String? _mensajeError;
  late AnimationController _animController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );
    
    // Iniciar descarga después de un frame
    WidgetsBinding.instance.addPostFrameCallback((_) => _iniciarDescarga());
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _iniciarDescarga() async {
    try {
      setState(() {
        _mensaje = 'Conectando al servidor...';
        _progreso = 0.1;
      });
      
      // Simular progreso de conexión
      await Future.delayed(const Duration(milliseconds: 300));
      
      setState(() {
        _mensaje = 'Descargando nodos de la ruta...';
        _progreso = 0.3;
      });

      // Descargar datos
      final checkpoints = await widget.onDescarga();
      
      // Calcular tamaño estimado
      _bytesTotal = checkpoints.length * 80; // ~80 bytes por checkpoint
      _bytesDescargados = _bytesTotal;
      
      setState(() {
        _progreso = 0.8;
        _mensaje = 'Guardando en caché local...';
      });

      // Guardar en caché
      await RutaCache.guardar(
        rutaId: widget.rutaId,
        checkpoints: checkpoints,
        version: widget.version,
        config: widget.config,
      );

      // Descargar usuarios baneados
      setState(() {
        _progreso = 0.9;
        _mensaje = 'Descargando lista de usuarios baneados...';
      });

      try {
        final baneados = await ChoferService.descargarUsuariosBaneados();
        if (mounted) {
          final homeState = context.findAncestorStateOfType<State>();
          if (homeState != null && homeState.mounted) {
            // Notificar a home_chofer_screen para actualizar la lista
            // Se guarda en la variable de estado del widget padre
          }
        }
      } catch (_) {
        // Sin red — se usarán los baneados cacheados previos si existen
      }

      setState(() {
        _progreso = 1.0;
        _mensaje = '¡Mapa listo para ${widget.nombreRuta}!';
        _completado = true;
      });

      // Esperar un momento para que el usuario vea el mensaje de éxito
      await Future.delayed(const Duration(seconds: 1));

      // Cerrar overlay y notificar
      if (mounted) {
        Navigator.of(context).pop();
        widget.onDescargaCompleta(checkpoints);
      }
    } catch (e) {
      setState(() {
        _error = true;
        _mensajeError = e.toString();
        _mensaje = 'Error al descargar';
      });
      
      widget.onError?.call(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Icono animado
            AnimatedBuilder(
              animation: _pulseAnimation,
              builder: (context, child) {
                return Transform.scale(
                  scale: _pulseAnimation.value,
                  child: child,
                );
              },
              child: Icon(
                _completado
                    ? Icons.check_circle
                    : _error
                        ? Icons.error
                        : Icons.cloud_download,
                size: 64,
                color: _completado
                    ? Colors.green
                    : _error
                        ? Colors.red
                        : Colors.blue,
              ),
            ),
            const SizedBox(height: 16),
            
            // Título
            Text(
              _completado ? 'Descarga completa' : 'Descargando ruta',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            
            // Nombre de la ruta
            Text(
              widget.nombreRuta,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[600],
              ),
            ),
            const SizedBox(height: 16),
            
            // Barra de progreso
            if (!_error) ...[
              LinearProgressIndicator(
                value: _progreso,
                backgroundColor: Colors.grey[200],
                valueColor: AlwaysStoppedAnimation<Color>(
                  _completado ? Colors.green : Colors.blue,
                ),
                minHeight: 8,
              ),
              const SizedBox(height: 8),
              
              // Progreso porcentaje
              Text(
                '${(_progreso * 100).toInt()}%',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[600],
                ),
              ),
              const SizedBox(height: 8),
              
              // Tamaño descargado
              if (_bytesTotal > 0)
                Text(
                  '${RutaCache.formatearTamano(_bytesDescargados)} de ${RutaCache.formatearTamano(_bytesTotal)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey[500],
                  ),
                ),
            ],
            
            // Mensaje de error
            if (_error) ...[
              Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 8),
              Text(
                _mensajeError ?? 'Error desconocido',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.red[700]),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cerrar'),
              ),
            ],
            
            // Mensaje de estado
            if (!_error) ...[
              const SizedBox(height: 8),
              Text(
                _mensaje,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[600],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
