import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'auth_service.dart';

class ChoferService {
  static Future<Map<String, dynamic>> jornadaActual() async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/chofer/jornada/actual'),
        headers: AuthService.authHeaders,
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexion'};
    }
  }

  static Future<Map<String, dynamic>> iniciarJornada(String idBus, {int? rutaId}) async {
    try {
      final body = <String, dynamic>{'id_bus': idBus};
      if (rutaId != null) body['ruta_id'] = rutaId;

      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/chofer/jornada/iniciar'),
        headers: AuthService.authHeaders,
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexion'};
    }
  }

  static Future<Map<String, dynamic>> cerrarJornada() async {
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/chofer/jornada/cerrar'),
        headers: AuthService.authHeaders,
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexion'};
    }
  }

  static Future<List<Map<String, dynamic>>> listarBuses() async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/tablet/buses'),
        headers: AuthService.authHeaders,
      ).timeout(const Duration(seconds: 10));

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
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/rutas'),
        headers: AuthService.authHeaders,
      ).timeout(const Duration(seconds: 10));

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
    String rutPasajero = '11.111.111-1',
    int tramoSubida = 1,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/simular/subida'),
        headers: AuthService.authHeaders,
        body: jsonEncode({
          'bus_id': busId,
          'ruta_id': rutaId,
          'direccion': direccion,
          'rut_pasajero': rutPasajero,
          'tramo_subida': tramoSubida,
        }),
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexion'};
    }
  }

  static Future<Map<String, dynamic>> verificarActividad({
    required int busId,
    String desde = '',
  }) async {
    try {
      var url = '${ApiConfig.baseUrl}/api/tablet/actividad?bus_id=$busId';
      if (desde.isNotEmpty) url += '&desde=$desde';

      final response = await http.get(
        Uri.parse(url),
        headers: AuthService.authHeaders,
      ).timeout(const Duration(seconds: 5));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'actividad': false};
    }
  }

  // Registrar subida del pasajero (el validador envía al backend)
  static Future<Map<String, dynamic>> registrarSubida({
    required String rutPasajero,
    required int busId,
    required int rutaId,
    required String direccion,
    required double latitud,
    required double longitud,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/viaje/subida'),
        headers: AuthService.authHeaders,
        body: jsonEncode({
          'rut_pasajero': rutPasajero,
          'bus_id': busId,
          'ruta_id': rutaId,
          'direccion': direccion,
          'latitud': latitud,
          'longitud': longitud,
        }),
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexion'};
    }
  }

  // Registrar bajada del pasajero (el validador envía al backend)
  static Future<Map<String, dynamic>> registrarBajada({
    required String rutPasajero,
    required double latitud,
    required double longitud,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/viaje/bajada'),
        headers: AuthService.authHeaders,
        body: jsonEncode({
          'rut_pasajero': rutPasajero,
          'latitud': latitud,
          'longitud': longitud,
        }),
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexion'};
    }
  }

  // Verificar si un pasajero tiene un viaje activo
  static Future<bool> verificarViajeActivo({required String rutPasajero}) async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/viaje/activo/$rutPasajero'),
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

  // Simular bajada (para pruebas con QR de simulación)
  static Future<Map<String, dynamic>> simularBajada({
    required String rutPasajero,
    required int tramoBajada,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/simular/bajada'),
        headers: AuthService.authHeaders,
        body: jsonEncode({
          'rut_pasajero': rutPasajero,
          'tramo_bajada': tramoBajada,
        }),
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexion'};
    }
  }
}
