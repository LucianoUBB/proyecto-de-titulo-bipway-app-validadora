import 'package:flutter_test/flutter_test.dart';
import 'package:validador/services/fare_calculator.dart';

/// Evidencias de pruebas unitarias - FareCalculator (Validador Flutter)
/// Patron AAA: Arrange, Act, Assert
void main() {
  group('FareCalculator - Calculo de Tarifa por Tramos', () {
    late FareCalculator calc;

    setUp(() {
      // Arrange: Crear calculadora con valores del backend (precio diferenciado)
      calc = FareCalculator(
        precioTramo: 7.27,
        tarifaMinima: 800.0,
        umbralTramosMinimos: 10,
      );
    });

    // ============================================================
    // Suite 1: Calculo basico
    // ============================================================
    test('Viaje corto: 10 nodos aplica tarifa minima', () {
      // Arrange
      final nodos = 10;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert: 10 * 7.27 = 72.70 < 800, aplica minima
      expect(tarifa, 800.0);
    });

    test('Viaje completo Chillan-Yungay: 1528 nodos', () {
      // Arrange
      final nodos = 1528;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert: 1528 * 7.27 = 11108.56 → techo 11109 (enteros)
      expect(tarifa, 11109);
    });

    test('Viaje medio: 419 nodos (nodo 1 a 420)', () {
      // Arrange
      final nodos = 419;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert: 419 * 7.27 = 3046.13 → techo 3047 (enteros)
      expect(tarifa, 3047);
    });

    test('Limite exacto: 109 nodos aplica tarifa minima', () {
      // Arrange
      final nodos = 109;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert: 109 * 7.27 = 792.43 < 800
      expect(tarifa, 800.0);
    });

    test('Limite: 111 nodos supera tarifa minima', () {
      // Arrange
      final nodos = 111;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert: 111 * 7.27 = 806.97 → techo 807 (enteros)
      expect(tarifa, 807);
    });

    test('Limite: 110 nodos aplica tarifa minima', () {
      // Arrange
      final nodos = 110;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert: 110 * 7.27 = 799.70 < 800, aplica minima
      expect(tarifa, 800.0);
    });

    test('0 nodos retorna tarifa minima', () {
      // Arrange
      final nodos = 0;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert
      expect(tarifa, 800.0);
    });

    test('Nodos negativos retorna tarifa minima', () {
      // Arrange
      final nodos = -5;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert
      expect(tarifa, 800.0);
    });

    test('1 nodo retorna tarifa minima', () {
      // Arrange
      final nodos = 1;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert: 1 * 7.27 = 7.27 < 800
      expect(tarifa, 800.0);
    });

    test('800 nodos supera tarifa minima', () {
      // Arrange
      final nodos = 800;

      // Act
      final tarifa = calc.calcular(nodos);

      // Assert: 800 * 7.27 = 5816.0
      expect(tarifa, 5816.0);
    });
  });

  // ============================================================
  // Suite 2: Crear desde datos del backend
  // ============================================================
  group('FareCalculator.fromBackend()', () {
    test('Crea calculadora desde datos del backend', () {
      // Arrange
      final tarifas = {
        'precio_tramo': 7.27,
        'tarifa_minima': 800.0,
        'umbral_tramos_minimos': 10,
      };

      // Act
      final calc = FareCalculator.fromBackend(tarifas);

      // Assert
      expect(calc.precioTramo, 7.27);
      expect(calc.tarifaMinima, 800.0);
      expect(calc.umbralTramosMinimos, 10);
    });

    test('Usa valores por defecto si faltan datos', () {
      // Arrange
      final tarifas = <String, dynamic>{};

      // Act
      final calc = FareCalculator.fromBackend(tarifas);

      // Assert: defaults son 7.27 (precio nodo ciudad)
      expect(calc.precioTramo, 7.27);
      expect(calc.tarifaMinima, 800.0);
      expect(calc.umbralTramosMinimos, 10);
    });
  });

  // ============================================================
  // Suite 3: Valores por defecto
  // ============================================================
  group('FareCalculator.defaults()', () {
    test('Valores por defecto son correctos', () {
      // Arrange & Act
      final calc = FareCalculator.defaults();

      // Assert
      expect(calc.precioTramo, 7.27);
      expect(calc.tarifaMinima, 800.0);
      expect(calc.umbralTramosMinimos, 10);
      expect(calc.precioNodoAbierto, 58.18);
      expect(calc.precioNodoCiudad, 7.27);
      expect(calc.tarifaTotalRuta, 4800.0);
      expect(calc.kmTotalRuta, 82.5);
    });

    test('Defaults calcula correctamente', () {
      // Arrange
      final calc = FareCalculator.defaults();

      // Act
      final tarifa = calc.calcular(1528);

      // Assert: 1528 * 7.27 = 11108.56 → techo 11109 (enteros)
      expect(tarifa, 11109);
    });
  });

  // ============================================================
  // Suite 4: Serializacion
  // ============================================================
  group('toJson()', () {
    test('Serializa correctamente', () {
      // Arrange
      final calc = FareCalculator(
        precioTramo: 7.27,
        tarifaMinima: 800.0,
        umbralTramosMinimos: 10,
      );

      // Act
      final json = calc.toJson();

      // Assert
      expect(json['precio_tramo'], 7.27);
      expect(json['tarifa_minima'], 800.0);
      expect(json['umbral_tramos_minimos'], 10);
      expect(json['precio_nodo_abierto'], 58.18);
      expect(json['precio_nodo_ciudad'], 7.27);
      expect(json['tarifa_total_ruta'], 4800.0);
      expect(json['km_total'], 82.5);
    });
  });

  // ============================================================
  // Suite 5: calcularDiferenciado
  // ============================================================
  group('calcularDiferenciado()', () {
    late FareCalculator calc;

    setUp(() {
      calc = FareCalculator.defaults();
    });

    test('Lista vacía retorna tarifa mínima', () {
      expect(calc.calcularDiferenciado([]), 800.0);
    });

    test('Solo nodos ciudad aplica mínima', () {
      // 5 nodos ciudad × 7.27 = 36.35 < 800
      expect(calc.calcularDiferenciado(['ciudad', 'ciudad', 'ciudad', 'ciudad', 'ciudad']), 800.0);
    });

    test('Nodos mixtos calcula correctamente', () {
      // 2 ciudad × 7.27 + 2 abierto × 58.18 = 14.54 + 116.36 = 130.90 < 800
      final tarifa = calc.calcularDiferenciado(['ciudad', 'abierto', 'ciudad', 'abierto']);
      expect(tarifa, 800.0); // aún bajo mínima
    });

    test('Muchos nodos abierto supera mínima', () {
      // 15 nodos abierto × 58.18 = 872.70 → techo 873 (enteros)
      final tarifa = calc.calcularDiferenciado(List.filled(15, 'abierto'));
      expect(tarifa, 873);
    });

    test('Tipo desconocido usa precio abierto', () {
      // 15 nodos con tipo desconocido → precio abierto → 873
      final tarifa = calc.calcularDiferenciado(List.filled(15, 'desconocido'));
      expect(tarifa, 873);
    });
  });

  // ============================================================
  // Suite 6: calcularPorDistancia
  // ============================================================
  group('calcularPorDistancia()', () {
    late FareCalculator calc;

    setUp(() {
      calc = FareCalculator.defaults();
    });

    test('0 km retorna tarifa mínima', () {
      expect(calc.calcularPorDistancia(0), 800.0);
    });

    test('Distancia corta aplica mínima', () {
      // 5 km × (4800/82.5) ≈ 290.91 < 800
      expect(calc.calcularPorDistancia(5), 800.0);
    });

    test('Distancia larga supera mínima', () {
      // 20 km × (4800/82.5) ≈ 1163.64 > 800
      final tarifa = calc.calcularPorDistancia(20);
      expect(tarifa, closeTo(1163.64, 0.01));
    });

    test('Ruta completa ≈ tarifa total', () {
      // 82.5 km × (4800/82.5) = 4800
      final tarifa = calc.calcularPorDistancia(82.5);
      expect(tarifa, closeTo(4800.0, 0.01));
    });
  });

  // ============================================================
  // Suite 7: calcularDiferencia (cobro subida/bajada)
  // ============================================================
  group('calcularDiferencia()', () {
    late FareCalculator calc;

    setUp(() {
      calc = FareCalculator.defaults();
    });

    test('Viaje corto: real = mínima → cobro extra 0', () {
      // 3 nodos ciudad = 21.81 → real 800; ya cobró 800
      final dif = calc.calcularDiferencia(['ciudad', 'ciudad', 'ciudad'], 800.0);
      expect(dif, 0.0);
    });

    test('Viaje largo: real > mínima → cobro extra = real - 800', () {
      // 20 nodos abierto = 20 * 58.18 = 1163.60 → techo 1164 (enteros)
      final tipos = List.filled(20, 'abierto');
      final real = calc.calcularDiferenciado(tipos);
      final dif = calc.calcularDiferencia(tipos, 800.0);
      expect(real, 1164);
      expect(dif, real - 800);
    });

    test('Igual a lo cobrado → 0', () {
      final tipos = List.filled(20, 'abierto');
      final real = calc.calcularDiferenciado(tipos);
      final dif = calc.calcularDiferencia(tipos, real);
      expect(dif, 0.0);
    });

    test('real < monto ya cobrado → 0 (sin devolución)', () {
      final dif = calc.calcularDiferencia(['ciudad'], 800.0);
      expect(dif, 0.0);
    });

    test('cobroSubida es la tarifa mínima', () {
      expect(calc.cobroSubida, 800.0);
    });
  });
}
