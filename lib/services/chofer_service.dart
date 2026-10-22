import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'auth_service.dart';

class ChoferService {
  /// Envía request autenticada y procesa 401 (avisa la causa real: expirada u otro dispositivo).
  static Future<http.Response> _authed(http.Request request) async {
    request.headers.addAll(AuthService.authHeaders);
    final streamed = await http.Client().send(request).timeout(const Duration(seconds: 10));
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401) {
      await AuthService.onSesionExpirada(codigo: AuthService.codigo401(response));
    }
    return response;
  }

  static Future<Map<String, dynamic>> jornadaActual() async {
    try {
      final request = http.Request('GET', Uri.parse('${ApiConfig.baseUrl}/api/chofer/jornada/actual'));
      final response = await _authed(request);
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  static Future<Map<String, dynamic>> iniciarJornada(
    String idBus, {
    int? rutaId,
    String? direccion,
  }) async {
    try {
      final body = <String, dynamic>{'id_bus': idBus};
      if (rutaId != null) body['ruta_id'] = rutaId;
      if (direccion != null) body['direccion'] = direccion;

      final response = await _authed(http.Request(
        'POST',
        Uri.parse('${ApiConfig.baseUrl}/api/chofer/jornada/iniciar'),
      )..body = jsonEncode(body));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  /// Heartbeat: marca al chofer como en linea para el panel admin.
  /// Best-effort: si no hay red, no rompe nada (offline-first).
  static Future<void> registrarPresencia() async {
    try {
      // 401 ya manejado en _authed
      await _authed(http.Request(
        'POST',
        Uri.parse('${ApiConfig.baseUrl}/api/chofer/presencia'),
      ));
    } catch (_) {
      // Sin red — el admin mostrara "Sin conexión" si pasa el umbral
    }
  }

  static Future<Map<String, dynamic>> cerrarJornada() async {
    try {
      final response = await _authed(http.Request(
        'POST',
        Uri.parse('${ApiConfig.baseUrl}/api/chofer/jornada/cerrar'),
      ));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  static Future<List<Map<String, dynamic>>> listarBuses() async {
    try {
      final response = await _authed(http.Request(
        'GET',
        Uri.parse('${ApiConfig.baseUrl}/api/tablet/buses'),
      ));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          return List<Map<String, dynamic>>.from(data['buses'] ?? []);
        }
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> listarRutas() async {
    try {
      final response = await _authed(http.Request(
        'GET',
        Uri.parse('${ApiConfig.baseUrl}/api/rutas'),
      ));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          return List<Map<String, dynamic>>.from(data['rutas'] ?? []);
        }
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  static Future<Map<String, dynamic>> simularSubida({
    required int busId,
    required int rutaId,
    required String direccion,
    int userIdPasajero = 1,
    int tramoSubida = 1,
  }) async {
    try {
      final response = await _authed(http.Request(
        'POST',
        Uri.parse('${ApiConfig.baseUrl}/api/simular/subida'),
      )..body = jsonEncode({
          'bus_id': busId,
          'ruta_id': rutaId,
          'direccion': direccion,
          'user_id_pasajero': userIdPasajero,
          'tramo_subida': tramoSubida,
        }));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  static Future<Map<String, dynamic>> verificarActividad({
    required int busId,
    String desde = '',
  }) async {
    try {
      var url = '${ApiConfig.baseUrl}/api/tablet/actividad?bus_id=$busId';
      if (desde.isNotEmpty) url += '&desde=$desde';

      final response = await _authed(http.Request('GET', Uri.parse(url)));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'actividad': false};
    }
  }

  // Registrar subida del pasajero (el validador envía al backend)
  static Future<Map<String, dynamic>> registrarSubida({
    required int userIdPasajero,
    required int busId,
    required int rutaId,
    required String direccion,
    required double latitud,
    required double longitud,
    int? nodo,
    double? montoCobradoSubida,
  }) async {
    try {
      final body = {
        'user_id_pasajero': userIdPasajero,
        'bus_id': busId,
        'ruta_id': rutaId,
        'direccion': direccion,
        'latitud': latitud,
        'longitud': longitud,
        if (nodo != null) 'nodo': nodo,
        if (montoCobradoSubida != null) 'monto_cobrado_subida': montoCobradoSubida,
      };
      final response = await _authed(http.Request(
        'POST',
        Uri.parse('${ApiConfig.baseUrl}/api/viaje/subida'),
      )..body = jsonEncode(body));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  // Registrar bajada del pasajero (el validador envía al backend)
  static Future<Map<String, dynamic>> registrarBajada({
    required int userIdPasajero,
    required double latitud,
    required double longitud,
    required int busId,
    String? direccion,
    int? nodo,
    double? montoCobradoSubida,
  }) async {
    try {
      final Map<String, dynamic> body = {
        'user_id_pasajero': userIdPasajero,
        'latitud': latitud,
        'longitud': longitud,
        'bus_id': busId,
        if (direccion != null) 'direccion': direccion,
        if (nodo != null) 'nodo': nodo,
        if (montoCobradoSubida != null) 'monto_cobrado_subida': montoCobradoSubida,
      };
      final response = await _authed(http.Request(
        'POST',
        Uri.parse('${ApiConfig.baseUrl}/api/viaje/bajada'),
      )..body = jsonEncode(body));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  // Verificar si un pasajero tiene un viaje activo
  static Future<bool> verificarViajeActivo({required int userIdPasajero}) async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/viaje/activo/$userIdPasajero'),
        headers: AuthService.authHeaders,
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['exito'] == true && data['viaje'] != null;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// Verificar si un pasajero tiene deuda pendiente (best-effort)
  /// Retorna null si no hay conexión
  static Future<Map<String, dynamic>?> verificarDeuda(int userId) async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/verificar-deuda/$userId'),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      return null; // Sin conexión
    }
  }

  // Simular bajada (para pruebas con QR de simulación)
  static Future<Map<String, dynamic>> simularBajada({
    required int userIdPasajero,
    required int tramoBajada,
    required int busId,
    String? direccion,
  }) async {
    try {
      final Map<String, dynamic> body = {
        'user_id_pasajero': userIdPasajero,
        'tramo_bajada': tramoBajada,
        'bus_id': busId,
      };
      if (direccion != null) body['direccion'] = direccion;
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/simular/bajada'),
        headers: AuthService.authHeaders,
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  // Descargar datos de jornada (tarifas + ruta) para calculo local
  static Future<Map<String, dynamic>?> descargarDatosJornada() async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/tablet/datos-jornada'),
        headers: AuthService.authHeaders,
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          return data['datos'];
        }
        print('[ChoferService] API retornó exito=false: ${data['mensaje']}');
      } else {
        print('[ChoferService] Error HTTP ${response.statusCode}: ${response.body.substring(0, response.body.length.clamp(0, 200))}');
      }
      return null;
    } catch (e) {
      print('[ChoferService] Excepción en descargarDatosJornada: $e');
      return null;
    }
  }

  static Future<List<int>> descargarUsuariosBaneados() async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/tablet/usuarios-baneados'),
        headers: AuthService.authHeaders,
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          return List<int>.from(
            (data['baneados'] as List).map((u) => u['id'] as int),
          );
        }
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  /// Verificar versión de una ruta en el servidor
  static Future<Map<String, dynamic>?> verificarVersionRuta(int rutaId) async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/tablet/ruta-version/$rutaId'),
        headers: AuthService.authHeaders,
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          return data['ruta'];
        }
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// Notificar al backend que un QR/NFC fue escaneado exitosamente
  static Future<void> notificarEscaneo(int userId) async {
    try {
      await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/scan-notify'),
        headers: AuthService.authHeaders,
        body: jsonEncode({'user_id': userId}),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {
      // Silencioso — es notificación, no crítico
    }
  }
}
