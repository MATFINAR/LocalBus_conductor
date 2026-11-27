import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:conductor_app_v2/screens/login_screen.dart';

void main() {
  testWidgets('El login pide cédula y contraseña', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

    expect(find.text('Cédula'), findsOneWidget);
    expect(find.text('Contraseña'), findsOneWidget);

    await tester.ensureVisible(find.text('Iniciar Sesión'));
    await tester.tap(find.text('Iniciar Sesión'));
    await tester.pump();

    expect(find.text('Ingresa tu cédula'), findsOneWidget);
    expect(find.text('Ingresa tu contraseña'), findsOneWidget);
  });

  testWidgets('Muestra el aviso con el que se llega al login', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: LoginScreen(mensaje: 'Tu sesión expiró. Vuelve a iniciar sesión.')),
    );

    expect(find.text('Tu sesión expiró. Vuelve a iniciar sesión.'), findsOneWidget);
  });
}
