import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Firma y verificación HMAC-SHA256 para QRs de BipWay.
/// Debe coincidir con la clave del backend y del frontend.
class QrSecurity {
  static const String _secret = '94adc3ae1db58faf4ef60e2f7b7617c1025d112861594ece6516b4889f51d094';
  static const int _expirationSeconds = 60;

  /// Genera firma HMAC-SHA256 para datos del QR.
  static String firmar(String datos) {
    final hmacSha256 = Hmac(sha256, utf8.encode(_secret));
    return hmacSha256.convert(utf8.encode(datos)).toString();
  }

  /// Comparación de cadenas en tiempo constante (auditoría: evitar
  /// early-return por contenido — longitud distinta sí corta).
  static bool _constTimeEqual(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Verifica que la firma del QR sea válida.
  static bool verificar(String datos, String firma) {
    return _constTimeEqual(firmar(datos), firma);
  }

  /// Verifica un QR completo — SOLO formatos firmados (auditoría C1:
  /// los formatos legacy sin firma se rechazan; los QRs del pasajero y
  /// la simulación siempre se firman al generarse).
  static QrVerificationResult verificarQr(String qrData) {
    final partes = qrData.split('|');

    // Formato nuevo firmado: BipWay|{user_id}|T{ts}|{firma} (4 partes)
    if (partes.length == 4 && partes[0] == 'BipWay') {
      final datos = '${partes[0]}|${partes[1]}|${partes[2]}';
      final firma = partes[3];

      if (!verificar(datos, firma)) {
        return QrVerificationResult(
          valido: false,
          mensaje: 'QR con firma inválida',
        );
      }

      final timestampStr = partes[2].replaceFirst('T', '');
      try {
        final timestamp = DateTime.parse(timestampStr).toUtc();
        final ahora = DateTime.now().toUtc();
        if (ahora.difference(timestamp).inSeconds.abs() > _expirationSeconds) {
          return QrVerificationResult(
            valido: false,
            mensaje: 'QR expirado',
          );
        }
      } catch (_) {
        return QrVerificationResult(
          valido: false,
          mensaje: 'QR con timestamp inválido',
        );
      }

      return QrVerificationResult(
        valido: true,
        userId: int.tryParse(partes[1]),
        esSimulacion: false,
        firmado: true,
      );
    }

    // Legacy SIN firma: rechazado (auditoría C1 — antes aceptaba viajes gratis)
    if (partes.length == 3 && partes[0] == 'BipWay') {
      return QrVerificationResult(
        valido: false,
        mensaje: 'QR legacy sin firma no permitido',
      );
    }

    // Formato simulación: B{bus}|{ruta}|{dir}|T{ts}|N{nodo}[|U{userId}]|{firma}
    // (7 partes con identidad del pasajero;6 = legado con userId fijo1)
    if ((partes.length == 7 || partes.length == 6) && partes[0].startsWith('B')) {
      final nodoPart = partes.firstWhere(
        (p) => p.startsWith('N'),
        orElse: () => '',
      );
      final nodo = int.tryParse(nodoPart.isEmpty ? '' : nodoPart.substring(1));

      // Verificar firma sobre todos los campos menos el último (la firma)
      final firma = partes.last;
      final datos = partes.sublist(0, partes.length - 1).join('|');

      if (!verificar(datos, firma)) {
        return QrVerificationResult(
          valido: false,
          mensaje: 'QR simulación con firma inválida',
        );
      }

      // Identidad real del pasajero (campo U); legado sin U →1
      int userIdSim = 1;
      final userPart = partes.firstWhere(
        (p) => p.startsWith('U'),
        orElse: () => '',
      );
      if (userPart.isNotEmpty) {
        userIdSim = int.tryParse(userPart.substring(1)) ?? 1;
      }

      return QrVerificationResult(
        valido: true,
        userId: userIdSim,
        esSimulacion: true,
        nodoSimulacion: nodo,
        firmado: true,
      );
    }

    // Legacy de simulación SIN firma (5 partes): rechazado (auditoría C1)
    if (partes.length == 5 && partes[0].startsWith('B')) {
      return QrVerificationResult(
        valido: false,
        mensaje: 'QR simulación sin firma no permitido',
      );
    }

    return QrVerificationResult(
      valido: false,
      mensaje: 'QR no reconocido',
    );
  }
}

class QrVerificationResult {
  final bool valido;
  final String? mensaje;
  final int? userId;
  final bool esSimulacion;
  final int? nodoSimulacion;
  final bool firmado;

  QrVerificationResult({
    required this.valido,
    this.mensaje,
    this.userId,
    this.esSimulacion = false,
    this.nodoSimulacion,
    this.firmado = false,
  });
}
