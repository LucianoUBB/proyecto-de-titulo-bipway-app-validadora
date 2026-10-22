import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Firma y verificación HMAC-SHA256 para QRs de BipWay.
/// Debe coincidir con la clave del backend y del frontend.
class QrSecurity {
  static const String _secret = 'bipway-dev-secret-change-in-production';
  static const int _expirationSeconds = 60;

  /// Genera firma HMAC-SHA256 para datos del QR.
  static String firmar(String datos) {
    final hmacSha256 = Hmac(sha256, utf8.encode(_secret));
    return hmacSha256.convert(utf8.encode(datos)).toString();
  }

  /// Verifica que la firma del QR sea válida.
  static bool verificar(String datos, String firma) {
    return firmar(datos) == firma;
  }

  /// Verifica un QR completo (firmado o legacy).
  /// Retorna true si el QR es válido (firma OK o legacy sin firma).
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
        if (ahora.difference(timestamp).inSeconds > _expirationSeconds) {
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

    // Formato legacy sin firma: BipWay|{user_id}|T{ts} (3 partes)
    if (partes.length == 3 && partes[0] == 'BipWay') {
      final timestampStr = partes[2].replaceFirst('T', '');
      try {
        final timestamp = DateTime.parse(timestampStr).toUtc();
        final ahora = DateTime.now().toUtc();
        if (ahora.difference(timestamp).inSeconds > _expirationSeconds) {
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
        firmado: false,
      );
    }

    // Formato simulación: B{bus}|{ruta}|{dir}|T{ts}|N{nodo}|{firma} (6 partes)
    if (partes.length == 6 && partes[0].startsWith('B')) {
      final nodoPart = partes.firstWhere(
        (p) => p.startsWith('N'),
        orElse: () => '',
      );
      final nodo = int.tryParse(nodoPart.substring(1));

      // Verificar firma
      final datos = '${partes[0]}|${partes[1]}|${partes[2]}|${partes[3]}|${partes[4]}';
      final firma = partes[5];

      if (!verificar(datos, firma)) {
        return QrVerificationResult(
          valido: false,
          mensaje: 'QR simulación con firma inválida',
        );
      }

      return QrVerificationResult(
        valido: true,
        userId: 1,
        esSimulacion: true,
        nodoSimulacion: nodo,
        firmado: true,
      );
    }

    // Formato legacy simulación sin firma: B{bus}|{ruta}|{dir}|T{ts}|N{nodo} (5 partes)
    if (partes.length == 5 && partes[0].startsWith('B')) {
      final nodoPart = partes.firstWhere(
        (p) => p.startsWith('N'),
        orElse: () => '',
      );
      final nodo = int.tryParse(nodoPart.substring(1));

      return QrVerificationResult(
        valido: true,
        userId: 1,
        esSimulacion: true,
        nodoSimulacion: nodo,
        firmado: false,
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
