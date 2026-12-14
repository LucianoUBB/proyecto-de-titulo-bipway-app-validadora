import 'package:flutter_test/flutter_test.dart';
import 'package:validador/services/qr_security.dart';

/// Auditoría C1/C2 — solo formatos FIRMADOS son válidos y los timestamps
/// futuros/pasados expiran (abs).
///
/// Nota de formato: verificarQr hace `partes[2].replaceFirst('T', '')` y
/// luego DateTime.parse(...).toUtc() — por eso los datos se arman como
/// 'BipWay|{id}|T{iso}' (la T de marker se queda fuera) con hora LOCAL naive
/// (sin Z) para que el parse la trate como local y el instante quede exacto.
void main() {
  group('QrSecurity — formatos firmados (auditoría C1)', () {
    test('acepta QR de pasajero FIRMADO (4 partes)', () {
      final datos = 'BipWay|123|T${DateTime.now().toIso8601String()}';
      final firma = QrSecurity.firmar(datos);
      final r = QrSecurity.verificarQr('$datos|$firma');
      expect(r.valido, isTrue);
      expect(r.userId, 123);
      expect(r.firmado, isTrue);
      expect(r.esSimulacion, isFalse);
    });

    test('RECHAZA legacy de 3 partes sin firma', () {
      final datos = 'BipWay|57|T${DateTime.now().toIso8601String()}';
      final r = QrSecurity.verificarQr(datos);
      expect(r.valido, isFalse);
      expect(r.mensaje, 'QR legacy sin firma no permitido');
    });

    test('RECHAZA simulación legacy de 5 partes sin firma', () {
      final datos = 'B1|1|I|T${DateTime.now().toIso8601String()}|N40';
      final r = QrSecurity.verificarQr(datos);
      expect(r.valido, isFalse);
      expect(r.mensaje, 'QR simulación sin firma no permitido');
    });

    test('acepta simulación FIRMADA (6 partes)', () {
      final datos = 'B1|1|I|T${DateTime.now().toIso8601String()}|N40';
      final firma = QrSecurity.firmar(datos);
      final r = QrSecurity.verificarQr('$datos|$firma');
      expect(r.valido, isTrue);
      expect(r.esSimulacion, isTrue);
      expect(r.nodoSimulacion, 40);
      expect(r.firmado, isTrue);
      expect(r.userId, 1); // legado sin campo U
    });

    test('acepta simulación FIRMADA con identidad del pasajero (7 partes)', () {
      final datos = 'B1|1|I|T${DateTime.now().toIso8601String()}|N40|U4';
      final firma = QrSecurity.firmar(datos);
      final r = QrSecurity.verificarQr('$datos|$firma');
      expect(r.valido, isTrue);
      expect(r.esSimulacion, isTrue);
      expect(r.nodoSimulacion, 40);
      expect(r.userId, 4);
      expect(r.firmado, isTrue);
    });

    test('firma inválida se rechaza', () {
      final datos = 'BipWay|123|T${DateTime.now().toIso8601String()}';
      final r = QrSecurity.verificarQr('$datos|firmafalsa');
      expect(r.valido, isFalse);
      expect(r.mensaje, contains('firma'));
    });
  });

  group('QrSecurity — expiración con abs (auditoría C2)', () {
    test('timestamp FUTURO +10min expira (ventana 60s)', () {
      final futuro =
          DateTime.now().add(const Duration(minutes: 10)).toIso8601String();
      final datos = 'BipWay|99|T$futuro';
      final firma = QrSecurity.firmar(datos);
      final r = QrSecurity.verificarQr('$datos|$firma');
      expect(r.valido, isFalse);
      expect(r.mensaje, 'QR expirado');
    });

    test('timestamp PASADO +10min expira', () {
      final pasado =
          DateTime.now().subtract(const Duration(minutes: 10)).toIso8601String();
      final datos = 'BipWay|99|T$pasado';
      final firma = QrSecurity.firmar(datos);
      final r = QrSecurity.verificarQr('$datos|$firma');
      expect(r.valido, isFalse);
      expect(r.mensaje, 'QR expirado');
    });
  });
}
