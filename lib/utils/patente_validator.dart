/// Validación de formato de patentes chilenas — sin DV.
/// El DV vive en el backend (autoridad, con la tabla del instructivo del
/// Registro Civil); aquí solo se descarta basura antes de llamar a la API y
/// el `mensaje` del backend se muestra en SnackBar si aún así falla.
///
/// Espejo de los formatos del instructivo (regla "instructivo manda" del
/// backend): se aceptan letras iniciales como J que la librería estricta
/// rechaza, p. ej. JB4521 (semilla de producción).
String? validarPatente(String? value) {
  if (value == null || value.trim().isEmpty) return 'Patente requerida';
  final limpio = value.replaceAll(RegExp(r'[.\-\s]'), '').toUpperCase();
  if (limpio.isEmpty) return 'Patente requerida';

  const consonantes = 'BCDFGHJKLPRSTVWXYZ';
  final formatos = [
    RegExp('^[$consonantes]{4}[0-9]{2}\$'), // auto nuevo LLLL.NN (BCDF12, HWJP59)
    RegExp(r'^[A-Z]{2}[0-9]{4}$'), // antiguo LL.NNNN (AB1234, JB4521)
    RegExp('^[$consonantes]{3}0[0-9]{2}\$'), // moto nuevo LLL0NN de 6 (BCD012)
    RegExp('^[$consonantes]{3}[0-9]{2}\$'), // moto nuevo de 5 (ABC12)
    RegExp('^[$consonantes]{2}[0-9]{3}\$'), // moto antiguo de 5 (JK123)
  ];
  for (final formato in formatos) {
    if (formato.hasMatch(limpio)) return null;
  }
  return 'Formato de patente inválido. Ej: AB1234 o BCDF12';
}
