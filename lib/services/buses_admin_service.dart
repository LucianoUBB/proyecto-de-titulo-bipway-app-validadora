import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'auth_service.dart';

/// CRUD de patentes de buses (solo admin: /api/admin/buses).
class BusesAdminService {
  static String get _baseUrl => ApiConfig.baseUrl;

  static Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (AuthService.token != null) 'Authorization': 'Bearer ${AuthService.token}',
  };

  static Future<Map<String, dynamic>> listar() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/admin/buses'),
        headers: _headers,
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  static Future<Map<String, dynamic>> crear(String patente, {int? pasajeros}) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/admin/buses'),
        headers: _headers,
        body: jsonEncode({
          'patente': patente,
          if (pasajeros != null) 'pasajeros': pasajeros,
        }),
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  static Future<Map<String, dynamic>> actualizar(
    int busId, {
    String? patente,
    int? pasajeros,
  }) async {
    try {
      final response = await http.put(
        Uri.parse('$_baseUrl/api/admin/buses/$busId'),
        headers: _headers,
        body: jsonEncode({
          if (patente != null) 'patente': patente,
          if (pasajeros != null) 'pasajeros': pasajeros,
        }),
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  static Future<Map<String, dynamic>> _toggle(int busId, String accion) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/admin/buses/$busId/$accion'),
        headers: _headers,
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body);
    } catch (e) {
      return {'exito': false, 'mensaje': 'Error de conexión'};
    }
  }

  static Future<Map<String, dynamic>> activar(int busId) => _toggle(busId, 'activar');

  static Future<Map<String, dynamic>> desactivar(int busId) => _toggle(busId, 'desactivar');
}
