import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../screens/login_screen.dart';

class AuthService {
  static String? _token;
  static Map<String, dynamic>? _usuario;
  static String? _passwordLocal;
  static bool _manejandoSesionExpirada = false;

  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// Hashea una contraseña con SHA-256 usando la misma clave que QR HMAC.
  static String _hashPassword(String password) {
    final hmac = Hmac(sha256, utf8.encode(ApiConfig.qrHmacSecret));
    return hmac.convert(utf8.encode(password)).toString();
  }

  static String? get token => _token;
  static Map<String, dynamic>? get usuario => _usuario;
  static bool get isLoggedIn => _token != null;
  static bool get esChofer => _usuario?['tipo_usuario'] == 'chofer';
  static bool get esAdmin => _usuario?['tipo_usuario'] == 'admin';

  static Map<String, String> get authHeaders => {
    'Content-Type': 'application/json',
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('token');
    _passwordLocal = prefs.getString('password_local');
    final userJson = prefs.getString('usuario');
    if (userJson != null) {
      _usuario = jsonDecode(userJson);
    }
  }

  static Future<bool> login(String rut, String password) async {
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/login/chofer'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'rut': rut, 'password': password}),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          _token = data['token'];
          _usuario = data['usuario'];
          _passwordLocal = _hashPassword(password);
          await _saveToLocal();
          return true;
        }
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// Logout local + best-effort invalidar session_id en el backend.
  static Future<void> logout() async {
    final tokenAnterior = _token;
    _token = null;
    _usuario = null;
    _passwordLocal = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    await prefs.remove('usuario');
    await prefs.remove('password_local');

    if (tokenAnterior != null) {
      try {
        await http.post(
          Uri.parse('${ApiConfig.baseUrl}/api/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $tokenAnterior',
          },
        ).timeout(const Duration(seconds: 5));
      } catch (_) {
        // Best-effort
      }
    }
  }

  /// Lee el campo `codigo` de un body 401 del backend (null si no viene).
  static String? codigo401(http.Response response) {
    try {
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) {
        final codigo = data['codigo'];
        if (codigo is String) return codigo;
      }
    } catch (_) {
      // Body no-JSON: sin código
    }
    return null;
  }

  static String _mensajeParaSesion(String? codigo) {
    if (codigo == 'sesion_reemplazada') {
      return 'Sesión iniciada en otro dispositivo';
    }
    // token_expirado / token_antiguo / token_invalido / sin código
    return 'Tu sesión expiró. Inicia sesión nuevamente.';
  }

  /// Cierra sesión local, vuelve al LoginScreen y avisa la causa real del 401.
  static Future<void> onSesionExpirada({String? codigo}) async {
    if (_manejandoSesionExpirada) return;
    _manejandoSesionExpirada = true;
    try {
      await logout();
      final estado = navigatorKey.currentState;
      if (estado != null) {
        ScaffoldMessenger.of(estado.context).showSnackBar(
          SnackBar(
            content: Text(_mensajeParaSesion(codigo)),
            backgroundColor: Colors.orange,
          ),
        );
        await estado.pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    } finally {
      _manejandoSesionExpirada = false;
    }
  }

  static Future<void> _saveToLocal() async {
    final prefs = await SharedPreferences.getInstance();
    if (_token != null) await prefs.setString('token', _token!);
    if (_usuario != null) await prefs.setString('usuario', jsonEncode(_usuario));
    if (_passwordLocal != null) await prefs.setString('password_local', _passwordLocal!);
  }

  static Future<bool> verificarPassword(String password) async {
    // Verificación local primero (comparación de hashes)
    if (_passwordLocal != null && _hashPassword(password) == _passwordLocal) {
      return true;
    }

    // Intentar verificación contra el backend
    try {
      final rut = _usuario?['rut'];
      if (rut == null) return false;

      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/verificar-password'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'rut': rut, 'password': password}),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['exito'] == true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }
}
