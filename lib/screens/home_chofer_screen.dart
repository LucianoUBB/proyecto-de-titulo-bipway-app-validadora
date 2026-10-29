import 'dart:async';
import 'package:flutter/material.dart';
import '../services/chofer_service.dart';
import '../services/feedback_service.dart';
import '../services/paso_nodo_service.dart';
// NFC oculto temporalmente — reactivar cuando se implemente bien
// (imports de servicios se dejan para que el código residual compile; no se invocan)
import '../services/nfc_reader_service.dart';
import '../services/nfc_hce_reader_service.dart';
import '../services/fare_calculator.dart';
import '../services/local_node_tracker.dart';
import '../services/local_trip_manager.dart';
import '../services/ruta_cache.dart';
import 'perfil_chofer_screen.dart';
import 'qr_reader_screen.dart';
// import 'nfc_reader_screen.dart';
import 'descarga_ruta_overlay.dart';

class HomeChoferScreen extends StatefulWidget {
  const HomeChoferScreen({super.key});

  @override
  State<HomeChoferScreen> createState() => _HomeChoferScreenState();
}

class _HomeChoferScreenState extends State<HomeChoferScreen> {
  bool _jornadaActiva = false;
  int _busId = 0;
  int _rutaId = 1;
  String _direccion = 'IDA';
  double _recaudacion = 0;
  int _viajesTotales = 0;
  int _pasajerosABordo = 0;
  bool _isLoading = true;
  int _syncPendientes = 0;
  bool _nfcEmisionActiva = false;
  bool _isDiagnosticRunning = false;
  List<int> _usuariosBaneados = [];
  Timer? _pasoNodoTimer;
  Timer? _refreshTimer;
  Timer? _actividadTimer;
  Timer? _presenciaTimer;
  String _ultimaActividad = '';
  final Map<int, DateTime> _ultimosEscaneosNfc = {};

  // Servicios locales (inicializados al iniciar jornada)
  FareCalculator? _fareCalculator;
  LocalNodeTracker? _nodeTracker;
  LocalTripManager? _tripManager;

