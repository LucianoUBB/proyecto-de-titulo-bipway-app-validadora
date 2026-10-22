import 'package:flutter/services.dart';

/// Feedback háptico y sonoro nativo para el validador (sin dependencias nuevas).
class FeedbackService {
  FeedbackService._();

  /// Éxito (subida/bajada): click corto + vibración media.
  static Future<void> exito() async {
    await SystemSound.play(SystemSoundType.click);
    await HapticFeedback.mediumImpact();
  }

  /// Rechazo (anti-fraude, deuda, baneo, error): solo vibración fuerte.
  static Future<void> rechazo() async {
    await HapticFeedback.heavyImpact();
  }
}
