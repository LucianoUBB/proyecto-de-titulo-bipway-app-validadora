import 'dart:async';
import 'nfc_hce_reader_service.dart';

/// Servicio NFC para el validador.
/// El lector NFC está siempre activo cuando hay jornada.
/// Recibe tags vía stream desde el Kotlin nativo.
class NfcReaderService {
  static StreamSubscription<String>? _tagSubscription;
  static bool _listening = false;

  static Future<bool> isNfcAvailable() async {
    try {
      return await NfcHceReaderService.canReadHce();
    } catch (e) {
      return false;
    }
  }

  /// Iniciar lectura continua de NFC
  static void startContinuousReading() {
    if (_listening) return;
    _listening = true;

    NfcHceReaderService.init();
    NfcHceReaderService.startReading();

    _tagSubscription = NfcHceReaderService.onTagRead.listen((text) {
      // Los tags se procesan directamente desde el Kotlin
      // Este stream es para logging o procesamiento adicional
    });
  }

  /// Detener lectura continua
  static void stopContinuousReading() {
    _listening = false;
    _tagSubscription?.cancel();
    NfcHceReaderService.stopReading();
  }

  /// Leer un solo tag (para uso manual)
  static Future<NfcReadResult> readNfcTag() async {
    try {
      // Esperar el próximo tag del stream
      final completer = Completer<NfcReadResult>();

      final subscription = NfcHceReaderService.onTagRead.listen((text) {
        if (!completer.isCompleted) {
          completer.complete(_parseText(text));
        }
      });

      // Asegurar que el lector esté activo
      await NfcHceReaderService.startReading();

      final result = await completer.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          return NfcReadResult(exito: false, mensaje: 'Tiempo agotado');
        },
      );

      subscription.cancel();
      return result;
    } catch (e) {
      return NfcReadResult(exito: false, mensaje: 'Error: $e');
    }
  }

  static NfcReadResult _parseText(String text) {
    if (text.startsWith('BipWay|')) {
      final parts = text.split('|');
      if (parts.length >= 2) {
        return NfcReadResult(
          exito: true,
          mensaje: 'Tag BipWay leído',
          rutPasajero: parts[1],
          rawData: text,
        );
      }
    }

    if (text.startsWith('B') && text.contains('|')) {
      return NfcReadResult(exito: true, mensaje: 'Tag QR-compatible', rawData: text);
    }

    return NfcReadResult(exito: true, mensaje: 'Tag leído: $text', rawData: text);
  }

  static void stopSession() {
    stopContinuousReading();
  }
}

class NfcReadResult {
  final bool exito;
  final String mensaje;
  final String? rutPasajero;
  final String? rawData;

  NfcReadResult({
    required this.exito,
    required this.mensaje,
    this.rutPasajero,
    this.rawData,
  });
}
