import 'dart:async';
import 'package:flutter/services.dart';

/// Servicio Flutter para leer tags HCE del pasajero via MethodChannel nativo.
/// El lector NFC está siempre activo cuando hay jornada.
class NfcHceReaderService {
  static const MethodChannel _channel = MethodChannel('cl.luciano.validador/nfc_hce_reader');
  static StreamController<String>? _tagStreamController;
  static StreamController<String>? _cardEventController;
  static bool _initialized = false;

  /// Inicializar el listener de eventos NFC
  static void init() {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onTagRead') {
        final text = call.arguments as String;
        _tagStreamController?.add(text);
      } else if (call.method == 'onCardEvent') {
        final event = call.arguments as String;
        _cardEventController?.add(event);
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

  /// Obtener la fuente NFC activa: "builtin", "usb", o "none"
  static Future<String> getNfcSource() async {
    try {
      final result = await _channel.invokeMethod('getNfcSource');
      return result as String;
    } catch (e) {
      return 'none';
    }
  }

  /// Ejecutar diagnóstico completo del ACR1552U IV.
  /// Devuelve un mapa con: firmware, picc_type, picc_status, polling_techs, etc.
  static Future<Map<String, dynamic>> diagnoseAcr1552u() async {
    try {
      final result = await _channel.invokeMethod('diagnoseAcr1552u');
      if (result is Map) {
        return Map<String, dynamic>.from(result);
      }
      return {'success': false, 'error': 'Respuesta inválida'};
    } catch (e) {
      return {'success': false, 'error': 'Error: $e'};
    }
  }

  // =====================================================================
  //  TESTING ROBUSTO
  // =====================================================================

  /// Stream de eventos de tarjeta (CARD_DETECTED, CARD_REMOVED, etc.)
  static Stream<String> get onCardEvent {
    _cardEventController ??= StreamController<String>.broadcast();
    return _cardEventController!.stream;
  }

  /// Test de múltiples intentos de lectura.
  /// Devuelve: attempts, successes, failures, success_rate, avg_time_ms, etc.
  static Future<Map<String, dynamic>> runReadTest({int attempts = 10}) async {
    try {
      final result = await _channel.invokeMethod('runReadTest', {'attempts': attempts});
      if (result is Map) {
        final data = Map<String, dynamic>.from(result);
        if (data['results'] is Map) {
          data['results'] = Map<String, dynamic>.from(data['results']);
        }
        return data;
      }
      return {'success': false, 'error': 'Respuesta inválida'};
    } catch (e) {
      return {'success': false, 'error': 'Error: $e'};
    }
  }

  /// Test de diferentes secuencias APDU.
  /// Devuelve qué secuencias funcionan y cuáles fallan.
  static Future<Map<String, dynamic>> testApduSequences() async {
    try {
      final result = await _channel.invokeMethod('testApduSequences');
      if (result is Map) {
        final data = Map<String, dynamic>.from(result);
        if (data['results'] is Map) {
          data['results'] = Map<String, dynamic>.from(data['results']);
        }
        return data;
      }
      return {'success': false, 'error': 'Respuesta inválida'};
    } catch (e) {
      return {'success': false, 'error': 'Error: $e'};
    }
  }

  /// Iniciar monitor de eventos de tarjeta en tiempo real.
  static Future<bool> startCardMonitor() async {
    try {
      final result = await _channel.invokeMethod('startCardMonitor');
      return result is Map && result['success'] == true;
    } catch (e) {
      return false;
    }
  }

  /// Detener monitor de eventos de tarjeta.
  static Future<void> stopCardMonitor() async {
    try {
      await _channel.invokeMethod('stopCardMonitor');
    } catch (_) {}
  }

  /// Obtener log completo de diagnóstico.
  static Future<String> getDiagnosticLog() async {
    try {
      final result = await _channel.invokeMethod('getDiagnosticLog');
      return result as String? ?? '';
    } catch (e) {
      return 'Error: $e';
    }
  }

  /// Limpiar log de diagnóstico.
  static Future<void> clearDiagnosticLog() async {
    try {
      await _channel.invokeMethod('clearDiagnosticLog');
    } catch (_) {}
  }
}
