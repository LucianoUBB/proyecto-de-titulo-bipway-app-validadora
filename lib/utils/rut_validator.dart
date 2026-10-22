/// Validación de RUT chileno (módulo 11) — sin dependencias externas.
/// Solo aplica al CREAR usuarios; en login se valida únicamente el formato.
String? validarRut(String? value) {
  if (value == null || value.trim().isEmpty) return 'RUT requerido';
  final limpio = value.replaceAll('.', '').replaceAll('-', '').trim().toUpperCase();
  if (limpio.length < 2) return 'RUT inválido';

  final cuerpo = limpio.substring(0, limpio.length - 1);
  final dv = limpio.substring(limpio.length - 1);
  if (!RegExp(r'^\d+$').hasMatch(cuerpo)) return 'RUT inválido';

  int suma = 0;
  int multiplicador = 2;
  for (int i = cuerpo.length - 1; i >= 0; i--) {
    suma += int.parse(cuerpo[i]) * multiplicador;
    multiplicador = multiplicador == 7 ? 2 : multiplicador + 1;
  }
  final resto = suma % 11;
  final dvCalculado = resto == 0 ? '0' : resto == 1 ? 'K' : (11 - resto).toString();

  if (dv != dvCalculado) return 'RUT inválido. Verifica el dígito verificador';
  return null;
}
