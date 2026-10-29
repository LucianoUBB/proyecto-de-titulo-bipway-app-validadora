import 'package:flutter_test/flutter_test.dart';
import 'package:validador/services/fare_calculator.dart';
import 'package:validador/services/local_node_tracker.dart';
import 'package:validador/services/local_trip_manager.dart';

/// Test del LocalTripManager — validador 100% offline
/// Simula el flujo completo: checkpoints → GPS → subida → bajada → tarifa
void main() {
  // ============================================================
  // Setup: crear ruta simulada con nodos mixtos (ciudad + abierto)
  // ============================================================
  //
  // Ruta simulada: Chillán → Yungay (simplificada)
  // Nodos 1-4: ciudad ($7.27 c/u)
  // Nodos 5-8: abierto ($58.18 c/u)
  // Nodos 9-10: ciudad ($7.27 c/u)
  //
  // Checkpoints con coordenadas ficticias (separated by ~0.001 degree ≈ 111m)
  late List<Checkpoint> checkpoints;
  late FareCalculator calculator;

  setUp(() {
    // Checkpoints spaced ~1.1km apart (0.01 degree) — well outside 200m detection radius
    // This ensures only ONE checkpoint matches per GPS position
    checkpoints = [
      Checkpoint(id: 1, nombre: 'Terminal Chillán', latitud: -36.600, longitud: -72.100, orden: 1, tipo: 'ciudad'),
      Checkpoint(id: 2, nombre: 'Calle 1',          latitud: -36.610, longitud: -72.100, orden: 2, tipo: 'ciudad'),
      Checkpoint(id: 3, nombre: 'Calle 2',          latitud: -36.620, longitud: -72.100, orden: 3, tipo: 'ciudad'),
      Checkpoint(id: 4, nombre: 'Salida Chillán',   latitud: -36.630, longitud: -72.100, orden: 4, tipo: 'ciudad'),
      Checkpoint(id: 5, nombre: 'Ruta km 5',        latitud: -36.640, longitud: -72.100, orden: 5, tipo: 'abierto'),
      Checkpoint(id: 6, nombre: 'Ruta km 6',        latitud: -36.650, longitud: -72.100, orden: 6, tipo: 'abierto'),
      Checkpoint(id: 7, nombre: 'Ruta km 7',        latitud: -36.660, longitud: -72.100, orden: 7, tipo: 'abierto'),
      Checkpoint(id: 8, nombre: 'Entrada Pemuco',   latitud: -36.670, longitud: -72.100, orden: 8, tipo: 'abierto'),
      Checkpoint(id: 9, nombre: 'Pemuco plaza',     latitud: -36.680, longitud: -72.100, orden: 9, tipo: 'ciudad'),
      Checkpoint(id: 10, nombre: 'Pemuco salida',   latitud: -36.690, longitud: -72.100, orden: 10, tipo: 'ciudad'),
    ];

    calculator = FareCalculator.defaults(); // precioNodoCiudad=7.27, precioNodoAbierto=58.18
  });

  // ============================================================
  // Helper: crear tracker + manager con checkpoints cargados
  // ============================================================
  (LocalNodeTracker, LocalTripManager) crearSetup({String direccion = 'IDA'}) {
    final tracker = LocalNodeTracker();
    tracker.init(checkpoints);

    final manager = LocalTripManager(
      tracker: tracker,
      fareCalculator: calculator,
      busId: 1,
      rutaId: 1,
      direccion: direccion,
    );

    return (tracker, manager);
  }

  // ============================================================
  // Test 1: Flujo completo offline — subida en nodo 1, bajada en nodo 5
  // ============================================================
  group('Flujo offline completo', () {
    test('Subida nodo 1 → Bajada nodo 5: tarifa diferenciada (4 ciudad + 0 abierto en rango)', () {
      // Arrange
      final (tracker, manager) = crearSetup();

      // Simular GPS en nodo 1 (Terminal Chillán)
      tracker.verificarConPosicion(-36.600, -72.100);
      expect(tracker.checkpointActual?.id, 1);

      // Act — Subida
      final trip = manager.registrarSubida(100);

      // Assert — Subida registrada
      expect(trip, isNotNull);
      expect(trip!.userIdPasajero, 100);
      expect(trip.nodoCheckIn, 1);
      expect(trip.completado, false);
      expect(manager.tieneViajeActivo(100), true);

      // Simular GPS en nodo 5 (Ruta km 5 — primer nodo abierto)
      tracker.verificarConPosicion(-36.640, -72.100);
      expect(tracker.checkpointActual?.id, 5);

      // Act — Bajada
      final bajada = manager.registrarBajada(100);

      // Assert — Bajada con tarifa diferenciada
      expect(bajada, isNotNull);
      expect(bajada!.completado, true);
      expect(bajada.nodoCheckOut, 5);
      expect(bajada.nodosRecorridos, 4); // |5-1| = 4

      // Rango [1, 5) = nodos 1,2,3,4 = 4 nodos ciudad
      // Tarifa: 4 × $7.27 = $29.08 < $800 → aplica mínima
      expect(bajada.tarifa, 800.0);
      expect(manager.tieneViajeActivo(100), false);
    });

    test('Subida nodo 1 → Bajada nodo 9: mixto ciudad+abierto', () {
      // Arrange
      final (tracker, manager) = crearSetup();

      // Subida en nodo 1
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(200);

      // Bajada en nodo 9 (Pemuco plaza)
      tracker.verificarConPosicion(-36.680, -72.100);
      final bajada = manager.registrarBajada(200);

      // Assert
      expect(bajada, isNotNull);
      expect(bajada!.nodoCheckOut, 9);
      expect(bajada.nodosRecorridos, 8); // |9-1| = 8

      // Rango [1, 9) = nodos 1,2,3,4 (ciudad) + 5,6,7,8 (abierto)
      // Tarifa: 4×7.27 + 4×58.18 = 29.08 + 232.72 = 261.80 < 800 → mínima
      expect(bajada.tarifa, 800.0);
    });

    test('Subida nodo 4 → Bajada nodo 10: mostly abierto, aplica mínima', () {
      // Arrange
      final (tracker, manager) = crearSetup();

      // Subida en nodo 4 (Salida Chillán)
      tracker.verificarConPosicion(-36.630, -72.100);
      manager.registrarSubida(300);

      // Bajada en nodo 10 (Pemuco salida)
      tracker.verificarConPosicion(-36.690, -72.100);
      final bajada = manager.registrarBajada(300);

      // Assert
      expect(bajada, isNotNull);
      expect(bajada!.nodoCheckOut, 10);
      expect(bajada.nodosRecorridos, 6); // |10-4| = 6

      // Rango [4, 10) = nodos 4(ciudad),5,6,7,8(abierto),9(ciudad)
      // Tarifa: 1×7.27 + 4×58.18 + 1×7.27 = 7.27 + 232.72 + 7.27 = 247.26 < 800 → mínima
      expect(bajada.tarifa, 800.0);
    });
  });

  // ============================================================
  // Test 2: Viaje largo que supera tarifa mínima
  // ============================================================
  group('Tarifa diferenciada con nodos abierto', () {
    test('Viaje nodo 1→10 (todos los nodos): aplica mínima', () {
      // Arrange
      final (tracker, manager) = crearSetup();

      // Subida nodo 1
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(400);

      // Bajada nodo 10
      tracker.verificarConPosicion(-36.690, -72.100);
      final bajada = manager.registrarBajada(400);

      // Assert
      expect(bajada, isNotNull);

      // Rango [1, 10) = 9 nodos:
      // nodos 1,2,3,4 = ciudad (4 × 7.27 = 29.08)
      // nodos 5,6,7,8 = abierto (4 × 58.18 = 232.72)
      // nodo 9 = ciudad (1 × 7.27 = 7.27)
      // Total: ~269 < 800 → mínima
      //
      // Para superar mínima necesitamos más nodos abierto.
      // Repetir viaje ida y vuelta varias veces...
      // Pero LocalTripManager solo maneja UN viaje por pasajero.
      // Verificamos que al menos la tarifa es correcta:
      expect(bajada!.tarifa, 800.0); // viaje corto < 800 → mínima → mínima
      expect(bajada.nodosRecorridos, 9);
    });

    test('Viaje con muchos nodos abierto supera tarifa mínima', () {
      // Arrange: crear ruta con más nodos abierto
      final rutaLarga = [
        Checkpoint(id: 1, nombre: 'A', latitud: -36.600, longitud: -72.100, orden: 1, tipo: 'abierto'),
        Checkpoint(id: 2, nombre: 'B', latitud: -36.601, longitud: -72.100, orden: 2, tipo: 'abierto'),
        Checkpoint(id: 3, nombre: 'C', latitud: -36.602, longitud: -72.100, orden: 3, tipo: 'abierto'),
        Checkpoint(id: 4, nombre: 'D', latitud: -36.603, longitud: -72.100, orden: 4, tipo: 'abierto'),
        Checkpoint(id: 5, nombre: 'E', latitud: -36.604, longitud: -72.100, orden: 5, tipo: 'abierto'),
        Checkpoint(id: 6, nombre: 'F', latitud: -36.605, longitud: -72.100, orden: 6, tipo: 'abierto'),
        Checkpoint(id: 7, nombre: 'G', latitud: -36.606, longitud: -72.100, orden: 7, tipo: 'abierto'),
        Checkpoint(id: 8, nombre: 'H', latitud: -36.607, longitud: -72.100, orden: 8, tipo: 'abierto'),
        Checkpoint(id: 9, nombre: 'I', latitud: -36.608, longitud: -72.100, orden: 9, tipo: 'abierto'),
        Checkpoint(id: 10, nombre: 'J', latitud: -36.609, longitud: -72.100, orden: 10, tipo: 'abierto'),
      ];

      final tracker = LocalNodeTracker();
      tracker.init(rutaLarga);
      final manager = LocalTripManager(
        tracker: tracker,
        fareCalculator: calculator,
        busId: 1,
        rutaId: 1,
        direccion: 'IDA',
      );

      // Subida nodo 1
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(500);

      // Bajada nodo 10
      tracker.verificarConPosicion(-36.609, -72.100);
      final bajada = manager.registrarBajada(500);

      // Assert: 9 nodos × $58.18 = $523.62 < $800 → mínima
      expect(bajada, isNotNull);
      expect(bajada!.tarifa, 800.0);

      // Necesitamos nodos abierto para superar $800:
      // 1→15 con regla de extras: subida terminal (sin extra) + bajada suelto (+1)
      // → [1, 16) = 15 nodos × 58.18 = 872.70 > 800
      // Crear ruta con 15 nodos
      final rutaMuyLarga = List.generate(15, (i) =>
        Checkpoint(id: i + 1, nombre: 'N${i + 1}', latitud: -36.600 - i * 0.01, longitud: -72.100, orden: i + 1, tipo: 'abierto'),
      );

      final tracker2 = LocalNodeTracker();
      tracker2.init(rutaMuyLarga);
      final manager2 = LocalTripManager(
        tracker: tracker2,
        fareCalculator: calculator,
        busId: 1,
        rutaId: 1,
        direccion: 'IDA',
      );

      tracker2.verificarConPosicion(-36.600, -72.100);
      manager2.registrarSubida(600);

      // Node 15 at -36.740
      tracker2.verificarConPosicion(-36.740, -72.100);
      final bajada2 = manager2.registrarBajada(600);

      // 15 nodos × $58.18 = $872.70 → techo 873 (enteros)
      expect(bajada2, isNotNull);
      expect(bajada2!.tarifa, 873);
      expect(bajada2.nodosRecorridos, 14);
    });

    test('Regla de extras: suelto→suelto suma 2 nodos, terminal→suelto suma 1', () {
      // Ruta 20 nodos abierto
      final ruta20 = List.generate(20, (i) =>
        Checkpoint(id: i + 1, nombre: 'N${i + 1}', latitud: -36.600 - i * 0.01, longitud: -72.100, orden: i + 1, tipo: 'abierto'),
      );

      // 5→20: ambos sueltos → [4, 21) = 17 nodos × 58.18 = 989.06
      final tracker = LocalNodeTracker();
      tracker.init(ruta20);
      final manager = LocalTripManager(
        tracker: tracker,
        fareCalculator: calculator,
        busId: 1,
        rutaId: 1,
        direccion: 'IDA',
      );
      tracker.verificarConPosicion(-36.600 - 4 * 0.01, -72.100); // nodo 5
      manager.registrarSubida(700);
      tracker.verificarConPosicion(-36.600 - 19 * 0.01, -72.100); // nodo 20
      final bajada = manager.registrarBajada(700);

      expect(bajada, isNotNull);
      // 17 × 58.18 = 989.06 → techo 990; extra = 990 − 800 = 190 (enteros)
      expect(bajada!.tarifa, 990);
      expect(bajada.cobroExtra, 190);

      // 1→20: subida terminal (sin extra) → [1, 21) = 20 nodos × 58.18 = 1163.60
      final tracker2 = LocalNodeTracker();
      tracker2.init(ruta20);
      final manager2 = LocalTripManager(
        tracker: tracker2,
        fareCalculator: calculator,
        busId: 1,
        rutaId: 1,
        direccion: 'IDA',
      );
      tracker2.verificarConPosicion(-36.600, -72.100); // nodo 1
      manager2.registrarSubida(701);
      tracker2.verificarConPosicion(-36.600 - 19 * 0.01, -72.100); // nodo 20
      final bajada2 = manager2.registrarBajada(701);

      expect(bajada2, isNotNull);
      // 20 × 58.18 = 1163.60 → techo 1164 (enteros)
      expect(bajada2!.tarifa, 1164);
    });
  });

  // ============================================================
  // Test 3: Reglas de negocio
  // ============================================================
  group('Reglas de negocio', () {
    test('No se puede registrar subida duplicada', () {
      final (tracker, manager) = crearSetup();

      tracker.verificarConPosicion(-36.600, -72.100);
      final trip1 = manager.registrarSubida(100);
      expect(trip1, isNotNull);

      // Segunda subida del mismo pasajero → null
      final trip2 = manager.registrarSubida(100);
      expect(trip2, isNull);
    });

    test('Bajada sin subida retorna null', () {
      final (_, manager) = crearSetup();
      final bajada = manager.registrarBajada(999);
      expect(bajada, isNull);
    });

    test('Múltiples pasajeros independientes', () {
      final (tracker, manager) = crearSetup();

      // Pasajero A sube nodo 1
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);

      // Pasajero B sube nodo 3
      tracker.verificarConPosicion(-36.620, -72.100);
      manager.registrarSubida(200);

      expect(manager.tieneViajeActivo(100), true);
      expect(manager.tieneViajeActivo(200), true);
      expect(manager.totalViajes, 2);

      // Pasajero A baja nodo 5
      tracker.verificarConPosicion(-36.640, -72.100);
      final bajadaA = manager.registrarBajada(100);
      expect(bajadaA, isNotNull);
      expect(bajadaA!.completado, true);

      // Pasajero B sigue activo
      expect(manager.tieneViajeActivo(100), false);
      expect(manager.tieneViajeActivo(200), true);
      expect(manager.viajesCompletados, 1);
    });
  });

  // ============================================================
  // Test 4: Batch JSON para sync al backend
  // ============================================================
  group('Batch JSON para sync', () {
    test('toBatchJson incluye viajes completados con tarifa', () {
      final (tracker, manager) = crearSetup();

      // Crear 2 viajes completados
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);
      tracker.verificarConPosicion(-36.640, -72.100);
      manager.registrarBajada(100);

      tracker.verificarConPosicion(-36.620, -72.100);
      manager.registrarSubida(200);
      tracker.verificarConPosicion(-36.660, -72.100);
      manager.registrarBajada(200);

      // Act
      final batch = manager.toBatchJson();

      // Assert
      expect(batch['bus_id'], 1);
      expect(batch['ruta_id'], 1);
      expect(batch['direccion'], 'IDA');
      expect(batch['viajes'], isA<List>());
      expect((batch['viajes'] as List).length, 2);

      final v1 = (batch['viajes'] as List)[0] as Map<String, dynamic>;
      expect(v1['user_id_pasajero'], 100);
      expect(v1['nodo_check_in'], 1);
      expect(v1['nodo_check_out'], 5);
      // Viaje corto: cobro extra = 0; lo cobrado en subida = 800; real = 800
      expect(v1['cobro_extra'], 0.0);
      expect(v1['monto_cobrado_subida'], 800.0);
      expect(v1['tarifa_real'], 800.0);
      expect(v1['completado'], true);

      final v2 = (batch['viajes'] as List)[1] as Map<String, dynamic>;
      expect(v2['user_id_pasajero'], 200);
      expect(v2['nodo_check_in'], 3);
      expect(v2['nodo_check_out'], 7);
    });

    test('toBatchJson solo incluye viajes completados (no activos)', () {
      final (tracker, manager) = crearSetup();

      // Viaje completado
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);
      tracker.verificarConPosicion(-36.640, -72.100);
      manager.registrarBajada(100);

      // Viaje activo (sin bajada)
      tracker.verificarConPosicion(-36.620, -72.100);
      manager.registrarSubida(200);

      final batch = manager.toBatchJson();
      final viajes = batch['viajes'] as List;

      expect(viajes.length, 1); // Solo el completado
      expect(viajes[0]['user_id_pasajero'], 100);
    });
  });

  // ============================================================
  // Test 5: Dirección VUELTA
  // ============================================================
  group('Dirección VUELTA', () {
    test('Bajada en nodo menor que subida (vuelta)', () {
      final (tracker, manager) = crearSetup(direccion: 'VUELTA');

      // Subida en nodo 10 (Pemuco — más lejos)
      tracker.verificarConPosicion(-36.690, -72.100);
      manager.registrarSubida(700);

      // Bajada en nodo 6 (más cerca del origen)
      tracker.verificarConPosicion(-36.650, -72.100);
      final bajada = manager.registrarBajada(700);

      expect(bajada, isNotNull);
      expect(bajada!.nodoCheckIn, 10);
      expect(bajada.nodoCheckOut, 6);
      expect(bajada.nodosRecorridos, 4); // |6-10| = 4

      // _obtenerTiposNodos normaliza: inicio=6, fin=10
      // Rango [6, 10) = nodos 6,7,8(abierto),9(ciudad)
      // Tarifa: 3×58.18 + 1×7.27 = 174.54 + 7.27 = 181.81 < 800 → mínima
      expect(bajada.tarifa, 800.0);
    });
  });

  // ============================================================
  // Test 6: FareCalculator.fromBackend con datos del backend
  // ============================================================
  group('FareCalculator.fromBackend + LocalTripManager', () {
    test('Usa tarifas del backend para calcular offline', () {
      // Arrange: simular datos que llegarían del backend
      final tarifasBackend = {
        'precio_tramo': 7.27,
        'tarifa_minima': 800.0,
        'umbral_tramos_minimos': 10,
        'precio_nodo_abierto': 58.18,
        'precio_nodo_ciudad': 7.27,
        'tarifa_total_ruta': 4800.0,
        'km_total': 82.5,
      };

      final calc = FareCalculator.fromBackend(tarifasBackend);
      final tracker = LocalNodeTracker();
      tracker.init(checkpoints);
      final manager = LocalTripManager(
        tracker: tracker,
        fareCalculator: calc,
        busId: 1,
        rutaId: 1,
        direccion: 'IDA',
      );

      // Subida nodo 1, bajada nodo 10
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(800);
      tracker.verificarConPosicion(-36.650, -72.100);
      final bajada = manager.registrarBajada(800);

      // Assert: misma tarifa que con defaults
      expect(bajada, isNotNull);
      expect(bajada!.tarifa, 800.0); // viaje corto < 800 → mínima
    });
  });

  // ============================================================
  // Test 7: Anti-fraude local — validación de dirección
  // ============================================================
  group('Anti-fraude local', () {
    test('Bajada en IDA: nodo bajada > nodo subida (válido)', () {
      final (tracker, manager) = crearSetup(direccion: 'IDA');

      // Subida nodo 1
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);

      // Bajada nodo 5 (> 1 en IDA)
      final validacion = manager.validarBajada(100, 5);
      expect(validacion.permitido, true);
    });

    test('Bajada en IDA: nodo bajada <= nodo subida (rechazado)', () {
      final (tracker, manager) = crearSetup(direccion: 'IDA');

      // Subida nodo 5
      tracker.verificarConPosicion(-36.640, -72.100);
      manager.registrarSubida(100);

      // Intentar bajar en nodo 3 (< 5 en IDA)
      final validacion = manager.validarBajada(100, 3);
      expect(validacion.permitido, false);
      expect(validacion.mensaje, contains('Bajada inválida en IDA'));
    });

    test('Bajada en VUELTA: nodo bajada < nodo subida (válido)', () {
      final (tracker, manager) = crearSetup(direccion: 'VUELTA');

      // Subida nodo 8
      tracker.verificarConPosicion(-36.670, -72.100);
      manager.registrarSubida(100);

      // Bajada nodo 3 (< 8 en VUELTA)
      final validacion = manager.validarBajada(100, 3);
      expect(validacion.permitido, true);
    });

    test('Bajada en VUELTA: nodo bajada >= nodo subida (rechazado)', () {
      final (tracker, manager) = crearSetup(direccion: 'VUELTA');

      // Subida nodo 3
      tracker.verificarConPosicion(-36.620, -72.100);
      manager.registrarSubida(100);

      // Intentar bajar en nodo 8 (> 3 en VUELTA)
      final validacion = manager.validarBajada(100, 8);
      expect(validacion.permitido, false);
      expect(validacion.mensaje, contains('Bajada inválida en VUELTA'));
    });

    test('Sin viaje activo: rechazado', () {
      final (_, manager) = crearSetup();
      final validacion = manager.validarBajada(999, 5);
      expect(validacion.permitido, false);
      expect(validacion.mensaje, contains('No hay viaje activo'));
    });
  });

  // ============================================================
  // Test 8: Auto-cierre de viajes en terminal
  // ============================================================
  group('Auto-cierre terminal', () {
    test('Cierra viajes activos al llegar a nodo terminal', () {
      final (tracker, manager) = crearSetup(direccion: 'IDA');

      // Crear 3 viajes activos
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);
      tracker.verificarConPosicion(-36.620, -72.100);
      manager.registrarSubida(200);
      tracker.verificarConPosicion(-36.640, -72.100);
      manager.registrarSubida(300);

      expect(manager.tieneViajeActivo(100), true);
      expect(manager.tieneViajeActivo(200), true);
      expect(manager.tieneViajeActivo(300), true);

      // Auto-cierre en nodo 180 (terminal Yungay)
      final cerrados = manager.autoCerrarViajesTerminal(180);

      // Assert: los 3 viajes se cerraron
      expect(cerrados.length, 3);
      expect(manager.tieneViajeActivo(100), false);
      expect(manager.tieneViajeActivo(200), false);
      expect(manager.tieneViajeActivo(300), false);

      // Verificar que tienen tarifa
      for (final trip in cerrados) {
        expect(trip.completado, true);
        expect(trip.tarifa, isNotNull);
        expect(trip.nodoCheckOut, 180);
      }
    });

    test('No cierra viaje ya completado', () {
      final (tracker, manager) = crearSetup(direccion: 'IDA');

      // Subida y bajada normal
      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);
      tracker.verificarConPosicion(-36.640, -72.100);
      manager.registrarBajada(100);

      // Auto-cierre — no debe afectar el viaje completado
      final cerrados = manager.autoCerrarViajesTerminal(180);
      expect(cerrados.length, 0);
    });

    test('Detecta nodo como terminal', () {
      final (_, manager) = crearSetup();
      expect(manager.esTerminal(1), true);
      expect(manager.esTerminal(180), true);
      expect(manager.esTerminal(90), false);
      expect(manager.esTerminal(5), false);
    });
  });

  // ============================================================
  // Test 9: Deuda — saldo insuficiente
  // ============================================================
  group('Deuda por saldo insuficiente', () {
    // Ruta larga: nodos abierto que superan la mínima para probar cobro extra
    List<Checkpoint> rutaCobroExtra() => List.generate(20, (i) =>
      Checkpoint(id: i + 1, nombre: 'N${i + 1}', latitud: -36.600 - i * 0.01, longitud: -72.100, orden: i + 1, tipo: 'abierto'),
    );

    (LocalNodeTracker, LocalTripManager) setupLargo() {
      final tracker = LocalNodeTracker();
      tracker.init(rutaCobroExtra());
      final manager = LocalTripManager(
        tracker: tracker,
        fareCalculator: calculator,
        busId: 1,
        rutaId: 1,
        direccion: 'IDA',
      );
      return (tracker, manager);
    }

    test('Saldo suficiente: sin deuda', () {
      final (tracker, manager) = setupLargo();

      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);
      tracker.verificarConPosicion(-36.690, -72.100); // nodo 10

      // Saldo de $5000 — suficiente para el cobro extra
      final bajada = manager.registrarBajada(100, saldoActual: 5000);

      expect(bajada, isNotNull);
      expect(bajada!.deudaPendiente, isNull);
    });

    test('Viaje largo: cobro extra = real - 800', () {
      final (tracker, manager) = setupLargo();

      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);
      tracker.verificarConPosicion(-36.690, -72.100); // nodo 10 → 9 nodos abierto

      final bajada = manager.registrarBajada(100, saldoActual: 5000);

      // 9 × 58.18 = 523.62 < 800 → real 800 → cobro extra 0
      expect(bajada, isNotNull);
      expect(bajada!.cobroExtra, 0.0);
      expect(bajada.tarifa, 800.0);
      expect(bajada.tarifaCobradaSubida, 800.0);
    });

    test('Viaje muy largo: cobro extra positivo y deuda si saldo bajo', () {
      final (tracker, manager) = setupLargo();

      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);
      // nodo 20 → rango [1,20) = 19 nodos abierto × 58.18 = 1105.42
      tracker.verificarConPosicion(-36.600 - 19 * 0.01, -72.100);

      final bajada = manager.registrarBajada(100, saldoActual: 200);

      expect(bajada, isNotNull);
      expect(bajada!.cobroExtra, isNotNull);
      expect(bajada.cobroExtra!, greaterThan(0));
      // Deuda = cobroExtra - saldo (200)
      final esperada = (bajada.cobroExtra! - 200).toStringAsFixed(0);
      expect(bajada.deudaPendiente, esperada);
    });

    test('Viaje corto: sin deuda en bajada (ya cobrado en subida)', () {
      final (tracker, manager) = crearSetup(direccion: 'IDA');

      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);
      tracker.verificarConPosicion(-36.640, -72.100);

      // Viaje corto: cobro extra = 0 → sin deuda de bajada
      final bajada = manager.registrarBajada(100, saldoActual: 0);

      expect(bajada, isNotNull);
      expect(bajada!.cobroExtra, 0.0);
      expect(bajada.deudaPendiente, isNull);
    });
  });

  // ============================================================
  // Test 10: Batch JSON con deuda
  // ============================================================
  group('Batch JSON con deuda', () {
    test('Incluye deuda_pendiente en serialización (viaje largo)', () {
      final ruta = List.generate(20, (i) =>
        Checkpoint(id: i + 1, nombre: 'N${i + 1}', latitud: -36.600 - i * 0.01, longitud: -72.100, orden: i + 1, tipo: 'abierto'),
      );
      final tracker = LocalNodeTracker();
      tracker.init(ruta);
      final manager = LocalTripManager(
        tracker: tracker,
        fareCalculator: calculator,
        busId: 1,
        rutaId: 1,
        direccion: 'IDA',
      );

      tracker.verificarConPosicion(-36.600, -72.100);
      manager.registrarSubida(100);
      tracker.verificarConPosicion(-36.600 - 19 * 0.01, -72.100);
      manager.registrarBajada(100, saldoActual: 100);

      final batch = manager.toBatchJson();
      final viajes = batch['viajes'] as List;
      final v1 = viajes[0] as Map<String, dynamic>;

      expect(v1['cobro_extra'], greaterThan(0));
      expect(v1['deuda_pendiente'], isNotNull);
    });
  });
}
