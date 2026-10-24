import 'package:flutter/services.dart';
import 'tts_service.dart';

/// Feedback háptico, sonoro y de voz para el validador.
class FeedbackService {
  FeedbackService._();

  /// Frases del feedback de voz (editar aquí para cambiar lo que dice el validador).
  static const vozSubida = 'Subida marcada';
  static const vozBajada = 'Bajada marcada';
  static const vozRechazado = 'Rechazado';

  /// Éxito (subida/bajada): click corto + vibración media + voz (si se indica texto).
  static Future<void> exito({String? texto}) async {
    await SystemSound.play(SystemSoundType.click);
    await HapticFeedback.mediumImpact();
    if (texto != null) await TtsService.hablar(texto);
  }

  /// Rechazo (anti-fraude, deuda, baneo, error): vibración fuerte + voz (si se indica texto).
  static Future<void> rechazo({String? texto}) async {
    await HapticFeedback.heavyImpact();
    if (texto != null) await TtsService.hablar(texto);
  }
}
