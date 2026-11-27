import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/conductor.dart';

/// Guarda la sesión del conductor en el almacenamiento seguro del teléfono, para no pedir la
/// contraseña cada vez que se abre la app mientras el token siga vigente.
class Sesion {
  static const _almacen = FlutterSecureStorage();
  static const _claveLogin = 'login_conductor';
  static const _claveGuardada = 'login_guardado';

  /// Guarda la respuesta completa del login y cuándo se hizo.
  static Future<void> guardar(Map<String, dynamic> respuestaLogin) async {
    await _almacen.write(key: _claveLogin, value: jsonEncode(respuestaLogin));
    await _almacen.write(key: _claveGuardada, value: DateTime.now().toIso8601String());
  }

  /// La sesión guardada, o null si no hay o si el token ya venció.
  static Future<Conductor?> cargar() async {
    try {
      final texto = await _almacen.read(key: _claveLogin);
      final guardada = DateTime.tryParse(await _almacen.read(key: _claveGuardada) ?? '');
      if (texto == null || guardada == null) return null;

      final conductor = Conductor.fromJson(jsonDecode(texto) as Map<String, dynamic>);
      // Un margen de 5 minutos para no usar un token que vence a mitad de una petición
      final vence = guardada.add(Duration(hours: conductor.tokenVenceEnHoras, minutes: -5));
      if (DateTime.now().isAfter(vence)) {
        await cerrar();
        return null;
      }
      return conductor;
    } catch (_) {
      // Datos dañados o de una versión anterior de la app: se pide iniciar sesión de nuevo
      try {
        await cerrar();
      } catch (_) {}
      return null;
    }
  }

  static Future<void> cerrar() async {
    await _almacen.delete(key: _claveLogin);
    await _almacen.delete(key: _claveGuardada);
  }
}
