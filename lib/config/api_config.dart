class ApiConfig {
  //WIFI e IP Casa
  //static const String baseUrl = 'http://192.168.1.27:5000';

  //WIFI e IP Casa Andrea
  //static const String baseUrl = 'http://192.168.1.92:5000';

  //WIFI e IP Teléfono
  //static const String baseUrl = 'http://10.180.236.155:5000';

  //Local
  static const String baseUrl = 'http://localhost:5000';

  // Clave HMAC-SHA256 para firmar y hashear (debe coincidir con backend y frontend)
  static const String qrHmacSecret = 'bipway-dev-secret-change-in-production';
}
