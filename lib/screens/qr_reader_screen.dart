import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:geolocator/geolocator.dart';
import '../services/chofer_service.dart';
import '../services/auth_service.dart';
import '../services/feedback_service.dart';
import '../services/qr_security.dart';

/// Pantalla del validador para leer QR del pasajero.
/// Cámara siempre activa con cooldown de 3 segundos entre escaneos.
/// Auto-detecta subida/bajada según si el pasajero tiene viaje activo.
class QrReaderScreen extends StatefulWidget {
  final int busId;
  final int rutaId;
  final String direccion;
  final int? nodoActual;

  const QrReaderScreen({
    super.key,
    required this.busId,
    required this.rutaId,
    required this.direccion,
    this.nodoActual,
  });

  @override
  State<QrReaderScreen> createState() => _QrReaderScreenState();
}

class _QrReaderScreenState extends State<QrReaderScreen> {
  MobileScannerController? _cameraController;
  bool _isInitialized = false;
  bool _isProcessing = false;
  String? _error;

  // Cooldown
  bool _enCooldown = false;
  int _cooldownSegundos = 0;

  // Resultado visual
  String _statusMessage = 'Esperando QR del pasajero...';
  Color _statusColor = Colors.grey;
  IconData _statusIcon = Icons.qr_code_scanner;

