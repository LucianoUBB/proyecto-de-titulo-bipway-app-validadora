class ApiConfig {
  //WIFI e IP Casa
  //static const String baseUrl = 'http://192.168.1.70:5000';

  //WIFI e IP Casa Viejito
  //static const String baseUrl = 'http://192.168.1.16:5000';

  //WIFI e IP Casa Andrea
  //static const String baseUrl = 'http://192.168.1.89:5000';

  //WIFI e IP Teléfono
  //static const String baseUrl = 'http://10.180.236.155:5000';

  //WIFI Universidad
  //static const String baseUrl = 'http://192.168.137.1:5000';

  //WIFI CAMPO
  //static const String baseUrl = 'http://192.168.1.26:5000';

  //WIFI ADMINISTRATIVOS`
  //static const String baseUrl = 'http://10.11.0.58:5000';

  //Local (desarrollo)
  //static const String baseUrl = 'http://localhost:5000';

  // SERVIDOR UNIVERSITARIO — puerto asignado 8010 (hostname publico, no IP privada)
  static const String baseUrl = 'http://parra.chillan.ubiobio.cl:8010';

  // Clave HMAC-SHA256 para firmar y hashear (debe coincidir con backend y frontend)
  static const String qrHmacSecret = 'bipway-dev-secret-change-in-production';
}
