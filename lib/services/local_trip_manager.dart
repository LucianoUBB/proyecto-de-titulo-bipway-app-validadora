import 'fare_calculator.dart';
import 'local_node_tracker.dart';

/// Resultado de una validación anti-fraude
class AntiFraudeResult {
  final bool permitido;
  final String? mensaje;

  const AntiFraudeResult(this.permitido, [this.mensaje]);

  static const permitir = AntiFraudeResult(true);
  static AntiFraudeResult rechazar(String msg) => AntiFraudeResult(false, msg);
}

/// Viaje registrado localmente en la tablet
class LocalTrip {
  final int userIdPasajero;
  final int nodoCheckIn;
  final String direccionCheckIn; // Dirección al momento del check-in
  final DateTime fechaCheckIn;
  int? nodoCheckOut;
  DateTime? fechaCheckOut;
  int? tarifa; // Tarifa real del viaje completo (PESOS ENTEROS)
  int tarifaCobradaSubida; // Cobro inicial (TARIFA_MINIMA) — enteros
  int? cobroExtra; // Diferencia cobrada en bajada — enteros
  int? nodosRecorridos;
  bool completado;
  String? deudaPendiente; // Monto de deuda generada si saldo insuficiente

  LocalTrip({
    required this.userIdPasajero,
    required this.nodoCheckIn,
    required this.direccionCheckIn,
    required this.fechaCheckIn,
    this.nodoCheckOut,
    this.fechaCheckOut,
    this.tarifa,
    this.tarifaCobradaSubida = 0,
    this.cobroExtra,
    this.nodosRecorridos,
    this.completado = false,
    this.deudaPendiente,
  });

  Map<String, dynamic> toJson() => {
    'user_id_pasajero': userIdPasajero,
    'nodo_check_in': nodoCheckIn,
    'direccion_check_in': direccionCheckIn,
    'fecha_check_in': fechaCheckIn.toIso8601String(),
    'nodo_check_out': nodoCheckOut,
    'fecha_check_out': fechaCheckOut?.toIso8601String(),
    'tarifa': cobroExtra ?? tarifaCobradaSubida,
    'tarifa_real': tarifa,
    'monto_cobrado_subida': tarifaCobradaSubida,
    'cobro_extra': cobroExtra,
    'nodos_recorridos': nodosRecorridos,
    'completado': completado,
    'deuda_pendiente': deudaPendiente,
  };
}

/// Gestor de viajes locales en la tablet.
/// Registra check-in/out y calcula tarifas sin llamar al backend.
class LocalTripManager {
  final List<LocalTrip> _viajes = [];
  final LocalNodeTracker _tracker;
  final FareCalculator _fareCalculator;
  final int _busId;
  final int _rutaId;
  String _direccion;

  LocalTripManager({
    required LocalNodeTracker tracker,
    required FareCalculator fareCalculator,
    required int busId,
    required int rutaId,
    required String direccion,
  })  : _tracker = tracker,
        _fareCalculator = fareCalculator,
        _busId = busId,
        _rutaId = rutaId,
        _direccion = direccion;

  /// Dirección actual de la jornada
  String get direccion => _direccion;

  /// Actualizar dirección (al cambiar de IDA a VUELTA o viceversa)
  void actualizarDireccion(String nuevaDireccion) {
    _direccion = nuevaDireccion;
  }

  // ============================================================
  // Anti-fraude local
  // ============================================================

  /// Validar si la bajada es válida según anti-fraude local
  AntiFraudeResult validarBajada(int userIdPasajero, int nodoActual) {
    final trip = _viajes.where(
      (v) => v.userIdPasajero == userIdPasajero && !v.completado,
    ).firstOrNull;

    if (trip == null) {
      return AntiFraudeResult.rechazar('No hay viaje activo para este pasajero');
    }

    // Validar dirección: usar la dirección del check-in, no la actual
    if (trip.direccionCheckIn == 'IDA' && nodoActual <= trip.nodoCheckIn) {
      return AntiFraudeResult.rechazar(
        'Bajada inválida en IDA: nodo $nodoActual no está después del nodo de subida ${trip.nodoCheckIn}',
      );
    }
    if (trip.direccionCheckIn == 'VUELTA' && nodoActual >= trip.nodoCheckIn) {
      return AntiFraudeResult.rechazar(
        'Bajada inválida en VUELTA: nodo $nodoActual no está antes del nodo de subida ${trip.nodoCheckIn}',
      );
    }

    return AntiFraudeResult.permitir;
  }

  // ============================================================
  // Subida / Bajada
  // ============================================================

  /// Registrar check-in de un pasajero (subida)
  LocalTrip? registrarSubida(int userIdPasajero) {
    // Verificar si ya tiene viaje activo
    final activo = _viajes.where((v) => v.userIdPasajero == userIdPasajero && !v.completado).toList();
    if (activo.isNotEmpty) return null;

    final nodoActual = _tracker.checkpointActual;
    final trip = LocalTrip(
      userIdPasajero: userIdPasajero,
      nodoCheckIn: nodoActual?.id ?? 1,
      direccionCheckIn: _direccion,
      fechaCheckIn: DateTime.now(),
      tarifaCobradaSubida: _fareCalculator.cobroSubida,
    );
    _viajes.add(trip);
    return trip;
  }

