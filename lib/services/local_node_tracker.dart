import 'dart:async';
import 'dart:math';
import 'package:geolocator/geolocator.dart';

/// Checkpoint/nodo de la ruta
class Checkpoint {
  final int id;
  final String nombre;
  final double latitud;
  final double longitud;
  final int orden;
  final String tipo; // "ciudad" o "abierto"

  Checkpoint({
    required this.id,
    required this.nombre,
    required this.latitud,
    required this.longitud,
    required this.orden,
    this.tipo = 'abierto',
  });

  factory Checkpoint.fromJson(Map<String, dynamic> json) {
    return Checkpoint(
      id: json['id'],
      nombre: json['nombre'] ?? '',
      latitud: (json['latitud'] as num).toDouble(),
      longitud: (json['longitud'] as num).toDouble(),
      orden: json['orden'] ?? json['id'],
      tipo: json['tipo'] ?? 'abierto',
    );
  }
}

/// Tracking local de nodos del bus.
/// Detecta automáticamente qué checkpoint está cerca según GPS.
class LocalNodeTracker {
  List<Checkpoint> _checkpoints = [];
  int _ultimoCheckpointId = -1;
  int _nodosRecorridos = 0;
  bool _activo = false;
  Timer? _timer;

  // Distancia máxima para considerar "cerca" de un checkpoint (en metros)
  static const double _radioDetectacion = 200.0;

  // Callbacks
  Function(int checkpointId, String nombre)? onNuevoCheckpoint;

  /// Inicializar con los checkpoints de la ruta
  void init(List<Checkpoint> checkpoints) {
    _checkpoints = List.from(checkpoints)..sort((a, b) => a.orden.compareTo(b.orden));
    _ultimoCheckpointId = -1;
    _nodosRecorridos = 0;
  }

  /// Iniciar tracking periódico de GPS
  void startTracking() {
    if (_activo) return;
    _activo = true;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _verificarPosicion());
  }

  /// Detener tracking
  void stopTracking() {
    _activo = false;
    _timer?.cancel();
    _timer = null;
  }

  /// Obtener posición actual y verificar proximidad a checkpoints
  Future<void> _verificarPosicion() async {
    try {
      final posicion = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 10),
      );
      _verificarCheckpoints(posicion.latitude, posicion.longitude);
    } catch (_) {
      // Ignorar errores de GPS
    }
  }

  /// Verificar si la posición actual está cerca de algún checkpoint
  void _verificarCheckpoints(double lat, double lng) {
    for (final cp in _checkpoints) {
      if (cp.id == _ultimoCheckpointId) continue;

      final distancia = _calcularDistancia(lat, lng, cp.latitud, cp.longitud);
      if (distancia <= _radioDetectacion) {
        _ultimoCheckpointId = cp.id;
        _nodosRecorridos++;
        onNuevoCheckpoint?.call(cp.id, cp.nombre);
        break;
      }
    }
  }

  /// Calcular distancia entre dos puntos (aproximación, sin Haversine exacto)
  double _calcularDistancia(double lat1, double lng1, double lat2, double lng2) {
    // Aproximación simple: 1 grado lat ≈ 111km, 1 grado lng ≈ 111km * cos(lat)
    final cosLat = cos(lat1 * pi / 180);
    final dLat = (lat2 - lat1) * 111000;
    final dLng = (lng2 - lng1) * 111000 * cosLat;
    return sqrt(dLat * dLat + dLng * dLng);
  }

  /// Forzar verificación con una posición específica (para testing)
  void verificarConPosicion(double lat, double lng) {
    _verificarCheckpoints(lat, lng);
  }

  /// Nodo/checkpoint actual (el más cercano)
  Checkpoint? get checkpointActual {
    if (_checkpoints.isEmpty) return null;
    return _checkpoints.firstWhere(
      (cp) => cp.id == _ultimoCheckpointId,
      orElse: () => _checkpoints.first,
    );
  }

  /// Lista de todos los checkpoints de la ruta
  List<Checkpoint> get checkpoints => List.unmodifiable(_checkpoints);

  /// IDs de todos los checkpoints visitados
  List<int> get checkpointsVisitados {
    if (_ultimoCheckpointId < 0) return [];
    return _checkpoints
        .where((cp) => cp.orden <= (_checkpoints.firstWhere((c) => c.id == _ultimoCheckpointId).orden))
        .map((cp) => cp.id)
        .toList();
  }

  /// Número de nodos recorridos desde el inicio del tracking
  int get nodosRecorridos => _nodosRecorridos;

  /// Reiniciar contador (nuevo viaje)
  void reiniciar() {
    _ultimoCheckpointId = -1;
    _nodosRecorridos = 0;
  }

  void dispose() {
    stopTracking();
  }
}
