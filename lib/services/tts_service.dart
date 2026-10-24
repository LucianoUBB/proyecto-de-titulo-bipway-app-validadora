import 'package:flutter_tts/flutter_tts.dart';

/// Síntesis de voz para feedback auditivo del chofer (autobús ruidoso).
/// Usa el motor TTS de Android vía flutter_tts — sin código nativo propio.
class TtsService {
  TtsService._();

  static final FlutterTts _tts = FlutterTts();
  static bool _iniciado = false;

  /// Prepara el motor al arrancar la app (volumen, velocidad, idioma).
  static Future<void> init() async {
    if (_iniciado) return;
    try {
      await _tts.setVolume(1.0);
      await _tts.setSpeechRate(0.55);
      // Preferir español de Chile; si el motor no lo tiene, degradar.
      for (final lang in ['es-CL', 'es-ES', 'es']) {
        final r = await _tts.setLanguage(lang);
        if (r != null && r != '') break;
      }
      _iniciado = true;
    } catch (_) {
      // Sin motor TTS disponible — la voz queda muda, el resto del feedback (haptic) sigue.
    }
  }

  /// Habla [texto], cortando cualquier utterance anterior (escaneos rápidos).
  static Future<void> hablar(String texto) async {
    await init();
    try {
      await _tts.stop();
      await _tts.speak(texto);
    } catch (_) {
      // Nunca romper el flujo de escaneo por fallo de TTS.
    }
  }
}
