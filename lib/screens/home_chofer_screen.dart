import 'dart:async';
import 'package:flutter/material.dart';
import '../services/chofer_service.dart';
import '../services/paso_nodo_service.dart';
import '../services/local_node_tracker.dart';
import '../services/ruta_cache.dart';
import 'perfil_chofer_screen.dart';
import 'qr_reader_screen.dart';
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
  Timer? _pasoNodoTimer;
  Timer? _refreshTimer;
  Timer? _actividadTimer;
  Timer? _presenciaTimer;
  String _ultimaActividad = '';

  // Servicios locales (inicializados al iniciar jornada)
  LocalNodeTracker? _nodeTracker;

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

  /// Descargar tarifas y ruta del backend al inicio de jornada
  Future<void> _descargarDatosJornada() async {
    try {
      // Intentar cargar desde caché primero
      final checkpointsCache = await RutaCache.cargar(_rutaId);
      if (checkpointsCache != null && checkpointsCache.isNotEmpty) {
        // Usar caché local
        final configCache = await RutaCache.obtenerConfig(_rutaId);
        _cargarDatosLocales(checkpointsCache, config: configCache);
        
        _mostrarSnack('Ruta cargada desde caché: ${checkpointsCache.length} nodos',
            Colors.green, duracion: const Duration(seconds: 2));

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
        if (!mounted) return;

        await DescargaRutaOverlay.mostrar(
          context: context,
          rutaId: _rutaId,
          nombreRuta: rutaData['nombre'] ?? 'Ruta #$_rutaId',
          version: rutaData['version'] ?? 1,
          config: _configRuta(rutaData, tarifas),
          onDescarga: () async {
            if (datos == null) throw Exception('No se pudieron descargar los datos');
            return (datos['ruta']?['checkpoints'] as List?)
                    ?.map((c) => Checkpoint.fromJson(c))
                    .toList() ??
                [];
          },
          onDescargaCompleta: (checkpoints) {
            _cargarDatosLocales(checkpoints, config: _configRuta(rutaData, tarifas));
          },
          onError: (error) {
            _usarFallbackTarifa();
          },
        );
      }
    } catch (e) {
      // Fallback: usar valores por defecto
      _usarFallbackTarifa();
    }
  }

  /// Cargar datos locales (desde caché o descarga)
  void _cargarDatosLocales(List<Checkpoint> checkpoints, {Map<String, dynamic>? config}) {
    _nodeTracker = LocalNodeTracker();
    _nodeTracker!.init(checkpoints);
    _nodeTracker!.startTracking();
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
        _mostrarSnack('Actualización disponible para la ruta', Colors.orange,
            duracion: const Duration(seconds: 3),
            accion: SnackBarAction(
              label: 'Actualizar',
              textColor: Colors.white,
              onPressed: () => _descargarDatosJornada(),
            ));
      }
    } catch (e) {
      // Ignorar errores de verificación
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
      // Sin conexión: quedan las listas vacías
    }

    if (!mounted) return;

    // Loop Paso1 → Paso2 → (si "Volver") Paso1... con datos precargados
    while (true) {
      if (!mounted) return;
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
                      initialValue: busSeleccionado,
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
                      initialValue: rutaSeleccionada,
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
                        _opcionDireccion(
                          etiqueta: 'IDA',
                          ruta: 'Chillán -> Yungay',
                          icono: Icons.arrow_forward,
                          color: Colors.green,
                          seleccionada: direccionSeleccionada == 'IDA',
                          onTap: () => setDialogState(() => direccionSeleccionada = 'IDA'),
                        ),
                        const SizedBox(width: 12),
                        _opcionDireccion(
                          etiqueta: 'VUELTA',
                          ruta: 'Yungay -> Chillán',
                          icono: Icons.arrow_back,
                          color: Colors.orange,
                          seleccionada: direccionSeleccionada == 'VUELTA',
                          onTap: () => setDialogState(() => direccionSeleccionada = 'VUELTA'),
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
                    _filaResumen('Bus', '#$busId - $busPatente'),
                    const Divider(),
                    _filaResumen('Ruta', rutaNombre),
                    _filaResumen('Trayecto', '$rutaOrigen → $rutaDestino'),
                    const Divider(),
                    _filaResumen('Dirección', direccion),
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
          _descargarDatosJornada();
          _iniciarPresenciaTimer();
          _mostrarSnack('Jornada iniciada - $rutaNombre - $direccion', Colors.green);
          setState(() => _isLoading = false);
          return;
        } else {
          _mostrarSnack(iniciarResult['mensaje'] ?? 'Error al iniciar jornada', Colors.red);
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

    final result = await ChoferService.cerrarJornada();

    if (!mounted) return;

    if (result['exito'] == true) {
      setState(() {
        _jornadaActiva = false;
        _recaudacion = 0;
        _viajesTotales = 0;
      });

      _mostrarSnack('Jornada cerrada - Recaudación: \$${(result['recaudacion_total'] ?? 0).toStringAsFixed(0)}', Colors.green);
    } else {
      _mostrarSnack(result['mensaje'] ?? 'Error al cerrar', Colors.red);
    }
    setState(() => _isLoading = false);
  }

  // SnackBar centralizado (chequea mounted antes de usar context)
  void _mostrarSnack(String mensaje, Color color,
      {Duration duracion = const Duration(seconds: 4), SnackBarAction? accion}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(mensaje),
      backgroundColor: color,
      behavior: SnackBarBehavior.floating,
      duration: duracion,
      action: accion,
    ));
  }

  // Config de tarifas de una ruta (misma fórmula en descarga y completada)
  Map<String, dynamic> _configRuta(Map rutaData, Map<String, dynamic> tarifas) => {
        ...tarifas,
        'km_total': rutaData['km_total'] ?? tarifas['km_total'] ?? 82.5,
        'tarifa_total': rutaData['tarifa_total'] ?? tarifas['tarifa_total_ruta'] ?? 4800.0,
        'punto_medio': rutaData['punto_medio'] ?? tarifas['punto_medio'] ?? 90,
      };

  // Fallback si falla la descarga de la ruta: tarifas por defecto + tracker local
  void _usarFallbackTarifa() {
    _nodeTracker = LocalNodeTracker();
    _nodeTracker!.startTracking();
  }

  PreferredSizeWidget _appBarValidador() => AppBar(
        title: const Text('BipWay Validador'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person),
            onPressed: () => _abrirPerfil(),
          ),
        ],
      );

  // Tarjeta de selección de dirección (IDA/VUELTA) del diálogo de jornada
  Widget _opcionDireccion({
    required String etiqueta,
    required String ruta,
    required IconData icono,
    required MaterialColor color,
    required bool seleccionada,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: seleccionada ? color.shade100 : Colors.grey.shade100,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Icon(icono, size: 40, color: seleccionada ? color : Colors.grey),
              const SizedBox(height: 8),
              Text(etiqueta,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: seleccionada ? color.shade700 : Colors.grey)),
              Text(ruta, style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
        ),
      ),
    );
  }

  // Tarjeta de estadística (Recaudación / Viajes)
  Widget _statCard(IconData icono, Color color, String etiqueta, String valor) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(icono, size: 36, color: color),
              const SizedBox(height: 8),
              Text(etiqueta, style: const TextStyle(color: Colors.grey, fontSize: 12)),
              Text(valor, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }

  // Fila etiqueta→valor: estiloStatus = compacta (sin Expanded); si no, con ellipsis
  Widget _filaResumen(String label, String value, {bool estiloStatus = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: estiloStatus ? Colors.grey[600] : Colors.grey)),
          if (estiloStatus)
            Text(value, style: const TextStyle(fontWeight: FontWeight.w600))
          else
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
      appBar: _appBarValidador(),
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
      appBar: _appBarValidador(),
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
            _filaResumen('Bus', '#$_busId', estiloStatus: true),
            _filaResumen('Pasajeros', '$_pasajerosABordo a bordo', estiloStatus: true),
            _filaResumen('Ruta', '$_rutaId', estiloStatus: true),
            _filaResumen('Dirección', _direccion, estiloStatus: true),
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

  Widget _buildStatsRow() {
    return Row(
      children: [
        _statCard(Icons.attach_money, Colors.green, 'Recaudación',
            '\$${_recaudacion.toStringAsFixed(0)}'),
        const SizedBox(width: 12),
        _statCard(Icons.directions_bus, Colors.blue, 'Viajes', '$_viajesTotales'),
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

