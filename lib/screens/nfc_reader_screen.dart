import 'package:flutter/material.dart';

/// Pantalla informativa sobre NFC del validador.
/// El NFC está siempre activo en el home — esta pantalla solo muestra info.
class NfcReaderScreen extends StatefulWidget {
  final int busId;
  final int rutaId;
  final String direccion;

  const NfcReaderScreen({
    super.key,
    required this.busId,
    required this.rutaId,
    required this.direccion,
  });

  @override
  State<NfcReaderScreen> createState() => _NfcReaderScreenState();
}

class _NfcReaderScreenState extends State<NfcReaderScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('NFC del Validador'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Estado
            Card(
              color: Colors.green[50],
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Icon(Icons.nfc, size: 64, color: Colors.green[600]),
                    const SizedBox(height: 12),
                    Text(
                      'NFC siempre activo',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.green[800]),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'El lector NFC está activo automáticamente durante la jornada. '
                      'No necesitas apretar ningún botón.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey[600]),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Dónde acercar
            Card(
              color: Colors.blue[50],
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    const Icon(Icons.phone_android, size: 48, color: Colors.blue),
                    const SizedBox(height: 12),
                    const Text(
                      '¿Dónde acercar el teléfono?',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.blue[100],
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          const Icon(Icons.arrow_downward, size: 32, color: Colors.blue),
                          const SizedBox(height: 8),
                          Text(
                            'Acerca el teléfono del pasajero a la parte inferior del dispositivo, '
                            'cerca de la entrada del cargador (tipo C).',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.blue[800]),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Cómo funciona
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.info_outline, color: Colors.grey[600]),
                        const SizedBox(width: 8),
                        const Text('Cómo funciona', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _paso('1', 'El pasajero activa NFC en su app (Mi QR)'),
                    _paso('2', 'Acerca su teléfono al lector NFC del validador'),
                    _paso('3', 'El validador detecta automáticamente el NFC'),
                    _paso('4', 'Si no tiene viaje activo → registra SUBIDA'),
                    _paso('5', 'Si tiene viaje activo → registra BAJADA y cobra'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paso(String numero, String texto) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.blue[100],
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(numero, style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue[800])),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(texto)),
        ],
      ),
    );
  }
}
