import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:geolocator/geolocator.dart';
import '../services/auth_service.dart';
import '../services/chofer_service.dart';
import '../services/paso_nodo_service.dart';
import '../services/nfc_reader_service.dart';
import '../services/nfc_hce_reader_service.dart';
import 'login_screen.dart';
import 'perfil_chofer_screen.dart';
import 'qr_reader_screen.dart';
import 'nfc_reader_screen.dart';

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
  String _qrData = '';
  int _segundosRestantes = 30;
  int _syncPendientes = 0;
  bool _nfcEmisionActiva = false;
  bool _nfcTestEmision = false;
  Timer? _qrTimer;
  Timer? _refreshTimer;
  Timer? _countdownTimer;
  Timer? _actividadTimer;
  String _ultimaActividad = '';
  final Map<String, DateTime> _ultimosEscaneosNfc = {};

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
    _qrTimer?.cancel();
    _refreshTimer?.cancel();
    _countdownTimer?.cancel();
    _actividadTimer?.cancel();
    super.dispose();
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
        _iniciarNfcLectura();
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
    _generarQr();
    _segundosRestantes = 25;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _segundosRestantes--;
        if (_segundosRestantes <= 0) {
          _generarQr();
          _segundosRestantes = 25;
        }
      });
    });

    // Polling de actividad cada 4 segundos
    _actividadTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_jornadaActiva) _verificarActividad();
    });
  }

  void _generarQr() {
    if (!_jornadaActiva) return;
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final dirChar = _direccion == 'IDA' ? 'I' : 'V';
    final qr = 'B$_busId|$_rutaId|$dirChar|T$timestamp';
    setState(() => _qrData = qr);

    // Registrar paso-nodo para todos los viajes activos del bus
    PasoNodoService.registrarPasoNodoBus(busId: _busId);
  }

  Future<void> _verificarActividad() async {
    try {
      final response = await ChoferService.verificarActividad(
        busId: _busId,
        desde: _ultimaActividad,
      );

      if (response['exito'] == true && response['actividad'] == true) {
        _generarQr();
        setState(() {
          _segundosRestantes = 25;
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

  void _procesarNfcFromText(String text) {
    String? rutPasajero;

    if (text.startsWith('BipWay|')) {
      final parts = text.split('|');
      if (parts.length >= 2) rutPasajero = parts[1];
    }

    if (rutPasajero != null) {
      _procesarNfcAuto(rutPasajero);
    }
  }

  // Auto-detectar si es subida o bajada basándose en el viaje activo del pasajero
  Future<void> _procesarNfcAuto(String rutPasajero) async {
    // Detectar duplicado: mismo RUT en los últimos 10 segundos
    final ahora = DateTime.now();
    final ultimaVez = _ultimosEscaneosNfc[rutPasajero];
    if (ultimaVez != null && ahora.difference(ultimaVez).inSeconds < 10) {
      return; // Ignorar silenciosamente
    }
    _ultimosEscaneosNfc[rutPasajero] = ahora;
    // Obtener GPS del validador
    Position? posicion;
    try {
      posicion = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 10),
      );
    } catch (e) {}

    final latitud = posicion?.latitude ?? -36.6067;
    final longitud = posicion?.longitude ?? -72.1034;

    // Verificar si el pasajero tiene un viaje activo
    // Si no tiene → es subida. Si tiene → es bajada.
    final viajeActivo = await ChoferService.verificarViajeActivo(rutPasajero: rutPasajero);

    if (viajeActivo) {
      // BAJADA: el pasajero tiene un viaje activo
      final resultado = await ChoferService.registrarBajada(
        rutPasajero: rutPasajero,
        latitud: latitud,
        longitud: longitud,
      );

      if (mounted && resultado['exito'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('BAJADA: $rutPasajero — Tarifa: \$${resultado['tarifa']}'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
        _refreshStats();
      }
    } else {
      // SUBIDA: el pasajero no tiene viaje activo
      final resultado = await ChoferService.registrarSubida(
        rutPasajero: rutPasajero,
        busId: _busId,
        rutaId: _rutaId,
        direccion: _direccion,
        latitud: latitud,
        longitud: longitud,
      );

      if (mounted && resultado['exito'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('SUBIDA: $rutPasajero — Tramo ${resultado['tramo_subida']}'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
        _refreshStats();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${rutPasajero}: ${resultado['mensaje'] ?? 'Error'}'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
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
              'El pasajero podrá pagar desde su app tocando "Pagar simulación" (nodo 400).',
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
                      return DropdownMenuItem<int>(
                        value: bus['id'],
                        child: Text('#${bus['id']} - ${bus['patente'] ?? ''}'),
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
                    decoration: const InputDecoration(
                      labelText: 'Ruta',
                      prefixIcon: Icon(Icons.route),
                    ),
                    items: rutas.map((ruta) {
                      return DropdownMenuItem<int>(
                        value: ruta['id'],
                        child: Text("${ruta['nombre'] ?? 'Ruta ${ruta['id']}'} (${ruta['origen'] ?? ''} → ${ruta['destino'] ?? ''})"),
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
                                const Text('Chillan -> Yungay', style: TextStyle(fontSize: 12, color: Colors.grey)),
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
                                const Text('Yungay -> Chillan', style: TextStyle(fontSize: 12, color: Colors.grey)),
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

    if (seleccion == null) return;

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
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Iniciar Jornada'),
          ),
        ],
      ),
    );

    if (confirmar != true) return;

    // Paso 3: Iniciar jornada en el backend
    setState(() => _isLoading = true);
    final iniciarResult = await ChoferService.iniciarJornada(busId.toString(), rutaId: rutaId);

    if (!mounted) return;

    if (iniciarResult['exito'] == true) {
      setState(() {
        _jornadaActiva = true;
        _busId = busId;
        _rutaId = rutaId;
        _direccion = direccion;
      });
      _iniciarQrTimer();
      _iniciarNfcLectura();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Jornada iniciada - $rutaNombre - $direccion'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(iniciarResult['mensaje'] ?? 'Error al iniciar jornada'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    setState(() => _isLoading = false);
  }

  Future<void> _cerrarJornada() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cerrar Jornada'),
        content: const Text('¿Estas seguro de cerrar la jornada?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );

    if (confirmar != true) return;

    setState(() => _isLoading = true);
    _qrTimer?.cancel();
    _countdownTimer?.cancel();
    NfcReaderService.stopSession();

    final result = await ChoferService.cerrarJornada();

    if (!mounted) return;

    if (result['exito'] == true) {
      setState(() {
        _jornadaActiva = false;
        _recaudacion = 0;
        _viajesTotales = 0;
        _qrData = '';
      });

      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.check_circle, size: 48, color: Colors.green),
          title: const Text('Jornada Cerrada'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _resumenRow('Bus', '#$_busId'),
              _resumenRow('Direccion', _direccion),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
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
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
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
              'El pasajero genera el QR o NFC desde su app. Tú lo lees aquí.',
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
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.qr_code_scanner, size: 28),
                label: const Text('Leer QR del Pasajero', style: TextStyle(fontSize: 16)),
              ),
            ),
            const SizedBox(height: 12),
            // Botón NFC
            SizedBox(
              height: 56,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => NfcReaderScreen(
                        busId: _busId,
                        rutaId: _rutaId,
                        direccion: _direccion,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.nfc, size: 28),
                label: const Text('Leer NFC del Pasajero', style: TextStyle(fontSize: 16)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.blue,
                  side: const BorderSide(color: Colors.blue, width: 2),
                ),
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
                  esIda ? 'Chillan -> Yungay' : 'Yungay -> Chillan',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQrCard() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Text(
              'QR para Pasajeros',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.timer, size: 16, color: Colors.grey[500]),
                const SizedBox(width: 4),
                Text(
                  'Se actualiza en $_segundosRestantes segundos',
                  style: TextStyle(
                    fontSize: 14,
                    color: _segundosRestantes <= 3 ? Colors.red : Colors.grey[500],
                    fontWeight: _segundosRestantes <= 3 ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Barra de progreso
            LinearProgressIndicator(
              value: _segundosRestantes / 10,
              backgroundColor: Colors.grey[200],
              valueColor: AlwaysStoppedAnimation<Color>(
                _segundosRestantes <= 3 ? Colors.red : Colors.blue,
              ),
            ),
            const SizedBox(height: 16),
            if (_qrData.isNotEmpty)
              QrImageView(
                data: _qrData,
                version: QrVersions.auto,
                size: 250,
              ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _qrData,
                style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
              ),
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
            _statusRow('Direccion', _direccion),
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
                  const Text('Recaudacion', style: TextStyle(color: Colors.grey, fontSize: 12)),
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

  Widget _buildNfcWarning() {
    return Card(
      color: _nfcEmisionActiva ? Colors.green[50] : Colors.orange[50],
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              _nfcEmisionActiva ? Icons.nfc : Icons.nfc_outlined,
              color: _nfcEmisionActiva ? Colors.green : Colors.orange,
              size: 32,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _nfcEmisionActiva ? 'NFC activo' : 'NFC pausado',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _nfcEmisionActiva ? Colors.green[800] : Colors.orange[800],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Los pasajeros pueden acercar su teléfono aquí para registrar su viaje (subida o bajada).',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_downward,
              color: _nfcEmisionActiva ? Colors.green : Colors.orange,
              size: 24,
            ),
          ],
        ),
      ),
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
                  title: const Text('Cambiar Direccion'),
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
                _generarQr();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Direccion cambiada a $nuevaDireccion'),
                    backgroundColor: Colors.blue,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            icon: const Icon(Icons.swap_horiz),
            label: const Text('Cambiar Direccion'),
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
