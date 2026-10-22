/// Política de contraseñas NUEVAS (crear o cambiar).
/// Login no usa esta función.
String? validarPasswordFuerte(String? value) {
  if (value == null || value.isEmpty) return 'Ingresa una contraseña';
  if (value.length < 6) return 'Mínimo 6 caracteres';
  if (!value.contains(RegExp(r'[A-Z]'))) return 'Incluye al menos 1 mayúscula';
  if (!value.contains(RegExp(r'[a-z]'))) return 'Incluye al menos 1 minúscula';
  if (!value.contains(RegExp(r'[0-9]'))) return 'Incluye al menos 1 número';
  if (!value.contains(RegExp(r'[^A-Za-z0-9]'))) {
    return 'Incluye al menos 1 carácter especial (*, =, +, etc.)';
  }
  return null;
}

/// Para campos opcionales de cambio de contraseña (vacío = no cambiar).
String? validarPasswordFuerteOpcional(String? value) {
  if (value == null || value.isEmpty) return null;
  return validarPasswordFuerte(value);
}
