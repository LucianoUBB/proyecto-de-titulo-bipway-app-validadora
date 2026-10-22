import 'package:flutter_test/flutter_test.dart';
import 'package:validador/utils/rut_validator.dart';

void main() {
  group('validarRut (módulo 11)', () {
    test('RUTs válidos', () {
      expect(validarRut('12.345.678-5'), isNull);
      expect(validarRut('11.111.111-1'), isNull);
      expect(validarRut('22.222.222-2'), isNull);
      expect(validarRut('88.777.666-0'), isNull);
      expect(validarRut('00.000.000-0'), isNull);
      expect(validarRut('99.999.999-9'), isNull);
    });

    test('RUT con K como dígito verificador', () {
      expect(validarRut('77.666.555-K'), isNull);
      expect(validarRut('77.666.555-k'), isNull);
    });

    test('Dígito verificador inválido', () {
      expect(validarRut('12.345.678-9'), isNotNull);
      expect(validarRut('11.111.111-8'), isNotNull);
      expect(validarRut('88.777.666-5'), isNotNull);
    });

    test('Formato inválido o vacío', () {
      expect(validarRut(null), isNotNull);
      expect(validarRut(''), isNotNull);
      expect(validarRut('   '), isNotNull);
      expect(validarRut('1'), isNotNull);
      expect(validarRut('abc-def'), isNotNull);
    });
  });
}
