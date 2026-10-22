import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'local_node_tracker.dart';

/// Servicio de caché local para rutas.
/// Guarda checkpoints en SharedPreferences para funcionar offline.
class RutaCache {
  static const String _prefix = 'ruta_cache_';
  static const String _versionPrefix = 'ruta_version_';
  static const String _configPrefix = 'ruta_config_';

  /// Guardar checkpoints de una ruta en caché local
  static Future<void> guardar({
    required int rutaId,
    required List<Checkpoint> checkpoints,
    required int version,
    required Map<String, dynamic> config,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    
    // Guardar checkpoints como JSON
    final List<Map<String, dynamic>> checkpointsJson = 
        checkpoints.map((cp) => {
          'id': cp.id,
          'nombre': cp.nombre,
          'latitud': cp.latitud,
          'longitud': cp.longitud,
          'orden': cp.orden,
          'tipo': cp.tipo,
        }).toList();
    
    await prefs.setString('$_prefix$rutaId', jsonEncode(checkpointsJson));
    await prefs.setInt('$_versionPrefix$rutaId', version);
    await prefs.setString('$_configPrefix$rutaId', jsonEncode(config));
  }

  /// Cargar checkpoints desde caché local
  static Future<List<Checkpoint>?> cargar(int rutaId) async {
    final prefs = await SharedPreferences.getInstance();
    final String? jsonStr = prefs.getString('$_prefix$rutaId');
    
    if (jsonStr == null) return null;
    
    try {
      final List<dynamic> jsonList = jsonDecode(jsonStr);
      return jsonList.map((json) => Checkpoint.fromJson(json)).toList();
    } catch (e) {
      return null;
    }
  }

  /// Verificar si tiene la ruta en caché
  static Future<bool> tieneRuta(int rutaId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey('$_prefix$rutaId');
  }

  /// Obtener versión cacheada
  static Future<int?> obtenerVersion(int rutaId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('$_versionPrefix$rutaId');
  }

  /// Obtener configuración de la ruta (tarifa, km, etc.)
  static Future<Map<String, dynamic>?> obtenerConfig(int rutaId) async {
    final prefs = await SharedPreferences.getInstance();
    final String? jsonStr = prefs.getString('$_configPrefix$rutaId');
    
    if (jsonStr == null) return null;
    
    try {
      return jsonDecode(jsonStr);
    } catch (e) {
      return null;
    }
  }

  /// Verificar si necesita actualización
  static Future<bool> necesitaActualizacion(int rutaId, int versionServidor) async {
    final int? versionLocal = await obtenerVersion(rutaId);
    if (versionLocal == null) return true;
    return versionLocal < versionServidor;
  }

  /// Eliminar caché de una ruta
  static Future<void> eliminar(int rutaId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_prefix$rutaId');
    await prefs.remove('$_versionPrefix$rutaId');
    await prefs.remove('$_configPrefix$rutaId');
  }

  /// Obtener tamaño de la caché en bytes (aproximado)
  static Future<int> obtenerTamano(int rutaId) async {
    final prefs = await SharedPreferences.getInstance();
    final String? jsonStr = prefs.getString('$_prefix$rutaId');
    if (jsonStr == null) return 0;
    return utf8.encode(jsonStr).length;
  }

  /// Formatear bytes a KB/MB legible
  static String formatearTamano(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