  @override
  void initState() {
    super.initState();
    _verificarJornada();
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_jornadaActiva) _refreshStats();
    });
  }

  @override
  void dispose() {
    _pasoNodoTimer?.cancel();
    _refreshTimer?.cancel();
    _actividadTimer?.cancel();
    _presenciaTimer?.cancel();
    _nodeTracker?.dispose();
    super.dispose();
  }

  void _iniciarPresenciaTimer() {
    _presenciaTimer?.cancel();
    ChoferService.registrarPresencia();
    _presenciaTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted || !_jornadaActiva) return;
      ChoferService.registrarPresencia();
    });
  }

  void _detenerPresenciaTimer() {
    _presenciaTimer?.cancel();
    _presenciaTimer = null;
  }

  Future<void> _verificarJornada() async {
    setState(() => _isLoading = true);
    try {
      final result = await ChoferService.jornadaActual();
      if (result['exito'] == true && result['jornada'] != null) {
        final jornada = result['jornada'];
        setState(() {
          _jornadaActiva = true;
          _busId = jornada['bus_id'] ?? 0;
          _rutaId = jornada['ruta_id'] ?? 1;
          _recaudacion = (result['recaudacion_acumulada'] ?? 0).toDouble();
          _viajesTotales = result['viajes_realizados'] ?? 0;
          _pasajerosABordo = result['pasajeros_a_bordo'] ?? 0;
        });
        _iniciarQrTimer();
        // NFC oculto temporalmente — reactivar cuando se implemente bien
        // _iniciarNfcLectura();
        _descargarDatosJornada();
        _iniciarPresenciaTimer();
      } else {
        setState(() => _jornadaActiva = false);
      }
    } catch (e) {
      setState(() => _jornadaActiva = false);
    }
    setState(() => _isLoading = false);
  }

  Future<void> _refreshStats() async {
    try {
      final result = await ChoferService.jornadaActual();
      if (result['exito'] == true && mounted) {
        setState(() {
          _recaudacion = (result['recaudacion_acumulada'] ?? 0).toDouble();
          _viajesTotales = result['viajes_realizados'] ?? 0;
          _pasajerosABordo = result['pasajeros_a_bordo'] ?? 0;
        });
      }
    } catch (_) {}

    // Actualizar contador de sync pendientes
    try {
      final stats = await PasoNodoService.getStats();
      if (mounted) {
        setState(() {
          _syncPendientes = stats['pending_paso_nodo'] ?? 0;
        });
      }
    } catch (_) {}
  }

  void _iniciarQrTimer() {
    _registrarPasoNodoPeriodico();
    // Polling de actividad cada 4 segundos
    _actividadTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_jornadaActiva) _verificarActividad();
    });
  }

  /// Registro periódico de paso-nodo para todos los viajes activos del bus.
  void _registrarPasoNodoPeriodico() {
    if (!_jornadaActiva) return;
    _pasoNodoTimer?.cancel();
    PasoNodoService.registrarPasoNodoBus(busId: _busId);
    _pasoNodoTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (!mounted || !_jornadaActiva) return;
      PasoNodoService.registrarPasoNodoBus(busId: _busId);
    });
  }

  Future<void> _verificarActividad() async {
    try {
      final response = await ChoferService.verificarActividad(
        busId: _busId,
        desde: _ultimaActividad,
      );

      if (response['exito'] == true && response['actividad'] == true) {
        _registrarPasoNodoPeriodico();
        setState(() {
          _ultimaActividad = response['timestamp'] ?? '';
        });
        _refreshStats();
      }
    } catch (_) {}
  }

  // NFC lectura continua — detecta tags del pasajero automáticamente
  void _iniciarNfcLectura() {
    NfcReaderService.startContinuousReading();
    setState(() => _nfcEmisionActiva = true);

    // Escuchar tags NFC del Kotlin nativo
    NfcHceReaderService.onTagRead.listen((text) {
      if (!mounted || !_jornadaActiva) return;
      _procesarNfcFromText(text);
    });
  }

  // Diagnóstico ACR1552U IV — panel completo de testing NFC
  Future<void> _diagnosticarAcr1552u() async {
    if (_isDiagnosticRunning) return;
    setState(() => _isDiagnosticRunning = true);

    try {
      final result = await NfcHceReaderService.diagnoseAcr1552u();

      if (!mounted) return;

      final success = result['success'] == true;
      final diagnostics = result['diagnostics'] as Map<String, dynamic>?;

      if (!success || diagnostics == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result['error']?.toString() ?? 'Error desconocido'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      // Mostrar panel de testing completo
      _showDiagnosticPanel(diagnostics);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isDiagnosticRunning = false);
    }
  }

  void _showDiagnosticPanel(Map<String, dynamic> diagnostics) {
    showDialog(
      context: context,
      builder: (context) => _DiagnosticPanel(diagnostics: diagnostics),
    );
  }

  Widget _diagRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  /// Descargar tarifas y ruta del backend al inicio de jornada
  Future<void> _descargarDatosJornada() async {
    try {
      // Intentar cargar desde caché primero
      final checkpointsCache = await RutaCache.cargar(_rutaId);
      if (checkpointsCache != null && checkpointsCache.isNotEmpty) {
        // Usar caché local
        final configCache = await RutaCache.obtenerConfig(_rutaId);
        _cargarDatosLocales(checkpointsCache, config: configCache);
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Ruta cargada desde caché: ${checkpointsCache.length} nodos'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        }
        
        // Verificar actualizaciones en background
        _verificarActualizaciones();
        return;
      }
      
      // No hay caché, obtener info del servidor para el overlay
      final versionInfo = await ChoferService.verificarVersionRuta(_rutaId);
      final rutaData = versionInfo ?? {};
      
      // No hay caché, mostrar overlay de descarga
      if (mounted) {
        // Descargar datos primero para tener tarifas
        final datos = await ChoferService.descargarDatosJornada();
        final tarifas = datos?['tarifas'] as Map<String, dynamic>? ?? {};

        await DescargaRutaOverlay.mostrar(
          context: context,
          rutaId: _rutaId,
          nombreRuta: rutaData['nombre'] ?? 'Ruta #$_rutaId',
          version: rutaData['version'] ?? 1,
          config: {
            ...tarifas,
            'km_total': rutaData['km_total'] ?? tarifas['km_total'] ?? 82.5,
            'tarifa_total': rutaData['tarifa_total'] ?? tarifas['tarifa_total_ruta'] ?? 4800.0,
            'punto_medio': rutaData['punto_medio'] ?? tarifas['punto_medio'] ?? 90,
          },
          onDescarga: () async {
            if (datos == null) throw Exception('No se pudieron descargar los datos');
            return (datos['ruta']?['checkpoints'] as List?)
                    ?.map((c) => Checkpoint.fromJson(c))
                    .toList() ??
                [];
          },
          onDescargaCompleta: (checkpoints) {
            final configCompleto = {
              ...tarifas,
              'km_total': rutaData['km_total'] ?? tarifas['km_total'] ?? 82.5,
              'tarifa_total': rutaData['tarifa_total'] ?? tarifas['tarifa_total_ruta'] ?? 4800.0,
              'punto_medio': rutaData['punto_medio'] ?? tarifas['punto_medio'] ?? 90,
            };
            _cargarDatosLocales(checkpoints, config: configCompleto);
          },
          onError: (error) {
            // Fallback: usar valores por defecto
            _fareCalculator = FareCalculator.defaults();
            _nodeTracker = LocalNodeTracker();
            _nodeTracker!.startTracking();
          },
        );
      }
    } catch (e) {
      // Fallback: usar valores por defecto
      _fareCalculator = FareCalculator.defaults();
      _nodeTracker = LocalNodeTracker();
      _nodeTracker!.startTracking();
    }
  }

  /// Cargar datos locales (desde caché o descarga)
  void _cargarDatosLocales(List<Checkpoint> checkpoints, {Map<String, dynamic>? config}) {
    if (config != null) {
      _fareCalculator = FareCalculator.fromBackend(config);
    } else {
      _fareCalculator = FareCalculator.defaults();
    }

    _nodeTracker = LocalNodeTracker();
    _nodeTracker!.init(checkpoints);
    _nodeTracker!.startTracking();

    _tripManager = LocalTripManager(
      tracker: _nodeTracker!,
      fareCalculator: _fareCalculator!,
      busId: _busId,
      rutaId: _rutaId,
      direccion: _direccion,
    );
  }

  /// Descargar lista de usuarios baneados
  Future<void> _descargarBaneados() async {
    try {
      final baneados = await ChoferService.descargarUsuariosBaneados();
      if (mounted) {
        setState(() => _usuariosBaneados = baneados);
      }
    } catch (_) {}
  }

  /// Verificar actualizaciones de la ruta en background
  Future<void> _verificarActualizaciones() async {
    try {
      final versionServidor = await ChoferService.verificarVersionRuta(_rutaId);
      if (versionServidor == null) return;
      
      final rutaData = versionServidor['ruta'];
      if (rutaData == null) return;
      
      final necesitaActualizacion = await RutaCache.necesitaActualizacion(
        _rutaId,
        rutaData['version'] ?? 1,
      );
      
      if (necesitaActualizacion && mounted) {
        // Mostrar notificación discreta
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Actualización disponible para la ruta'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
            action: SnackBarAction(
              label: 'Actualizar',
              textColor: Colors.white,
              onPressed: () => _descargarDatosJornada(),
            ),
          ),
        );
      }
    } catch (e) {
      // Ignorar errores de verificación
    }
  }

  void _procesarNfcFromText(String text) {
    int? userId;

    if (text.startsWith('BipWay|')) {
      final parts = text.split('|');
      if (parts.length >= 2) userId = int.tryParse(parts[1]);
    }

    if (userId != null) {
      _procesarNfcAuto(userId);
    }
  }

  // Auto-detectar si es subida o bajada basándose en el viaje activo del pasajero
  // Modelo híbrido: local es la fuente de verdad, backend es best-effort
  Future<void> _procesarNfcAuto(int userId) async {
    // Detectar duplicado: mismo user_id en los últimos 10 segundos
    final ahora = DateTime.now();
    final ultimaVez = _ultimosEscaneosNfc[userId];
    if (ultimaVez != null && ahora.difference(ultimaVez).inSeconds < 10) {
      return; // Ignorar silenciosamente
    }
    _ultimosEscaneosNfc[userId] = ahora;

    // Detectar si llegamos a un terminal → auto-cerrar viajes activos
    final nodoActual = _nodeTracker?.checkpointActual;
    if (nodoActual != null && _tripManager != null && _tripManager!.esTerminal(nodoActual.id)) {
      final cerrados = _tripManager!.autoCerrarViajesTerminal(nodoActual.id);
      if (cerrados.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Terminal alcanzado: ${cerrados.length} viaje(s) cerrado(s)'),
            backgroundColor: Colors.purple,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }

    // Detección local: ¿tiene viaje activo?
    final tieneViajeLocal = _tripManager?.tieneViajeActivo(userId) ?? false;

    if (tieneViajeLocal) {
      // ── BAJADA ──
      final nodoCheckOut = nodoActual?.id ?? 1;

      // Anti-fraude local: validar dirección y progresión de nodos
      if (_tripManager != null) {
        final validacion = _tripManager!.validarBajada(userId, nodoCheckOut);
        if (!validacion.permitido) {
          if (mounted) {
            await FeedbackService.rechazo(texto: FeedbackService.vozRechazado);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('RECHAZADO: ${validacion.mensaje}'),
                backgroundColor: Colors.red,
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 4),
              ),
            );
          }
          return;
        }
      }

      // Obtener saldo actual del pasajero
      double saldoActual = 0;
      try {
        final deudaResponse = await ChoferService.verificarDeuda(userId);
        if (deudaResponse != null && deudaResponse['exito'] == true) {
          saldoActual = (deudaResponse['saldo_actual'] ?? 0).toDouble();
        }
      } catch (_) {
        // Sin conexión — asumir saldo 0 para cálculo local
      }

      // Registrar bajada con saldo para calcular deuda
      final trip = _tripManager?.registrarBajada(userId, saldoActual: saldoActual);
      if (trip != null) {
        if (mounted) {
          await FeedbackService.exito(texto: FeedbackService.vozBajada);
          final mensajeDeuda = trip.deudaPendiente != null
              ? ' — Deuda: \$${trip.deudaPendiente}'
              : '';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'BAJADA: ID $userId — Tarifa \$${trip.tarifa?.toStringAsFixed(0)} — Cobro extra \$${(trip.cobroExtra ?? 0).toStringAsFixed(0)} (${trip.nodosRecorridos} nodos)$mensajeDeuda',
              ),
              backgroundColor: trip.deudaPendiente != null ? Colors.red : Colors.orange,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 3),
            ),
          );
        }
        _refreshStats();

        // Best-effort: sincronizar al backend si hay red
        try {
          await ChoferService.registrarBajada(
            userIdPasajero: userId,
            latitud: nodoActual?.latitud ?? -36.6067,
            longitud: nodoActual?.longitud ?? -72.1034,
            busId: _busId,
            direccion: _direccion,
            nodo: nodoActual?.orden,
            montoCobradoSubida: trip.tarifaCobradaSubida.toDouble(),
          );
        } catch (_) {
          // Sin red — el viaje ya quedó registrado localmente
        }
      }
    } else {
      // ── SUBIDA ──

      // Verificar baneo local (offline-first: la lista se descarga al iniciar jornada)
      if (_usuariosBaneados.contains(userId)) {
        if (mounted) {
          await FeedbackService.rechazo(texto: FeedbackService.vozRechazado);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('RECHAZADO: Usuario suspendido por deudas. Debe regularizar su cuenta.'),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 5),
            ),
          );
        }
        return;
      }

      // Verificar deuda pendiente (best-effort, solo si hay red)
      try {
        final deudaResponse = await ChoferService.verificarDeuda(userId);
        if (deudaResponse != null && deudaResponse['exito'] == true) {
          final tieneDeuda = deudaResponse['tiene_deuda'] == true;
          if (tieneDeuda && mounted) {
            final montoDeuda = ((deudaResponse['monto_deuda'] ?? 0) as num).toStringAsFixed(0);
            await FeedbackService.rechazo(texto: FeedbackService.vozRechazado);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('RECHAZADO: Debes \$$montoDeuda. Paga en efectivo para regularizar.'),
                backgroundColor: Colors.red,
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 5),
              ),
            );
            return; // No permitir subida con deuda
          }
        }
      } catch (_) {
        // Sin conexión — permitir subida, la deuda se registra al sync
      }

      // Registrar subida local
      final tripSubida = _tripManager?.registrarSubida(userId);

      if (mounted) {
        await FeedbackService.exito(texto: FeedbackService.vozSubida);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'SUBIDA: ID $userId — Cobro inicial \$${(tripSubida?.tarifaCobradaSubida ?? 800).toStringAsFixed(0)} — Nodo ${nodoActual?.orden ?? "?"}',
            ),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
      _refreshStats();

      // Best-effort: sincronizar al backend si hay red
      try {
        await ChoferService.registrarSubida(
          userIdPasajero: userId,
          busId: _busId,
          rutaId: _rutaId,
          direccion: _direccion,
          latitud: nodoActual?.latitud ?? -36.6067,
          longitud: nodoActual?.longitud ?? -72.1034,
        );
      } catch (_) {
        // Sin red — el viaje ya quedó registrado localmente
      }
    }
  }

  Future<void> _simularCobro() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.science, size: 48, color: Colors.purple),
        title: const Text('Simulación de cobro'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Se creará un viaje simulado para el pasajero de prueba.'),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  _resumenRow('Pasajero', '11.111.111-1'),
                  _resumenRow('Bus', '#$_busId'),
                  _resumenRow('Ruta', '#$_rutaId'),
                  _resumenRow('Dirección', _direccion),
                  _resumenRow('Subida', 'Nodo 1 (Terminal Chillán)'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'El pasajero podrá pagar desde su app tocando "Pagar simulación" (nodo 90).',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.purple),
            child: const Text('Crear simulación'),
          ),
        ],
      ),
    );

    if (confirmar != true) return;

    final result = await ChoferService.simularSubida(
      busId: _busId,
      rutaId: _rutaId,
      direccion: _direccion,
    );

    if (!mounted) return;

    if (result['exito'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Viaje simulado creado (ID: ${result['viaje_id']})'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['mensaje'] ?? 'Error en simulación'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _iniciarJornada() async {
    int? busSeleccionado;
    int? rutaSeleccionada;
    String direccionSeleccionada = 'IDA';
    List<Map<String, dynamic>> buses = [];
    List<Map<String, dynamic>> rutas = [];

    // Cargar buses y rutas en paralelo
    try {
      final results = await Future.wait([
        ChoferService.listarBuses(),
        ChoferService.listarRutas(),
      ]);
      buses = results[0];
      rutas = results[1];
    } catch (e) {
      buses = [];
      rutas = [];
    }

    if (!mounted) return;

    // Loop Paso1 → Paso2 → (si "Volver") Paso1... con datos precargados
    while (true) {
      // Paso 1: Seleccionar bus, ruta y direccion
      final seleccion = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.play_arrow, color: Colors.green),
                SizedBox(width: 8),
                Text('Iniciar Jornada'),
              ],
            ),
            content: SizedBox(
              width: 400,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Seleccionar Bus (Patente)
                    DropdownButtonFormField<int>(
                      value: busSeleccionado,
                      decoration: const InputDecoration(
                        labelText: 'Bus (Patente)',
                        prefixIcon: Icon(Icons.directions_bus),
                      ),
                      items: buses.map((bus) {
                        final enJornada = bus['en_jornada'] == 1;
                        final patente = bus['patente'] ?? '';
                        return DropdownMenuItem<int>(
                          value: enJornada ? null : bus['id'],
                          enabled: !enJornada,
                          child: Text(
                            enJornada
                                ? '#${bus['id']} - $patente (En uso)'
                                : '#${bus['id']} - $patente',
                            style: TextStyle(
                              color: enJornada ? Colors.grey : null,
                            ),
                          ),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setDialogState(() => busSeleccionado = value);
                      },
                    ),
                    const SizedBox(height: 16),

                    // 2. Seleccionar Ruta
                    DropdownButtonFormField<int>(
                      value: rutaSeleccionada,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Ruta',
                        prefixIcon: Icon(Icons.route),
                      ),
                      items: rutas.map((ruta) {
                        return DropdownMenuItem<int>(
                          value: ruta['id'],
                          child: SizedBox(
                            width: 250,
                            child: Text(
                              "${ruta['nombre'] ?? 'Ruta ${ruta['id']}'} (${ruta['origen'] ?? ''} → ${ruta['destino'] ?? ''})",
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setDialogState(() => rutaSeleccionada = value);
                      },
                    ),
                    const SizedBox(height: 24),

                    // 3. Seleccionar Direccion
                    const Text('Dirección inicial:', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setDialogState(() => direccionSeleccionada = 'IDA'),
                            child: Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: direccionSeleccionada == 'IDA'
                                    ? Colors.green.shade100
                                    : Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                children: [
                                  Icon(Icons.arrow_forward, size: 40,
                                    color: direccionSeleccionada == 'IDA' ? Colors.green : Colors.grey),
                                  const SizedBox(height: 8),
                                  Text('IDA', style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: direccionSeleccionada == 'IDA' ? Colors.green.shade700 : Colors.grey,
                                  )),
                                  const Text('Chillán -> Yungay', style: TextStyle(fontSize: 12, color: Colors.grey)),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setDialogState(() => direccionSeleccionada = 'VUELTA'),
                            child: Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: direccionSeleccionada == 'VUELTA'
                                    ? Colors.orange.shade100
                                    : Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                children: [
                                  Icon(Icons.arrow_back, size: 40,
                                    color: direccionSeleccionada == 'VUELTA' ? Colors.orange : Colors.grey),
                                  const SizedBox(height: 8),
                                  Text('VUELTA', style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: direccionSeleccionada == 'VUELTA' ? Colors.orange.shade700 : Colors.grey,
                                  )),
                                  const Text('Yungay -> Chillán', style: TextStyle(fontSize: 12, color: Colors.grey)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: (busSeleccionado == null || rutaSeleccionada == null)
                    ? null
                    : () => Navigator.pop(context, {
                        'bus_id': busSeleccionado,
                        'ruta_id': rutaSeleccionada,
                        'direccion': direccionSeleccionada,
                      }),
                child: const Text('Siguiente'),
              ),
            ],
          ),
        ),
      );

      // Cancelar / tap fuera en Paso 1 = abandonar el flujo
      if (seleccion == null) return;

      busSeleccionado = seleccion['bus_id'];
      rutaSeleccionada = seleccion['ruta_id'];
      direccionSeleccionada = seleccion['direccion'] ?? 'IDA';

      final int busId = seleccion['bus_id'] ?? 0;
      final int rutaId = seleccion['ruta_id'] ?? 0;
      final String direccion = seleccion['direccion'] ?? 'IDA';

      if (busId == 0 || rutaId == 0) return;

      // Buscar nombres para el resumen
      final busInfo = buses.firstWhere((b) => b['id'] == busId, orElse: () => {});
      final rutaInfo = rutas.firstWhere((r) => r['id'] == rutaId, orElse: () => {});
      final busPatente = busInfo['patente'] ?? 'Bus #$busId';
      final rutaNombre = rutaInfo['nombre'] ?? 'Ruta #$rutaId';
      final rutaOrigen = rutaInfo['origen'] ?? '';
      final rutaDestino = rutaInfo['destino'] ?? '';

      // Paso 2: Confirmacion
      if (!mounted) return;
      final confirmar = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.check_circle_outline, size: 48, color: Colors.blue),
          title: const Text('Confirmar Jornada'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Verifica los datos antes de iniciar:'),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    _resumenRow('Bus', '#$busId - $busPatente'),
                    const Divider(),
                    _resumenRow('Ruta', rutaNombre),
                    _resumenRow('Trayecto', '$rutaOrigen → $rutaDestino'),
                    const Divider(),
                    _resumenRow('Dirección', direccion),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Iniciar Jornada'),
            ),
          ],
        ),
      );

      // true = iniciar; false (Volver) o null (tap outside / system back)
      // → vuelve al Paso 1 con los datos ya seleccionados
      if (confirmar == true) {
        // Paso 3: Iniciar jornada en el backend
        setState(() => _isLoading = true);
        final iniciarResult = await ChoferService.iniciarJornada(
          busId.toString(),
          rutaId: rutaId,
          direccion: direccion,
        );

        if (!mounted) return;

        if (iniciarResult['exito'] == true) {
          setState(() {
            _jornadaActiva = true;
            _busId = busId;
            _rutaId = rutaId;
            _direccion = direccion;
          });
          _iniciarQrTimer();
          // NFC oculto temporalmente — reactivar cuando se implemente bien
          // _iniciarNfcLectura();
          _descargarDatosJornada();
          _descargarBaneados();
          _iniciarPresenciaTimer();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Jornada iniciada - $rutaNombre - $direccion'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );
          setState(() => _isLoading = false);
          return;
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(iniciarResult['mensaje'] ?? 'Error al iniciar jornada'),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
            ),
          );
          setState(() => _isLoading = false);
          // Error al iniciar → volver al Paso 1 para corregir si hace falta
          continue;
        }
      }
      // confirmar == false o null → loop al Paso 1 precargado
    }
  }

  Future<void> _cerrarJornada() async {
    setState(() => _isLoading = true);
    _pasoNodoTimer?.cancel();
    _detenerPresenciaTimer();
    // NFC oculto temporalmente — reactivar cuando se implemente bien
    // NfcReaderService.stopSession();

    final result = await ChoferService.cerrarJornada();

    if (!mounted) return;

    if (result['exito'] == true) {
      setState(() {
        _jornadaActiva = false;
        _recaudacion = 0;
        _viajesTotales = 0;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Jornada cerrada - Recaudación: \$${(result['recaudacion_total'] ?? 0).toStringAsFixed(0)}'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['mensaje'] ?? 'Error al cerrar'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    setState(() => _isLoading = false);
  }

  Widget _resumenRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey)),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.bold),
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (!_jornadaActiva) {
      return _buildSinJornada();
    }

    return _buildConJornada();
  }

  Widget _buildSinJornada() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('BipWay Validador'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person),
            onPressed: () => _abrirPerfil(),
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.directions_bus_filled, size: 120, color: Colors.grey[300]),
              const SizedBox(height: 24),
              const Text(
                'Sin Jornada Activa',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text(
                'Inicia tu jornada para comenzar a operar',
                style: TextStyle(fontSize: 16, color: Colors.grey[500]),
              ),
              const SizedBox(height: 40),
              SizedBox(
                width: 300,
                height: 60,
                child: FilledButton.icon(
                  onPressed: _iniciarJornada,
                  icon: const Icon(Icons.play_arrow, size: 28),
                  label: const Text('Iniciar Jornada', style: TextStyle(fontSize: 18)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConJornada() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('BipWay Validador'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person),
            onPressed: () => _abrirPerfil(),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isTablet = constraints.maxWidth > 600;

          if (isTablet) {
            // Tablet: layout horizontal (Row)
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          _buildDireccionPanel(),
                          const SizedBox(height: 16),
                          _buildReaderButtons(),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    flex: 2,
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          _buildStatusCard(),
                          const SizedBox(height: 16),
                          _buildStatsRow(),
                          const SizedBox(height: 16),
                          _buildActionButtons(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          // Teléfono: layout vertical (Column con scroll)
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildDireccionPanel(),
                const SizedBox(height: 12),
                _buildReaderButtons(),
                const SizedBox(height: 12),
                _buildStatusCard(),
                const SizedBox(height: 12),
                _buildStatsRow(),
                const SizedBox(height: 12),
                _buildActionButtons(),
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildReaderButtons() {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Registrar pasajero',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'El pasajero genera el QR desde su app. Tú lo lees aquí.',
              style: TextStyle(fontSize: 13, color: Colors.grey[600]),
            ),
            const SizedBox(height: 16),
            // Botón QR
            SizedBox(
              height: 56,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => QrReaderScreen(
                        busId: _busId,
                        rutaId: _rutaId,
                        direccion: _direccion,
                        nodoActual: _nodeTracker?.checkpointActual?.orden,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.qr_code_scanner, size: 28),
                label: const Text('Leer QR del Pasajero', style: TextStyle(fontSize: 16)),
              ),
            ),
            // NFC oculto temporalmente — reactivar cuando se implemente bien
            // const SizedBox(height: 12),
            // // Botón NFC
            // SizedBox(
            //   height: 56,
            //   child: OutlinedButton.icon(
            //     onPressed: () {
            //       Navigator.push(
            //         context,
            //         MaterialPageRoute(
            //           builder: (_) => NfcReaderScreen(
            //             busId: _busId,
            //             rutaId: _rutaId,
            //             direccion: _direccion,
            //           ),
            //         ),
            //       );
            //     },
            //     icon: const Icon(Icons.nfc, size: 28),
            //     label: const Text('Leer NFC del Pasajero', style: TextStyle(fontSize: 16)),
            //     style: OutlinedButton.styleFrom(
            //       foregroundColor: Colors.blue,
            //       side: const BorderSide(color: Colors.blue, width: 2),
            //     ),
            //   ),
            // ),
            // NFC oculto temporalmente — reactivar cuando se implemente bien
            // const SizedBox(height: 8),
            // // Botón diagnóstico ACR1552U (temporal — para debugging NFC USB)
            // SizedBox(
            //   height: 44,
            //   child: OutlinedButton.icon(
            //     onPressed: _isDiagnosticRunning ? null : _diagnosticarAcr1552u,
            //     icon: _isDiagnosticRunning
            //         ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            //         : const Icon(Icons.bug_report, size: 20),
            //     label: Text(
            //       _isDiagnosticRunning ? 'Diagnosticando...' : 'Diagnosticar ACR1552U',
            //       style: const TextStyle(fontSize: 14),
            //     ),
            //     style: OutlinedButton.styleFrom(
            //       foregroundColor: Colors.orange,
            //       side: const BorderSide(color: Colors.orange),
            //     ),
            //   ),
            // ),
          ],
        ),
      ),
    );
  }

  Widget _buildDireccionPanel() {
    final esIda = _direccion == 'IDA';
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            colors: esIda
                ? [Colors.green.shade700, Colors.green.shade400]
                : [Colors.orange.shade700, Colors.orange.shade400],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              esIda ? Icons.arrow_forward : Icons.arrow_back,
              size: 40,
              color: Colors.white,
            ),
            const SizedBox(width: 16),
            Column(
              children: [
                Text(
                  _direccion,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  esIda ? 'Chillán -> Yungay' : 'Yungay -> Chillán',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.green,
                  ),
                ),
                const SizedBox(width: 8),
                const Text('Jornada Activa', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            const Divider(height: 24),
            _statusRow('Bus', '#$_busId'),
            _statusRow('Pasajeros', '$_pasajerosABordo a bordo'),
            _statusRow('Ruta', '$_rutaId'),
            _statusRow('Dirección', _direccion),
            if (_syncPendientes > 0) ...[
              const Divider(height: 16),
              Row(
                children: [
                  const Icon(Icons.cloud_upload, size: 16, color: Colors.orange),
                  const SizedBox(width: 8),
                  Text(
                    '$_syncPendientes eventos pendientes de sync',
                    style: const TextStyle(color: Colors.orange, fontSize: 12),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: Colors.grey[600])),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildStatsRow() {
    return Row(
      children: [
        Expanded(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Icon(Icons.attach_money, size: 36, color: Colors.green),
                  const SizedBox(height: 8),
                  const Text('Recaudación', style: TextStyle(color: Colors.grey, fontSize: 12)),
                  Text(
                    '\$${_recaudacion.toStringAsFixed(0)}',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Icon(Icons.directions_bus, size: 36, color: Colors.blue),
                  const SizedBox(height: 8),
                  const Text('Viajes', style: TextStyle(color: Colors.grey, fontSize: 12)),
                  Text(
                    '$_viajesTotales',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButtons() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () async {
              final nuevaDireccion = _direccion == 'IDA' ? 'VUELTA' : 'IDA';
              final confirmar = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  icon: const Icon(Icons.swap_horiz, size: 48, color: Colors.orange),
                  title: const Text('Cambiar Dirección'),
                  content: Text('¿Seguro de que desea cambiar a $nuevaDireccion?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Cambiar'),
                    ),
                  ],
                ),
              );

              if (confirmar == true) {
                setState(() {
                  _direccion = nuevaDireccion;
                });
                _registrarPasoNodoPeriodico();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Dirección cambiada a $nuevaDireccion'),
                    backgroundColor: Colors.blue,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            icon: const Icon(Icons.swap_horiz),
            label: const Text('Cambiar Dirección'),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _simularCobro,
            icon: const Icon(Icons.science),
            label: const Text('Simulación de cobro'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.purple,
              side: const BorderSide(color: Colors.purple),
            ),
          ),
        ),
      ],
    );
  }

  void _abrirPerfil() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PerfilChoferScreen(
          recaudacion: _recaudacion,
          viajesTotales: _viajesTotales,
          syncPendientes: _syncPendientes,
          jornadaActiva: _jornadaActiva,
          onCerrarJornada: _jornadaActiva ? () async { await _cerrarJornada(); } : null,
        ),
      ),
    );
  }
}

