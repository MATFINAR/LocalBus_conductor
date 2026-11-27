import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../models/conductor.dart';
import '../services/api_service.dart';
import '../services/sesion.dart';
import 'login_screen.dart';

class ConductorScreen extends StatefulWidget {
  final Conductor conductor;

  const ConductorScreen({super.key, required this.conductor});

  @override
  State<ConductorScreen> createState() => _ConductorScreenState();
}

class _ConductorScreenState extends State<ConductorScreen> {
  bool _isActive = false;
  bool _isLoading = false;
  bool _enviando = false;
  String _statusMessage = 'Desactivado';
  // Aviso que se queda en pantalla: sin turno, turno terminado o ruta en pausa
  String? _aviso;
  Timer? _locationTimer;
  late final ApiService _apiService = ApiService(token: widget.conductor.token);

  @override
  void initState() {
    super.initState();
    // Al abrir la app con una sesión guardada, el bus pudo quedar activo: se pregunta al servidor
    _refrescarEstado(mostrarAviso: false);
  }

  @override
  void dispose() {
    _locationTimer?.cancel();
    super.dispose();
  }

  /// Respuesta común a los errores del servidor: sesión vencida → login; sin turno o en pausa → aviso fijo.
  Future<void> _manejarError(Object e) async {
    if (e is ApiException && e.sesionVencida) {
      await _salir(mensaje: e.mensaje);
      return;
    }
    if (e is ApiException && e.sinTurno) {
      _detenerEnvio();
      if (mounted) {
        setState(() {
          _isActive = false;
          _statusMessage = e.enPausa ? 'Turno en pausa' : 'Sin turno en curso';
          _aviso = e.mensaje;
        });
      }
      return;
    }
    _showSnackBar(e is ApiException ? e.mensaje : 'Ocurrió un error. Intenta de nuevo.', Colors.red);
  }

  Future<void> _refrescarEstado({bool mostrarAviso = true}) async {
    try {
      final estado = await _apiService.getEstadoBus(widget.conductor.id);
      if (!mounted) return;
      setState(() {
        _isActive = estado['activo'] ?? false;
        _statusMessage = _isActive ? 'Activado' : 'Desactivado';
        _aviso = null;
      });
      if (_isActive) {
        _startSendingLocation();
      } else {
        _detenerEnvio();
      }
      if (mostrarAviso) _showSnackBar('Estado actualizado', Colors.green);
    } catch (e) {
      await _manejarError(e);
    }
  }

  Future<void> _toggleSwitch(bool value) async {
    setState(() {
      _isLoading = true;
    });

    try {
      if (value) {
        await _apiService.activarBus();
        _isActive = true;
        _aviso = null;
        _statusMessage = 'Activado - Enviando ubicación...';
        _startSendingLocation();
        _showSnackBar('Bus activado correctamente', Colors.green);
      } else {
        await _apiService.desactivarBus();
        _isActive = false;
        _statusMessage = 'Desactivado';
        _detenerEnvio();
        _showSnackBar('Bus desactivado', Colors.orange);
      }
    } catch (e) {
      await _manejarError(e);
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _detenerEnvio() {
    _locationTimer?.cancel();
    _locationTimer = null;
  }

  void _startSendingLocation() {
    _locationTimer?.cancel();
    _locationTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      // Si la red está lenta no se amontonan envíos
      if (_enviando || !_isActive) return;
      _enviando = true;
      try {
        final position = await _getCurrentLocation();
        if (position == null || !_isActive) return;
        // El GPS da m/s (o -1 si no la sabe); el servidor espera km/h
        final kmh = position.speed > 0 ? position.speed * 3.6 : 0.0;
        final sigueActivo = await _apiService.enviarUbicacion(
          position.latitude,
          position.longitude,
          velocidad: kmh > 300 ? 300 : kmh,
        );
        if (!mounted) return;
        setState(() {
          if (sigueActivo) {
            _statusMessage = 'Enviando ubicación...';
          } else {
            // Lo apagaron desde otro lado (p. ej. la empresa)
            _isActive = false;
            _statusMessage = 'Desactivado';
            _detenerEnvio();
          }
        });
      } on ApiException catch (e) {
        if (e.sesionVencida || e.sinTurno) {
          await _manejarError(e);
        } else if (mounted) {
          // Sin señal o error pasajero: se sigue intentando
          setState(() => _statusMessage = 'Sin conexión, reintentando...');
        }
      } catch (_) {
        if (mounted) setState(() => _statusMessage = 'Sin conexión, reintentando...');
      } finally {
        _enviando = false;
      }
    });
  }