  /// Registrar check-out de un pasajero (bajada) y calcular tarifa
  /// [saldoActual]: saldo del pasajero antes del viaje (para calcular deuda)
  LocalTrip? registrarBajada(int userIdPasajero, {double saldoActual = 0}) {
    final trip = _viajes.where((v) => v.userIdPasajero == userIdPasajero && !v.completado).firstOrNull;
    if (trip == null) return null;

    final nodoActual = _tracker.checkpointActual;
    trip.nodoCheckOut = nodoActual?.id ?? trip.nodoCheckIn;
    trip.fechaCheckOut = DateTime.now();
    trip.nodosRecorridos = (trip.nodoCheckOut! - trip.nodoCheckIn).abs().clamp(1, 9999);
    
    // Tarifa real del viaje completo + solo diferencia en bajada
    final tiposNodos = _obtenerTiposNodos(trip.nodoCheckIn, trip.nodoCheckOut!);
    trip.tarifa = _fareCalculator.calcularDiferenciado(tiposNodos);
    trip.cobroExtra = _fareCalculator.calcularDiferencia(tiposNodos, trip.tarifaCobradaSubida);

    // Deuda sobre el cobro extra (el backend ya debita la subida)
    if (trip.cobroExtra! > 0 && saldoActual < trip.cobroExtra!) {
      final deuda = trip.cobroExtra! - saldoActual;
      trip.deudaPendiente = deuda.toStringAsFixed(0);
    }

    trip.completado = true;
    return trip;
  }

  // ============================================================
  // Auto-cierre de viajes al terminal
  // ============================================================

  /// Cerrar todos los viajes activos al llegar a un nodo terminal
  /// Retorna la lista de viajes cerrados con sus tarifas
  List<LocalTrip> autoCerrarViajesTerminal(int terminalNodeId) {
    final viajesActivos = _viajes.where((v) => !v.completado).toList();
    final cerrados = <LocalTrip>[];

    for (final trip in viajesActivos) {
      trip.nodoCheckOut = terminalNodeId;
      trip.fechaCheckOut = DateTime.now();
      trip.nodosRecorridos = (terminalNodeId - trip.nodoCheckIn).abs().clamp(1, 9999);

      // Tarifa real hasta el terminal + solo diferencia
      final tiposNodos = _obtenerTiposNodos(trip.nodoCheckIn, terminalNodeId);
      trip.tarifa = _fareCalculator.calcularDiferenciado(tiposNodos);
      trip.cobroExtra = _fareCalculator.calcularDiferencia(tiposNodos, trip.tarifaCobradaSubida);
      trip.completado = true;
      cerrados.add(trip);
    }

    return cerrados;
  }

  /// Verificar si un nodo es terminal (nodo 1 o nodo 180)
  bool esTerminal(int nodoId) {
    return nodoId <= 1 || nodoId >= 180;
  }

  // ============================================================
  // Utilidades
  // ============================================================

  /// Obtener lista de tipos de nodo entre dos puntos.
  /// Cada extremo en nodo suelto suma 1 nodo extra; los terminales no expanden.
  /// Rango semiabierto [inicio, fin), consistente con backend.
  List<String> _obtenerTiposNodos(int nodoInicio, int nodoFin) {
    final tipos = <String>[];
    final checkpoints = _tracker.checkpoints;

    final lo = nodoInicio < nodoFin ? nodoInicio : nodoFin;
    final hi = nodoInicio < nodoFin ? nodoFin : nodoInicio;
    final inicio = esTerminal(lo) ? lo : lo - 1;
    final fin = esTerminal(hi) ? hi : hi + 1; // exclusivo: hi suelto queda incluido

    for (final cp in checkpoints) {
      if (cp.id >= inicio && cp.id < fin) {
        tipos.add(cp.tipo);
      }
    }

    return tipos;
  }

  /// Verificar si un pasajero tiene viaje activo
  bool tieneViajeActivo(int userIdPasajero) {
    return _viajes.any((v) => v.userIdPasajero == userIdPasajero && !v.completado);
  }

  /// Obtener viaje activo de un pasajero
  LocalTrip? obtenerViajeActivo(int userIdPasajero) {
    return _viajes.where((v) => v.userIdPasajero == userIdPasajero && !v.completado).firstOrNull;
  }

  /// Obtener viajes pendientes de sync al backend
  List<LocalTrip> get viajesPendientes =>
      _viajes.where((v) => v.completado).toList();

  /// Marcar viajes como sincronizados
  void marcarSync(List<LocalTrip> viajes) {
    for (final v in viajes) {
      final idx = _viajes.indexOf(v);
      if (idx >= 0) {
        // No eliminamos, solo marcamos como sync
      }
    }
  }

  /// Obtener todos los viajes (para sync batch)
  Map<String, dynamic> toBatchJson() {
    return {
      'bus_id': _busId,
      'ruta_id': _rutaId,
      'direccion': _direccion,
      'viajes': viajesPendientes.map((v) => v.toJson()).toList(),
    };
  }

  int get totalViajes => _viajes.length;
  int get viajesCompletados => _viajes.where((v) => v.completado).length;
}
