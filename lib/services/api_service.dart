import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'servidor.dart';

/// Error que devuelve el servidor (o la falta de conexión), con el mensaje listo para mostrar.
class ApiException implements Exception {
  final String mensaje;
  final int? statusCode;

  /// La ruta del turno está fuera de servicio: el turno queda en pausa hasta que la empresa la reactive.
  final bool enPausa;

  ApiException(this.mensaje, {this.statusCode, this.enPausa = false});

  /// El token venció o ya no es válido (p. ej. la empresa cambió la contraseña): hay que volver al login.
  bool get sesionVencida => statusCode == 401;

  /// Sin turno en este momento, turno terminado o ruta en pausa (409, o 404 en activar y estado).
  bool get sinTurno => statusCode == 409 || statusCode == 404;

  @override
  String toString() => mensaje;
}

class ApiService {
  /// Se cambia desde el login; el valor predeterminado está en Servidor.
  static String get baseUrl => Servidor.url;

  static const Duration _espera = Duration(seconds: 15);

  /// Token de login_conductor. Sin token solo se puede iniciar sesión.
  final String? token;

  ApiService({this.token});

  Map<String, String> get _cabeceras => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  /// Hace la petición y devuelve el JSON. Cualquier respuesta que no sea 2xx se convierte en ApiException.
  Future<Map<String, dynamic>> _pedir(Future<http.Response> Function() peticion) async {
    final http.Response respuesta;
    try {
      respuesta = await peticion().timeout(_espera);
    } on TimeoutException {
      throw ApiException('El servidor tardó demasiado en responder. Revisa tu conexión.');
    } on SocketException {
      throw ApiException('No hay conexión con el servidor. Revisa tu internet.');
    } on http.ClientException {
      throw ApiException('No hay conexión con el servidor. Revisa tu internet.');
    }

    Map<String, dynamic> datos;
    try {
      final cuerpo = jsonDecode(utf8.decode(respuesta.bodyBytes));
      datos = cuerpo is Map<String, dynamic> ? cuerpo : <String, dynamic>{};
    } on FormatException {
      datos = <String, dynamic>{};
    }

    if (respuesta.statusCode >= 200 && respuesta.statusCode < 300) {
      return datos;
    }
    throw ApiException(
      (datos['error'] as String?) ?? 'Error del servidor (${respuesta.statusCode})',
      statusCode: respuesta.statusCode,
      enPausa: datos['en_pausa'] == true,
    );
  }

  /// LOGIN con cédula y contraseña. Devuelve la respuesta completa (token, conductor, bus y turno),
  /// que se guarda tal cual en la sesión y se lee con Conductor.fromJson.
  /// Errores posibles: 401 datos incorrectos, 403 cuenta inhabilitada, 409 sin turno o ruta en pausa,
  /// 429 demasiados intentos.
  Future<Map<String, dynamic>> login(String cedula, String contrasena) {
    return _pedir(() => http.post(
          Uri.parse('$baseUrl/api/login_conductor/'),
          headers: _cabeceras,
          body: jsonEncode({'cedula': cedula, 'contrasena': contrasena}),
        ));
  }

  // ACTIVAR BUS (empezar a prestar el servicio). El conductor sale del token.
  Future<void> activarBus() async {
    await _pedir(() => http.post(
          Uri.parse('$baseUrl/api/activar_bus/'),
          headers: _cabeceras,
          body: jsonEncode({}),
        ));
  }

  // DESACTIVAR BUS (terminar el servicio). Funciona aunque el turno ya haya terminado.
  Future<void> desactivarBus() async {
    await _pedir(() => http.post(
          Uri.parse('$baseUrl/api/desactivar_bus/'),
          headers: _cabeceras,
          body: jsonEncode({}),
        ));
  }

  /// ENVIAR UBICACIÓN. Devuelve false si el servidor responde que el bus no está activo.
  Future<bool> enviarUbicacion(double latitud, double longitud, {double velocidad = 0}) async {
    final datos = await _pedir(() => http.post(
          Uri.parse('$baseUrl/api/enviar_ubicacion/'),
          headers: _cabeceras,
          body: jsonEncode({
            'latitud': latitud,
            'longitud': longitud,
            'velocidad': velocidad,
          }),
        ));
    return datos['status'] != 'inactivo';
  }

  // OBTENER ESTADO DEL BUS (el id de la URL debe ser el del conductor del token)
  Future<Map<String, dynamic>> getEstadoBus(int conductorId) {
    return _pedir(() => http.get(
          Uri.parse('$baseUrl/api/estado_bus/$conductorId/'),
          headers: _cabeceras,
        ));
  }
}
