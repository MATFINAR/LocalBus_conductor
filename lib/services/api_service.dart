import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/conductor.dart';

class ApiService {
  // ===== CAMBIA ESTA IP =====
  // Ejecuta `ipconfig` en la terminal y busca tu IPv4
  static const String baseUrl = 'http://192.168.20.59:8000';
  // ==========================

  // LOGIN - Solo con cédula (sin contraseña)
  Future<Conductor?> login(String cedula) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/login_conductor/'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'cedula': cedula,  // ← Solo envía la cédula
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return Conductor.fromJson(data);
      } else {
        final error = jsonDecode(response.body);
        throw Exception(error['error'] ?? 'Error al iniciar sesión');
      }
    } catch (e) {
      throw Exception('Error de conexión: $e');
    }
  }

  // ACTIVAR BUS
  Future<void> activarBus(int conductorId) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/activar_bus/'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'conductor_id': conductorId}),
      );

      if (response.statusCode != 200) {
        final error = jsonDecode(response.body);
        throw Exception(error['error'] ?? 'Error al activar bus');
      }
    } catch (e) {
      throw Exception('Error de conexión: $e');
    }
  }

  // DESACTIVAR BUS
  Future<void> desactivarBus(int conductorId) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/desactivar_bus/'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'conductor_id': conductorId}),
      );

      if (response.statusCode != 200) {
        final error = jsonDecode(response.body);
        throw Exception(error['error'] ?? 'Error al desactivar bus');
      }
    } catch (e) {
      throw Exception('Error de conexión: $e');
    }
  }

  // ENVIAR UBICACIÓN
  Future<void> enviarUbicacion(
    int conductorId,
    double latitud,
    double longitud, {
    double velocidad = 0,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/enviar_ubicacion/'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'conductor_id': conductorId,
          'latitud': latitud,
          'longitud': longitud,
          'velocidad': velocidad,
        }),
      );

      if (response.statusCode != 200) {
        final error = jsonDecode(response.body);
        if (error['status'] == 'inactivo') {
          throw Exception('Bus desactivado');
        }
        throw Exception(error['error'] ?? 'Error al enviar ubicación');
      }
    } catch (e) {
      rethrow;
    }
  }

  // OBTENER ESTADO DEL BUS
  Future<Map<String, dynamic>> getEstadoBus(int conductorId) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/estado_bus/$conductorId/'),
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        final error = jsonDecode(response.body);
        throw Exception(error['error'] ?? 'Error al obtener estado');
      }
    } catch (e) {
      throw Exception('Error de conexión: $e');
    }
  }
}