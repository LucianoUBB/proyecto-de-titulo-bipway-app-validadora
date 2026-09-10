import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:validador/main.dart';

void main() {
  testWidgets('Validador app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ValidadorApp());
    expect(find.text('BipWay Validador'), findsOneWidget);
  });
}