  Future<Position?> _getCurrentLocation() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _showSnackBar('Activa el GPS', Colors.orange);
        return null;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        _showSnackBar('Permiso de ubicación denegado', Colors.red);
        return null;
      }

      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
    } catch (e) {
      return null;
    }
  }

  Future<void> _confirmarSalida() async {
    final salir = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: Text(_isActive
            ? 'El bus dejará de enviar su ubicación y se desactivará. ¿Quieres cerrar sesión?'
            : '¿Quieres cerrar sesión?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (salir != true) return;

    if (_isActive) {
      try {
        await _apiService.desactivarBus();
      } catch (_) {
        // Si no hay conexión igual se cierra la sesión; el bus sale del mapa al dejar de enviar
      }
    }
    await _salir();
  }

  /// Borra la sesión guardada y vuelve al login (con un aviso si la sesión venció).
  Future<void> _salir({String? mensaje}) async {
    _detenerEnvio();
    _isActive = false;
    await Sesion.cerrar();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (context) => LoginScreen(mensaje: mensaje)),
      (route) => false,
    );
  }

  void _showSnackBar(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Panel del Conductor'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualizar estado',
            onPressed: _refrescarEstado,
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
            onPressed: _isLoading ? null : _confirmarSalida,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Información del conductor
            Card(
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  children: [
                    const Icon(
                      Icons.person,
                      size: 60,
                      color: Colors.blue,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.conductor.nombre,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Cédula: ${widget.conductor.cedula}',
                      style: const TextStyle(
                        fontSize: 14,
                        color: Colors.grey,
                      ),
                    ),
                    if (widget.conductor.empresa.isNotEmpty)
                      Text(
                        widget.conductor.empresa,
                        style: const TextStyle(
                          fontSize: 14,
                          color: Colors.grey,
                        ),
                      ),
                    const Divider(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildInfoItem(
                          Icons.route,
                          'Ruta',
                          widget.conductor.ruta,
                        ),
                        _buildInfoItem(
                          Icons.directions_bus,
                          'Bus',
                          widget.conductor.busPlaca ?? 'Sin asignar',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (_aviso != null) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info, color: Colors.orange.shade800),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(_aviso!, style: TextStyle(color: Colors.orange.shade900)),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 32),
            // Switch
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: _isActive ? Colors.green.shade50 : Colors.grey.shade50,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _isActive ? Colors.green : Colors.grey,
                  width: 2,
                ),
              ),
              child: Column(
                children: [
                  const Text(
                    'Ubicación en tiempo real',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Switch(
                    value: _isActive,
                    onChanged: _isLoading ? null : _toggleSwitch,
                    activeThumbColor: Colors.green,
                    inactiveThumbColor: Colors.grey,
                    activeTrackColor: Colors.green.shade200,
                    inactiveTrackColor: Colors.grey.shade200,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _statusMessage,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: _isActive ? Colors.green : Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_isActive)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.green.shade100,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.circle,
                            color: Colors.green,
                            size: 10,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Enviando ubicación...',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.green,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const Spacer(),
            const Text(
              'Sistema de Transporte - LocalBus',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoItem(IconData icon, String label, String value) {
    return Column(
      children: [
        Icon(icon, color: Colors.blue, size: 28),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: Colors.grey,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
