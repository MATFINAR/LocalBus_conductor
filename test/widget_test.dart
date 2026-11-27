import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:conductor_app_v2/screens/login_screen.dart';
import 'package:conductor_app_v2/theme/app_theme.dart';
import 'package:conductor_app_v2/widgets/guia.dart';

void main() {
  // El tour de la primera visita taparía la pantalla
  setUp(() => BotonGuia.automatico = false);

  testWidgets('El login pide cédula y contraseña', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const LoginScreen()));

    expect(find.text('Cédula'), findsOneWidget);
    expect(find.text('Contraseña'), findsOneWidget);

    await tester.ensureVisible(find.text('INICIAR SESIÓN'));
    await tester.tap(find.text('INICIAR SESIÓN'));
    await tester.pump();

    expect(find.text('Ingresa tu cédula'), findsOneWidget);
    expect(find.text('Ingresa tu contraseña'), findsOneWidget);
  });

  testWidgets('Muestra el aviso con el que se llega al login', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const LoginScreen(mensaje: 'Tu sesión expiró. Vuelve a iniciar sesión.'),
      ),
    );

    expect(find.text('Tu sesión expiró. Vuelve a iniciar sesión.'), findsOneWidget);
  });
}
