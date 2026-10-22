import 'package:flutter/material.dart';

/// Checklist vivo de requerimientos de contraseña.
/// Se coloca debajo del campo de contraseña y se actualiza mientras se escribe
/// (sin necesidad de setState del padre — usa ListenableBuilder sobre el controller).
class PasswordRequirements extends StatelessWidget {
  final TextEditingController controller;

  const PasswordRequirements({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final password = controller.text;
        final requisitos = <MapEntry<String, bool>>[
          MapEntry('Mínimo 6 caracteres', password.length >= 6),
          MapEntry('1 mayúscula', password.contains(RegExp(r'[A-Z]'))),
          MapEntry('1 minúscula', password.contains(RegExp(r'[a-z]'))),
          MapEntry('1 número', password.contains(RegExp(r'[0-9]'))),
          MapEntry('1 carácter especial', password.contains(RegExp(r'[^A-Za-z0-9]'))),
        ];
        return Padding(
          padding: const EdgeInsets.only(top: 6, left: 4, right: 4, bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final r in requisitos)
                Row(
                  children: [
                    Icon(
                      r.value ? Icons.check_circle : Icons.radio_button_unchecked,
                      size: 14,
                      color: r.value ? Colors.green : Colors.grey,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      r.key,
                      style: TextStyle(
                        fontSize: 12,
                        color: r.value ? Colors.green.shade700 : Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}
