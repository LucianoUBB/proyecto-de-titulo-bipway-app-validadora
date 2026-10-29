/// Calculadora de tarifas local para la tablet.
/// Usa datos descargados del backend al inicio de jornada.
/// Soporta precio diferenciado por tipo de nodo (ciudad vs abierto).
class FareCalculator {
  double precioTramo; // Legacy: precio por nodo (para backward compatibility)
  double tarifaMinima;
  int umbralTramosMinimos;
  
  // Nuevos campos para precio diferenciado
  double precioNodoAbierto; // Precio por nodo de 1km en ruta abierta
  double precioNodoCiudad;  // Precio por nodo de 125m en ciudad/pueblo
  double tarifaTotalRuta;   // Tarifa total del viaje completo
  double kmTotalRuta;       // Distancia total de la ruta en km

  FareCalculator({
    required this.precioTramo,
    required this.tarifaMinima,
    required this.umbralTramosMinimos,
    this.precioNodoAbierto = 58.18,
    this.precioNodoCiudad = 7.27,
    this.tarifaTotalRuta = 4800.0,
    this.kmTotalRuta = 82.5,
  });

  /// Crear desde datos del backend
  factory FareCalculator.fromBackend(Map<String, dynamic> tarifas) {
    return FareCalculator(
      precioTramo: (tarifas['precio_tramo'] ?? 7.27).toDouble(),
      tarifaMinima: (tarifas['tarifa_minima'] ?? 800.0).toDouble(),
      umbralTramosMinimos: (tarifas['umbral_tramos_minimos'] ?? 10).toInt(),
      precioNodoAbierto: (tarifas['precio_nodo_abierto'] ?? 58.18).toDouble(),
      precioNodoCiudad: (tarifas['precio_nodo_ciudad'] ?? 7.27).toDouble(),
      tarifaTotalRuta: (tarifas['tarifa_total_ruta'] ?? 4800.0).toDouble(),
      kmTotalRuta: (tarifas['km_total'] ?? 82.5).toDouble(),
    );
  }

  /// Valores por defecto (fallback si no hay conexión)
  factory FareCalculator.defaults() {
    return FareCalculator(
      precioTramo: 7.27,
      tarifaMinima: 800.0,
      umbralTramosMinimos: 10,
      precioNodoAbierto: 58.18,
      precioNodoCiudad: 7.27,
      tarifaTotalRuta: 4800.0,
      kmTotalRuta: 82.5,
    );
  }

  /// Entero con techo tras redondear a 3 decimales — paridad exacta con
  /// `a_enteros` del backend (ej: 1.45→2, 1.5→2, 800.0→800).
  static int aEnteros(double x) => ((x * 1000).round() / 1000).ceil();

  /// Calcular tarifa según número de nodos recorridos (legacy/plano)
  /// Siempre aplica tarifa minima si el calculo es menor. Devuelve PESOS ENTEROS.
  int calcular(int nodosRecorridos) {
    if (nodosRecorridos <= 0) return aEnteros(tarifaMinima);
    final tarifa = nodosRecorridos * precioTramo;
    return aEnteros(tarifa < tarifaMinima ? tarifaMinima : tarifa);
  }

  /// Calcular tarifa con precio diferenciado por tipo de nodo (ENTEROS).
  /// [tiposNodos]: lista de tipos de nodo recorridos ("ciudad" o "abierto")
  int calcularDiferenciado(List<String> tiposNodos) {
    if (tiposNodos.isEmpty) return aEnteros(tarifaMinima);

    double total = 0.0;
    for (final tipo in tiposNodos) {
      if (tipo == 'ciudad') {
        total += precioNodoCiudad;
      } else {
        total += precioNodoAbierto;
      }
    }

    return aEnteros(total < tarifaMinima ? tarifaMinima : total);
  }

  /// Cobro extra en bajada: solo la diferencia vs lo cobrado en subida (ENTEROS).
  /// Nunca negativo (sin devolución si la tarifa real < mínima).
  /// [montoYaCobrado] acepta int o double (subida guardada histórica).
  int calcularDiferencia(List<String> tiposNodos, num montoYaCobrado) {
    final real = calcularDiferenciado(tiposNodos);
    final dif = real - montoYaCobrado;
    return dif > 0 ? aEnteros(dif.toDouble()) : 0;
  }

  /// Cobro de subida: siempre la tarifa mínima (entero).
  int get cobroSubida => aEnteros(tarifaMinima);

  /// Calcular tarifa basada en distancia total recorrida (en km)
  double calcularPorDistancia(double kmRecorridos) {
    if (kmRecorridos <= 0) return tarifaMinima;
    
    // Precio por km derivado de la tarifa total
    final precioPorKm = tarifaTotalRuta / kmTotalRuta;
    final tarifa = kmRecorridos * precioPorKm;
    
    return tarifa < tarifaMinima ? tarifaMinima : tarifa;
  }

  Map<String, dynamic> toJson() => {
    'precio_tramo': precioTramo,
    'tarifa_minima': tarifaMinima,
    'umbral_tramos_minimos': umbralTramosMinimos,
    'precio_nodo_abierto': precioNodoAbierto,
    'precio_nodo_ciudad': precioNodoCiudad,
    'tarifa_total_ruta': tarifaTotalRuta,
    'km_total': kmTotalRuta,
  };
}
