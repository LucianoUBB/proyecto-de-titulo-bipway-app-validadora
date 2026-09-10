import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Pantalla de prueba con 2 QRs: subida (nodo 1) y bajada (nodo 400)
class QrTestScreen extends StatefulWidget {
  final int busId;
  final int rutaId;
  final String direccion;

  const QrTestScreen({
    super.key,
    this.busId = 1,
    this.rutaId = 1,
    this.direccion = 'IDA',
  });

  @override
  State<QrTestScreen> createState() => _QrTestScreenState();
}

class _QrTestScreenState extends State<QrTestScreen> {
  int _selectedTab = 0;
  String _qrData = '';
  int _segundosRestantes = 25;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    _generarQr();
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
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _generarQr() {
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final dirChar = widget.direccion == 'IDA' ? 'I' : 'V';
    final qr = 'B${widget.busId}|${widget.rutaId}|$dirChar|T$timestamp';
    setState(() => _qrData = qr);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('QR de Prueba'),
      ),
      body: Column(
        children: [
          // Tabs manuales
          Container(
            color: Colors.grey[100],
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedTab = 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: _selectedTab == 0 ? Colors.green : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.login, color: _selectedTab == 0 ? Colors.green : Colors.grey),
                          const SizedBox(width: 8),
                          Text(
                            'Subida (Nodo 1)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _selectedTab == 0 ? Colors.green : Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedTab = 1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: _selectedTab == 1 ? Colors.orange : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.logout, color: _selectedTab == 1 ? Colors.orange : Colors.grey),
                          const SizedBox(width: 8),
                          Text(
                            'Bajada (Nodo 400)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _selectedTab == 1 ? Colors.orange : Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Contenido
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Info
                  Card(
                    color: _selectedTab == 0 ? Colors.green[50] : Colors.orange[50],
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Icon(
                            _selectedTab == 0 ? Icons.login : Icons.logout,
                            size: 48,
                            color: _selectedTab == 0 ? Colors.green : Colors.orange,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _selectedTab == 0 ? 'QR de Subida' : 'QR de Bajada',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: _selectedTab == 0 ? Colors.green[800] : Colors.orange[800],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _selectedTab == 0
                                ? 'El pasajero escanea este QR para registrar subida (nodo 1)'
                                : 'El pasajero escanea este QR para registrar bajada (nodo 400)',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey[600]),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // QR
                  Card(
                    elevation: 4,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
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
                          LinearProgressIndicator(
                            value: _segundosRestantes / 25,
                            backgroundColor: Colors.grey[200],
                            valueColor: AlwaysStoppedAnimation<Color>(
                              _segundosRestantes <= 3 ? Colors.red : Colors.blue,
                            ),
                          ),
                          const SizedBox(height: 16),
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
                  ),
                  const SizedBox(height: 24),

                  // Instrucciones
                  Card(
                    color: Colors.blue[50],
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.info_outline, color: Colors.blue[700]),
                              const SizedBox(width: 8),
                              Text('Instrucciones', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue[700])),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '1. Frontend → "Crear viaje test"\n'
                            '2. Escanear QR de Subida (esta pestaña)\n'
                            '3. Cambiar a pestaña "Bajada"\n'
                            '4. Escanear QR de Bajada\n'
                            '5. Backend cobra automáticamente',
                            style: TextStyle(fontSize: 13, color: Colors.blue[700]),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
