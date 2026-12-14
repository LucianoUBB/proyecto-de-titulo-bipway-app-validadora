import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';
import '../config/api_config.dart';
import 'auth_service.dart';

class ReportesService {
  static String get _baseUrl => ApiConfig.baseUrl;

  static Map<String, String> get _headers => {
    if (AuthService.token != null) 'Authorization': 'Bearer ${AuthService.token}',
  };

  // Timeouts mayores al default: el PDF puede tardar hasta 30s.
  static Future<Map<String, dynamic>> obtenerReporte({
    required String inicio,
    required String fin,
  }) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/reportes/diario?inicio=$inicio&fin=$fin'),
        headers: _headers,
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['exito'] == true) {
          return data['reporte'];
        }
      }
      return {};
    } catch (e) {
      return {};
    }
  }

  static Future<String?> descargarPdf({
    required String inicio,
    required String fin,
  }) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/reportes/diario/pdf?inicio=$inicio&fin=$fin'),
        headers: _headers,
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        // Guardado vía diálogo del sistema (Android 10+): el administrador
        // elige la carpeta (p. ej. Descargas) sin permisos de almacenamiento.
        final path = await FilePicker.platform.saveFile(
          dialogTitle: 'Guardar reporte PDF',
          fileName: 'bipway_reporte_$inicio-$fin.pdf',
          bytes: response.bodyBytes,
        );
        return path;
      }
      return null;
    } catch (e) {
      return null;
    }
  }
}