  // Detección de duplicados
  final Map<int, DateTime> _ultimosEscaneos = {};

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    super.dispose();
  }

  Future<void> _initCamera() async {
    try {
      final status = await Permission.camera.status;
      if (status.isDenied) {
        final result = await Permission.camera.request();
        if (!result.isGranted) {
          if (mounted) setState(() => _error = 'Permiso de cámara denegado');
          return;
        }
      }

      await Future.delayed(const Duration(milliseconds: 500));

      _cameraController = MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        facing: CameraFacing.front,
      );

      if (mounted) {
        setState(() {
          _isInitialized = true;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_isProcessing || _enCooldown) return;

    final barcode = capture.barcodes.firstOrNull;
    if (barcode != null && barcode.rawValue != null) {
      final qrData = barcode.rawValue!;
      setState(() => _isProcessing = true);
      _procesarQr(qrData);
    }
  }

  Future<void> _procesarQr(String qrData) async {
    // Verificar firma HMAC y parsear QR
    final verificacion = QrSecurity.verificarQr(qrData);

    if (!verificacion.valido) {
      _mostrarResultado(
        verificacion.mensaje ?? 'QR inválido',
        Colors.red,
        Icons.error,
      );
      return;
    }

    final userId = verificacion.userId;
    if (userId == null) {
      _mostrarResultado('QR no reconocido', Colors.red, Icons.error);
      return;
    }

    final esSimulacion = verificacion.esSimulacion;
    final nodoSimulacion = verificacion.nodoSimulacion;

    // Detectar duplicado: mismo user_id en los últimos 10 segundos
    final ahora = DateTime.now();
    final ultimaVez = _ultimosEscaneos[userId];
    if (ultimaVez != null && ahora.difference(ultimaVez).inSeconds < 10) {
      _mostrarResultado(
        'ID $userId — Escaneo duplicado ignorado',
        Colors.grey,
        Icons.block,
      );
      return;
    }
    _ultimosEscaneos[userId] = ahora;

    // Obtener GPS
    Position? posicion;
    try {
      posicion = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 10),
      );
    } catch (e) {
      // GPS no disponible: se usan coordenadas por defecto
      debugPrint('GPS no disponible: $e');
    }

    final latitud = posicion?.latitude ?? -36.6067;
    final longitud = posicion?.longitude ?? -72.1034;

    // Auto-detectar: verificar si el pasajero tiene viaje activo
    final tieneViajeActivo = await ChoferService.verificarViajeActivo(userIdPasajero: userId);

    Map<String, dynamic> resultado;

    if (tieneViajeActivo) {
      // BAJADA
      if (esSimulacion && nodoSimulacion != null) {
        resultado = await ChoferService.simularBajada(
          userIdPasajero: userId,
          tramoBajada: nodoSimulacion,
          busId: widget.busId,
          direccion: widget.direccion,
        );
      } else {
        resultado = await ChoferService.registrarBajada(
          userIdPasajero: userId,
          latitud: latitud,
          longitud: longitud,
          busId: widget.busId,
          direccion: widget.direccion,
          nodo: widget.nodoActual,
        );
      }

      if (resultado['exito'] == true) {
        await FeedbackService.exito(texto: FeedbackService.vozBajada);
        final tarifaBajada = resultado['tarifa'];
        _mostrarResultado(
          'BAJADA: ID $userId — \$${tarifaBajada is num ? tarifaBajada.toStringAsFixed(0) : tarifaBajada ?? '-'}',
          Colors.orange,
          Icons.check_circle,
        );
        ChoferService.notificarEscaneo(userId);
      } else {
        await FeedbackService.rechazo(texto: FeedbackService.vozRechazado);
        _mostrarResultado(resultado['mensaje'] ?? 'Error en bajada', Colors.red, Icons.error);
      }
    } else {
      // SUBIDA
      if (esSimulacion && nodoSimulacion != null) {
        resultado = await ChoferService.simularSubida(
          busId: widget.busId,
          rutaId: widget.rutaId,
          direccion: widget.direccion,
          userIdPasajero: userId,
          tramoSubida: nodoSimulacion,
        );
      } else {
        resultado = await ChoferService.registrarSubida(
          userIdPasajero: userId,
          busId: widget.busId,
          rutaId: widget.rutaId,
          direccion: widget.direccion,
          latitud: latitud,
          longitud: longitud,
        );
      }

      if (resultado['exito'] == true) {
        await FeedbackService.exito(texto: FeedbackService.vozSubida);
        _mostrarResultado(
          'SUBIDA: ID $userId — Tramo ${resultado['tramo_subida'] ?? '-'}',
          Colors.green,
          Icons.check_circle,
        );
        ChoferService.notificarEscaneo(userId);
      } else {
        await FeedbackService.rechazo(texto: FeedbackService.vozRechazado);
        _mostrarResultado(resultado['mensaje'] ?? 'Error en subida', Colors.red, Icons.error);
      }
    }
  }

  void _mostrarResultado(String mensaje, Color color, IconData icono) {
    setState(() {
      _statusMessage = mensaje;
      _statusColor = color;
      _statusIcon = icono;
      _isProcessing = false;
    });

    // Iniciar cooldown de 3 segundos
    _iniciarCooldown();
  }

  void _iniciarCooldown() {
    setState(() {
      _enCooldown = true;
      _cooldownSegundos = 3;
    });

    // Fase 1: Spinner con cuenta regresiva (3 segundos)
    Future.doWhile(() async {
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted) return false;
      setState(() => _cooldownSegundos--);
      return _cooldownSegundos > 0;
    }).then((_) {
      // Fase 2: Mostrar resultado (tick/X) por 2 segundos
      setState(() => _cooldownSegundos = 0);
      Future.delayed(const Duration(seconds: 2), () {
        if (!mounted) return;
        setState(() {
          _enCooldown = false;
          _statusMessage = 'Esperando QR del pasajero...';
          _statusColor = Colors.grey;
          _statusIcon = Icons.qr_code_scanner;
        });
      });
    });
  }

  Future<bool> _onWillPop() async {
    _cameraController?.stop();

    final password = await _mostrarDialogoContrasena();
    if (password == null) {
      if (mounted) _cameraController?.start();
      return false;
    }

    final verificado = await AuthService.verificarPassword(password);
    if (!mounted) return false;

    if (!verificado) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Contraseña incorrecta'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      _cameraController?.start();
      return false;
    }

    return true;
  }

  Future<String?> _mostrarDialogoContrasena() {
    final controller = TextEditingController();
    bool obscure = true;
    bool isLoading = false;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          icon: const Icon(Icons.lock_outline, size: 48, color: Colors.orange),
          title: const Text('Acceso restringido'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Ingresa la contraseña del personal para salir',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                obscureText: obscure,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Contraseña',
                  prefixIcon: const Icon(Icons.lock_outlined),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(obscure ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setDialogState(() => obscure = !obscure),
                  ),
                ),
                onSubmitted: (_) => _verificar(
                  context, controller, setDialogState, () => isLoading,
                  (v) => setDialogState(() => isLoading = v),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: isLoading
                  ? null
                  : () => _verificar(
                      context, controller, setDialogState, () => isLoading,
                      (v) => setDialogState(() => isLoading = v)),
              child: isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Confirmar'),
            ),
          ],
        ),
      ),
    );
  }

  void _verificar(
    BuildContext context,
    TextEditingController controller,
    void Function(VoidCallback) setDialogState,
    bool Function() getIsLoading,
    void Function(bool) setIsLoading,
  ) async {
    if (getIsLoading()) return;
    if (controller.text.isEmpty) return;

    setIsLoading(true);

    final verificado = await AuthService.verificarPassword(controller.text);

    if (getIsLoading()) {
      setIsLoading(false);
    }

    if (!context.mounted) return;

    if (verificado) {
      Navigator.pop(context, controller.text);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Contraseña incorrecta'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _onWillPop();
        if (shouldPop && context.mounted) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Leer QR del Pasajero'),
        ),
        body: Column(
        children: [
          // Cámara
          Expanded(
            child: _error != null
                ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
                : !_isInitialized
                    ? const Center(child: CircularProgressIndicator())
                    : Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: double.infinity,
                            height: double.infinity,
                            // Espejo horizontal: la cámara frontal se siente "al revés"
                            // sin flip; la detección QR no se ve afectada (solo el preview).
                            child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
                              child: MobileScanner(
                                controller: _cameraController!,
                                onDetect: _onDetect,
                              ),
                            ),
                          ),
                          // Marco de escaneo
                          Container(
                            width: 250,
                            height: 250,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: _enCooldown
                                    ? _statusColor
                                    : Theme.of(context).colorScheme.primary,
                                width: 3,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          // Overlay de cooldown
                          if (_enCooldown)
                            Container(
                              color: Colors.black38,
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_cooldownSegundos > 0) ...[
                                      const SizedBox(
                                        width: 48,
                                        height: 48,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 4,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        'Espera $_cooldownSegundos...',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ] else ...[
                                      Icon(
                                        _statusIcon,
                                        size: 64,
                                        color: _statusColor,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
          ),

          // Barra de estado
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: _statusColor.withAlpha(30),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(_statusIcon, color: _statusColor, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _statusMessage,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _statusColor == Colors.grey ? Colors.grey[600] : _statusColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}
