import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../models/conductor.dart';
import '../services/api_service.dart';
import '../services/avisos.dart';
import '../services/grabadora.dart';
import '../services/sesion.dart';
import '../theme/app_theme.dart';
import '../widgets/caja_con_franja.dart';
import '../widgets/common_widgets.dart';
import '../widgets/guia.dart';
import '../widgets/lb.dart';
import 'chat_screen.dart';
import 'login_screen.dart';
import 'recorrido_screen.dart';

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
  Timer? _mensajesTimer;
  int _sinLeer = 0;
  bool _chatAbierto = false;
  final _guia = ClavesGuia();
  late final ApiService _apiService = ApiService(token: widget.conductor.token);

  @override
  void initState() {
    super.initState();
    // Al abrir la app con una sesión guardada, el bus pudo quedar activo: se pregunta al servidor
    _refrescarEstado(mostrarAviso: false);
    _mensajesTimer = Timer.periodic(const Duration(seconds: 20), (_) => _contarMensajes());
    // _contarMensajes consulta la ruta de navegación, que no está disponible dentro de initState
    Avisos.i.tocada.addListener(_abrirChat);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _contarMensajes();
      Avisos.i.activar();
    });
  }

  @override
  void dispose() {
    _locationTimer?.cancel();
    _mensajesTimer?.cancel();
    Avisos.i.tocada.removeListener(_abrirChat);
    super.dispose();
  }

  /// Cada 20 s: avisa de los mensajes nuevos (también con otra pantalla encima o la app minimizada) y,
  /// con el panel a la vista, actualiza el número del botón.
  Future<void> _contarMensajes() async {
    if (mounted) Avisos.i.revisar();
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    try {
      final sinLeer = await _apiService.mensajesSinLeer();
      if (mounted) setState(() => _sinLeer = sinLeer);
    } on ApiException catch (e) {
      // Sin señal se intenta en la siguiente vuelta
      if (e.sesionVencida && mounted) await _salir(mensaje: e.mensaje);
    }
  }

  Future<void> _abrirChat() async {
    // Al tocar la notificación con el chat ya abierto no se abre otro encima
    if (_chatAbierto || !mounted) return;
    _chatAbierto = true;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ChatScreen(token: widget.conductor.token)),
    );
    _chatAbierto = false;
    await _contarMensajes();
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
    if (!mounted) return;
    _showSnackBar(e is ApiException ? e.mensaje : 'Ocurrió un error. Intenta de nuevo.', context.lb.rojoInterfaz);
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
      if (mostrarAviso && mounted) _showSnackBar('Estado actualizado', context.lb.verde);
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
        if (mounted) _showSnackBar('Bus activado correctamente', context.lb.verde);
      } else {
        await _apiService.desactivarBus();
        _isActive = false;
        _statusMessage = 'Desactivado';
        _detenerEnvio();
        if (mounted) _showSnackBar('Bus desactivado', context.lb.tinta);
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
        if (mounted) _showSnackBar('Activa el GPS', context.lb.tinta);
        return null;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        if (mounted) _showSnackBar('Permiso de ubicación denegado', context.lb.rojoInterfaz);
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
        content: Text([
          if (_isActive) 'El bus dejará de enviar su ubicación y se desactivará.',
          if (Grabadora.i.abierta) 'La grabación del recorrido se terminará.',
          '¿Quieres cerrar sesión?',
        ].join(' ')),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (salir != true) return;

    // Si no se puede terminar (sin conexión), queda abierta en el servidor y se puede retomar
    if (Grabadora.i.abierta) await Grabadora.i.terminar();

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
    _mensajesTimer?.cancel();
    _isActive = false;
    Grabadora.i.reiniciar();
    await Avisos.i.detener();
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
        content: Text(message, style: TextStyle(color: context.lb.blanco)),
        backgroundColor: color,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lb = context.lb;
    final conductor = widget.conductor;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Panel del Conductor'),
        actions: [
          _guia.marcar('tema', const ThemeToggleButton()),
          _guia.marcar(
            'actualizar',
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Actualizar estado',
              onPressed: _refrescarEstado,
            ),
          ),
          _guia.marcar(
            'salir',
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: 'Cerrar sesión',
              onPressed: _isLoading ? null : _confirmarSalida,
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: BotonGuia(id: 'panel', titulo: 'Guía del panel', pasos: _pasosGuia),
              ),
              const SizedBox(height: 4),
              // Información del conductor
              _guia.marcar(
                'datos',
                Column(
                  children: [
                    CabeceraPagina(
                      etiqueta: 'Conductor',
                      titulo: conductor.nombre,
                      subtitulo: conductor.empresa.isEmpty ? null : conductor.empresa,
                    ),
                    LbDato(etiqueta: 'Cédula', valor: conductor.cedula),
                    LbDato(
                      etiqueta: 'Ruta',
                      hijo: Align(
                        alignment: Alignment.centerLeft,
                        child: PlacaRuta(codigo: conductor.ruta, color: AppTheme.colorDeRuta(conductor.rutaId)),
                      ),
                    ),
                    LbDato(etiqueta: 'Bus', valor: conductor.busPlaca ?? 'Sin asignar'),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (_aviso != null) LbNota(_aviso!, color: lb.amarillo),
              _guia.marcar('ubicacion', _panelUbicacion(lb)),
              const SizedBox(height: 16),
              _guia.marcar(
                'recorrido',
                ListenableBuilder(
                  listenable: Grabadora.i,
                  builder: (context, _) => LbBoton(
                    Grabadora.i.grabando ? 'Ver grabación en curso' : 'Grabar recorrido',
                    estilo: EstiloBoton.secundario,
                    ancho: true,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => RecorridoScreen(token: conductor.token)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _guia.marcar(
                'mensajes',
                LbBoton(
                  _sinLeer > 0 ? 'Mensajes ($_sinLeer sin leer)' : 'Mensajes con la empresa',
                  estilo: EstiloBoton.secundario,
                  ancho: true,
                  onPressed: _abrirChat,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Sistema de Transporte - LocalBus',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.8, color: lb.grisTexto),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<PasoGuia> _pasosGuia() => [
        const PasoGuia('Tu panel', 'Desde aquí prestas el servicio y hablas con tu empresa. Este es un recorrido corto.'),
        PasoGuia('Tu turno', 'Tus datos, la ruta y el bus que tienes asignados ahora.', _guia['datos']),
        PasoGuia(
          'Ubicación en tiempo real',
          'Enciende el interruptor al empezar el servicio para que los pasajeros vean tu bus en el mapa. '
              'Apágalo al terminar y mantén la app a la vista mientras está encendido.',
          _guia['ubicacion'],
        ),
        PasoGuia(
          'Grabar recorrido',
          'Guarda el trayecto que haces para que tu empresa arme la ruta. No necesita turno.',
          _guia['recorrido'],
        ),
        PasoGuia(
          'Mensajes',
          'Escribe a tu empresa y lee lo que te envía. El botón indica cuántos mensajes no has leído.',
          _guia['mensajes'],
        ),
        PasoGuia('Actualizar', 'Consulta de nuevo el estado de tu bus y tu turno.', _guia['actualizar']),
        PasoGuia('Claro u oscuro', 'Cambia los colores de la app.', _guia['tema']),
        PasoGuia('Cerrar sesión', 'Sal al terminar. Dejan de llegarte los avisos de mensajes.', _guia['salir']),
      ];

  /// Interruptor del servicio. La franja y el punto verdes indican que está en vivo.
  Widget _panelUbicacion(LbColors lb) {
    final enVivo = _isActive && !_statusMessage.startsWith('Sin conexión');
    return CajaConFranja(
      color: lb.blanco,
      radio: AppTheme.radioVentana,
      borde: Border(
        top: BorderSide(color: _isActive ? lb.verde : lb.tinta, width: 4),
        left: BorderSide(color: lb.linea),
        right: BorderSide(color: lb.linea),
        bottom: BorderSide(color: lb.linea),
      ),
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Ubicación en tiempo real', style: AppTheme.titulo(size: 22, color: lb.tinta)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (enVivo) ...[const EnVivoDot(), const SizedBox(width: 6)],
                    Expanded(
                      child: Text(
                        _statusMessage,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: enVivo ? lb.verde : lb.grisTexto,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (_isLoading) ...[const Aro(size: 18), const SizedBox(width: 10)],
          Switch(
            value: _isActive,
            onChanged: _isLoading ? null : _toggleSwitch,
            activeThumbColor: lb.blanco,
            activeTrackColor: lb.verde,
          ),
        ],
      ),
    );
  }
}