// =====================================================================
//  PANEL DE DIAGNÓSTICO NFC — Testing robusto ACR1552U
// =====================================================================

class _DiagnosticPanel extends StatefulWidget {
  final Map<String, dynamic> diagnostics;
  const _DiagnosticPanel({required this.diagnostics});

  @override
  State<_DiagnosticPanel> createState() => _DiagnosticPanelState();
}

class _DiagnosticPanelState extends State<_DiagnosticPanel> {
  bool _isReadTestRunning = false;
  bool _isApduTestRunning = false;
  bool _isMonitorRunning = false;
  Map<String, dynamic>? _readTestResults;
  Map<String, dynamic>? _apduTestResults;
  final List<String> _monitorEvents = [];
  StreamSubscription<String>? _monitorSubscription;

  @override
  void dispose() {
    _monitorSubscription?.cancel();
    NfcHceReaderService.stopCardMonitor();
    super.dispose();
  }

  Future<void> _runReadTest() async {
    setState(() {
      _isReadTestRunning = true;
      _readTestResults = null;
    });
    try {
      final result = await NfcHceReaderService.runReadTest(attempts: 10);
      if (mounted) setState(() => _readTestResults = result['results']);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isReadTestRunning = false);
    }
  }

  Future<void> _runApduTest() async {
    setState(() {
      _isApduTestRunning = true;
      _apduTestResults = null;
    });
    try {
      final result = await NfcHceReaderService.testApduSequences();
      if (mounted) setState(() => _apduTestResults = result['results']);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isApduTestRunning = false);
    }
  }

  Future<void> _toggleMonitor() async {
    if (_isMonitorRunning) {
      await NfcHceReaderService.stopCardMonitor();
      _monitorSubscription?.cancel();
      setState(() {
        _isMonitorRunning = false;
        _monitorEvents.clear();
      });
    } else {
      setState(() {
        _isMonitorRunning = true;
        _monitorEvents.clear();
      });
      _monitorSubscription = NfcHceReaderService.onCardEvent.listen((event) {
        if (mounted) {
          setState(() => _monitorEvents.insert(0, event));
        }
      });
      await NfcHceReaderService.startCardMonitor();
    }
  }

  Future<void> _showFullLog() async {
    final log = await NfcHceReaderService.getDiagnosticLog();
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log Completo'),
        content: SizedBox(
          width: double.maxFinite,
          height: 400,
          child: SingleChildScrollView(
            child: SelectableText(
              log.isEmpty ? 'No hay entradas en el log' : log,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await NfcHceReaderService.clearDiagnosticLog();
              if (mounted) Navigator.pop(context);
            },
            child: const Text('Limpiar Log'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.diagnostics;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 700),
        child: DefaultTabController(
          length: 3,
          child: Column(
            children: [
              // Header
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.nfc, size: 32, color: Colors.blue),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Diagnóstico ACR1552U', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          Text(d['firmware']?.toString() ?? '', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              // Tabs
              TabBar(
                tabs: [
                  const Tab(text: 'Estado', icon: Icon(Icons.info_outline, size: 20)),
                  const Tab(text: 'Tests', icon: Icon(Icons.science, size: 20)),
                  const Tab(text: 'Monitor', icon: Icon(Icons.monitor_heart, size: 20)),
                ],
              ),
              // Tab content
              Expanded(
                child: TabBarView(
                  children: [
                    // TAB 1: Estado
                    _buildStatusTab(d),
                    // TAB 2: Tests
                    _buildTestsTab(),
                    // TAB 3: Monitor
                    _buildMonitorTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusTab(Map<String, dynamic> d) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _diagRow('PICC Type', d['picc_type']?.toString() ?? '?'),
        _diagRow('PICC Status', d['picc_status']?.toString() ?? '?'),
        const Divider(),
        _diagRow('Polling Techs', d['polling_techs']?.toString() ?? '?'),
        _diagRow('Polling Option', d['polling_option']?.toString() ?? '?'),
        _diagRow('RF Power', d['rf_power']?.toString() ?? '?'),
        const Divider(),
        _diagRow('PCD/PICC', d['pcd_picc_status']?.toString() ?? '?'),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _showFullLog,
          icon: const Icon(Icons.article, size: 18),
          label: const Text('Ver Log Completo'),
        ),
      ],
    );
  }

  Widget _buildTestsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Test 1: Múltiples lecturas
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Test de Lectura Múltiple', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('Intenta leer 10 veces y reporta tasa de éxito', style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isReadTestRunning ? null : _runReadTest,
                    icon: _isReadTestRunning
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.play_arrow),
                    label: Text(_isReadTestRunning ? 'Ejecutando...' : 'Ejecutar Test (10 intentos)'),
                  ),
                ),
                if (_readTestResults != null) ...[
                  const SizedBox(height: 8),
                  _diagRow('Tasa de éxito', _readTestResults!['success_rate']?.toString() ?? '?'),
                  _diagRow('Éxitos/Fallos', '${_readTestResults!['successes']}/${_readTestResults!['failures']}'),
                  _diagRow('Tiempo promedio', _readTestResults!['avg_time_ms']?.toString() ?? '?'),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Test 2: Secuencias APDU
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Test de Secuencias APDU', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('Prueba qué combinaciones de comandos funcionan', style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isApduTestRunning ? null : _runApduTest,
                    icon: _isApduTestRunning
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.play_arrow),
                    label: Text(_isApduTestRunning ? 'Ejecutando...' : 'Ejecutar Test APDU'),
                  ),
                ),
                if (_apduTestResults != null) ...[
                  const SizedBox(height: 8),
                  _diagRow('SELECT AID', _apduTestResults!['select_aid']?.toString() ?? '?'),
                  _diagRow('READ BINARY', _apduTestResults!['read_binary']?.toString() ?? '?'),
                  _diagRow('GET DATA', _apduTestResults!['get_data']?.toString() ?? '?'),
                  _diagRow('GET DATA directo', _apduTestResults!['getdata_direct']?.toString() ?? '?'),
                  _diagRow('Intermitencia', _apduTestResults!['intermitence_test']?.toString() ?? '?'),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMonitorTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _toggleMonitor,
                  icon: Icon(_isMonitorRunning ? Icons.stop : Icons.play_arrow),
                  label: Text(_isMonitorRunning ? 'Detener Monitor' : 'Iniciar Monitor'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _isMonitorRunning ? Colors.red : Colors.green,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'Acerca/retira el teléfono del lector para ver eventos en tiempo real',
            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _monitorEvents.isEmpty
              ? Center(
                  child: Text(
                    _isMonitorRunning ? 'Esperando eventos...' : 'Presiona "Iniciar Monitor" para comenzar',
                    style: TextStyle(color: Colors.grey[500]),
                  ),
                )
              : ListView.builder(
                  itemCount: _monitorEvents.length,
                  itemBuilder: (context, index) {
                    final event = _monitorEvents[index];
                    final isDetected = event.contains('DETECTED') || event.contains('PRESENT');
                    final isRemoved = event.contains('REMOVED') || event.contains('ABSENT');
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        isDetected ? Icons.nfc : (isRemoved ? Icons.remove_circle_outline : Icons.info_outline),
                        color: isDetected ? Colors.green : (isRemoved ? Colors.orange : Colors.grey),
                        size: 20,
                      ),
                      title: Text(event, style: const TextStyle(fontSize: 13, fontFamily: 'monospace')),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _diagRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
