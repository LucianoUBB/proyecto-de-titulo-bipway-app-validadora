import 'dart:async';
import 'package:flutter/services.dart';

/// Servicio Flutter para leer tags HCE del pasajero via MethodChannel nativo.
/// El lector NFC está siempre activo cuando hay jornada.
class NfcHceReaderService {
  static const MethodChannel _channel = MethodChannel('cl.luciano.validador/nfc_hce_reader');
  static StreamController<String>? _tagStreamController;
  static bool _initialized = false;

  /// Inicializar el listener de eventos NFC
  static void init() {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onTagRead') {
        final text = call.arguments as String;
        _tagStreamController?.add(text);
      }
    });
  }

  /// Stream de tags NFC leídos
  static Stream<String> get onTagRead {
    _tagStreamController ??= StreamController<String>.broadcast();
    return _tagStreamController!.stream;
  }

  /// Iniciar lector NFC (se queda activo permanentemente)
  static Future<void> startReading() async {
    try {
      await _channel.invokeMethod('startReading');
    } catch (e) {}
  }

  /// Detener lector NFC
  static Future<void> stopReading() async {
    try {
      await _channel.invokeMethod('stopReading');
    } catch (_) {}
  }

  /// Verificar si el dispositivo puede leer HCE
  static Future<bool> canReadHce() async {
    try {
      final result = await _channel.invokeMethod('canReadHce');
      return result == true;
    } catch (e) {
      return false;
    }
  }
}
