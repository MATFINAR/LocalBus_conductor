import 'package:flutter/material.dart';

import 'models/conductor.dart';
import 'screens/conductor_screen.dart';
import 'screens/login_screen.dart';
import 'services/servidor.dart';
import 'services/sesion.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppTheme.mode,
      builder: (context, mode, _) => MaterialApp(
        title: 'Conductor LocalBus',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: mode,
        home: const _Inicio(),
      ),
    );
  }
}

/// Si hay una sesión guardada y vigente entra directo al panel; si no, al login.
class _Inicio extends StatefulWidget {
  const _Inicio();

  @override
  State<_Inicio> createState() => _InicioState();
}

class _InicioState extends State<_Inicio> {
  // Se lee una sola vez, no en cada reconstrucción
  final Future<Conductor?> _sesion = _cargar();

  // El host se carga antes de que cualquier pantalla haga peticiones
  static Future<Conductor?> _cargar() async {
    await Servidor.cargar();
    return Sesion.cargar();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Conductor?>(
      future: _sesion,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final conductor = snapshot.data;
        return conductor == null ? const LoginScreen() : ConductorScreen(conductor: conductor);
      },
    );
  }
}
