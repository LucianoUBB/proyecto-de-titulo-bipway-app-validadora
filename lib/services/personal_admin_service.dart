import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'auth_service.dart';

class PersonalAdminService {
  static String get _baseUrl => ApiConfig.baseUrl;

  static Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (AuthService.token != null) 'Authorization': 'Bearer ${AuthService.token}',
  };

  static Future<List<dynamic>> listarPersonal() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/admin/personal'),
        headers: _headers,
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          return data['personal'] ?? [];
        }
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  /// Devuelve la respuesta completa del backend (exito/mensaje) para poder
  /// mostrar el motivo exacto de un 400 (RUT, email, sexo, etc.).
  static Future<Map<String, dynamic>?> crearPersonal(Map<String, dynamic> datos) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/admin/personal'),
        headers: _headers,
        body: jsonEncode(datos),
      ).timeout(const Duration(seconds: 10));
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> actualizarPersonal(String rut, Map<String, dynamic> datos) async {
    try {
      final response = await http.put(
        Uri.parse('$_baseUrl/api/admin/personal/$rut'),
        headers: _headers,
        body: jsonEncode(datos),
      ).timeout(const Duration(seconds: 10));

      final data = jsonDecode(response.body);
      if (response.statusCode == 200 && data['exito'] == true) {
        return data['personal'];
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  static Future<bool> _toggleActivo(String rut, String accion) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/admin/personal/$rut/$accion'),
        headers: _headers,
      ).timeout(const Duration(seconds: 10));

      final data = jsonDecode(response.body);
      return response.statusCode == 200 && data['exito'] == true;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> activarPersonal(String rut) => _toggleActivo(rut, 'activar');

  static Future<bool> desactivarPersonal(String rut) => _toggleActivo(rut, 'desactivar');
}
