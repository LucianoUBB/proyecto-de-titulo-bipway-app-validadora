import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:validador/widgets/password_requirements.dart';

void main() {
  testWidgets('PasswordRequirements muestra 5 filas y se actualiza en vivo', (tester) async {
    final controller = TextEditingController();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PasswordRequirements(controller: controller),
      ),
    ));

    // 5 requisitos visibles
    expect(find.text('Mínimo 6 caracteres'), findsOneWidget);
    expect(find.text('1 mayúscula'), findsOneWidget);
    expect(find.text('1 minúscula'), findsOneWidget);
    expect(find.text('1 número'), findsOneWidget);
    expect(find.text('1 carácter especial'), findsOneWidget);

    // Al escribir una mayúscula, el requisito se marca cumplido (cambia de color/icono)
    controller.text = 'A';
    await tester.pump();
    final mayuscula = tester.widget<Text>(find.text('1 mayúscula'));
    expect(mayuscula.style?.color, Colors.green.shade700);
  });
}
