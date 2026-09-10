import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'auth_service.dart';
import 'local_database_service.dart';

class PasoNodoService {
  static bool _isSyncing = false;
  static Timer? _periodicTimer;
  static StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  /// Inicializar el servicio de sync automatico
  static void initialize() {
    // Sync automatico cada 2 minutos
    _periodicTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => syncPending(),
    );

    // Sync cuando se recupera conexion
    _connectivitySub = Connectivity().onConnectivityChanged.listen(
      (results) {
        final hasConnection = results.any((r) => r != ConnectivityResult.none);
        if (hasConnection) {
          syncPending();
        }
      },
    );
  }

  /// Registrar paso de nodo para un viaje.
  /// Intenta enviar al servidor inmediatamente.
  /// Si falla (sin conexion), guarda localmente para sync posterior.
  static Future<Map<String, dynamic>> registrarPasoNodo({
    required int viajeId,
  }) async {
    // Intentar envio directo al servidor
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/viaje/paso-nodo'),
        headers: AuthService.authHeaders,
        body: jsonEncode({'viaje_id': viajeId}),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          return {
            'exito': true,
            'nodos_recorridos': data['nodos_recorridos'],
            'online': true,
          };
        }
      }
    } catch (e) {
      // Sin conexion - guardar localmente
    }

    // Fallback: guardar en SQLite local
    await LocalDatabaseService.insertPasoNodo(viajeId: viajeId);
    return {
      'exito': true,
      'mensaje': 'Guardado localmente. Se sincronizara cuando haya red.',
      'online': false,
    };
  }

  /// Registrar paso-nodo para TODOS los viajes activos de un bus.
  /// Usa el endpoint batch del servidor.
  static Future<Map<String, dynamic>> registrarPasoNodoBus({
    required int busId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/viaje/paso-nodo-batch'),
        headers: AuthService.authHeaders,
        body: jsonEncode({'bus_id': busId}),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          return {
            'exito': true,
            'procesados': data['procesados'],
            'errores': data['errores'],
            'detalles': data['detalles'],
            'online': true,
          };
        }
      }
    } catch (e) {
      // Sin conexion - no podemos registrar por bus_id offline
      // porque no sabemos que viajes estan activos
    }

    return {
      'exito': false,
      'mensaje': 'Sin conexion. No se pudo registrar paso-nodo.',
      'online': false,
    };
  }

  /// Sincronizar eventos paso-nodo pendientes con el servidor
  static Future<bool> syncPending() async {
    if (_isSyncing) return false;
    _isSyncing = true;

    try {
      // Verificar conexion
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.every((r) => r == ConnectivityResult.none)) {
        _isSyncing = false;
        return false;
      }

      final pending = await LocalDatabaseService.getPendingPasoNodo();
      if (pending.isEmpty) {
        _isSyncing = false;
        return true;
      }

      // Agrupar por viaje_id para enviar como batch
      final viajes = <Map<String, dynamic>>[];
      final ids = <int>[];
      for (final item in pending) {
        viajes.add({
          'viaje_id': item['viaje_id'],
          'timestamp': item['timestamp'],
        });
        ids.add(item['id'] as int);
      }

      // Enviar batch al servidor
      try {
        final response = await http.post(
          Uri.parse('${ApiConfig.baseUrl}/api/viaje/paso-nodo-batch'),
          headers: AuthService.authHeaders,
          body: jsonEncode({'viajes': viajes}),
        ).timeout(const Duration(seconds: 30));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          if (data['exito'] == true) {
            // Marcar todos como sincronizados
            await LocalDatabaseService.markSyncedList(ids);
            await LocalDatabaseService.clearSynced();

            await LocalDatabaseService.insertSyncLog(
              tipo: 'paso_nodo',
              enviados: viajes.length,
              exitosos: data['procesados'] ?? 0,
              fallidos: data['errores'] ?? 0,
            );

            _isSyncing = false;
            return true;
          }
        }

        // Si el servidor respondio con error, incrementar intentos
        for (final id in ids) {
          await LocalDatabaseService.incrementAttempts(id);
        }
      } catch (e) {
        // Error de red, incrementar intentos
        for (final id in ids) {
          await LocalDatabaseService.incrementAttempts(id);
        }
      }

      await LocalDatabaseService.insertSyncLog(
        tipo: 'paso_nodo',
        enviados: viajes.length,
        exitosos: 0,
        fallidos: viajes.length,
        error: 'Error de sincronizacion',
      );
    } catch (e) {
      // Error general
    }

    _isSyncing = false;
    return false;
  }

  /// Obtener estadisticas de pendientes
  static Future<Map<String, dynamic>> getStats() async {
    return await LocalDatabaseService.getStats();
  }

  /// Limpiar recursos
  static void dispose() {
    _periodicTimer?.cancel();
    _connectivitySub?.cancel();
  }
}
