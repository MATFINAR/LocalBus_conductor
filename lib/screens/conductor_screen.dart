import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../models/conductor.dart';
import '../services/api_service.dart';

class ConductorScreen extends StatefulWidget {
  final Conductor conductor;

  const ConductorScreen({super.key, required this.conductor});

  @override
  State<ConductorScreen> createState() => _ConductorScreenState();
}

class _ConductorScreenState extends State<ConductorScreen> {
  bool _isActive = false;
  bool _isLoading = false;
  String _statusMessage = 'Desactivado';
  Timer? _locationTimer;
  final ApiService _apiService = ApiService();

  @override
  void dispose() {
    _locationTimer?.cancel();
    super.dispose();
  }

  Future<void> _toggleSwitch(bool value) async {
    setState(() {
      _isLoading = true;
    });

    try {
      if (value) {
        await _apiService.activarBus(widget.conductor.id);
        _isActive = true;
        _statusMessage = '📡 Activado - Enviando ubicación...';
        _startSendingLocation();
        _showSnackBar('✅ Bus activado correctamente', Colors.green);
      } else {
        await _apiService.desactivarBus(widget.conductor.id);
        _isActive = false;
        _statusMessage = 'Desactivado';
        _locationTimer?.cancel();
        _showSnackBar('⏸️ Bus desactivado', Colors.orange);
      }
    } catch (e) {
      _showSnackBar('❌ Error: ${e.toString()}', Colors.red);
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _startSendingLocation() {
    _locationTimer?.cancel();
    _locationTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      try {
        final position = await _getCurrentLocation();
        if (position != null && _isActive) {
          await _apiService.enviarUbicacion(
            widget.conductor.id,
            position.latitude,
            position.longitude,
            velocidad: position.speed ?? 0,
          );
          if (mounted) {
            setState(() {
              _statusMessage = '📡 Enviando ubicación...';
            });
          }
        }
      } catch (e) {
        if (e.toString().contains('Bus desactivado')) {
          _locationTimer?.cancel();
          if (mounted) {
            setState(() {
              _isActive = false;
              _statusMessage = 'Desactivado';
            });
          }
        }
      }
    });
  }

  Future<Position?> _getCurrentLocation() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _showSnackBar('⚠️ Activa el GPS', Colors.orange);
        return null;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          _showSnackBar('⚠️ Permiso de ubicación denegado', Colors.red);
          return null;
        }
      }

      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
    } catch (e) {
      return null;
    }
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
            onPressed: () async {
              try {
                final estado = await _apiService.getEstadoBus(widget.conductor.id);
                setState(() {
                  _isActive = estado['activo'] ?? false;
                  _statusMessage = _isActive ? 'Activado' : 'Desactivado';
                });
                if (_isActive) {
                  _startSendingLocation();
                } else {
                  _locationTimer?.cancel();
                }
                _showSnackBar('✅ Estado actualizado', Colors.green);
              } catch (e) {
                _showSnackBar('❌ Error al actualizar', Colors.red);
              }
            },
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
                    '📍 Ubicación en tiempo real',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Switch(
                    value: _isActive,
                    onChanged: _isLoading ? null : _toggleSwitch,
                    activeColor: Colors.green,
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