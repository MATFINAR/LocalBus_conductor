import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'api_service.dart';

/// Graba un recorrido (ver core/recorridos.py en el proyecto Django): toma el GPS cada pocos segundos y
/// envía los puntos por tandas. Si se pierde la señal, los puntos se acumulan y se envían después.
///
/// Es una sola para toda la app, así la grabación sigue aunque se salga de su pantalla.
class Grabadora extends ChangeNotifier {
  Grabadora._();

  static final Grabadora i = Grabadora._();

  /// Máximo que acepta el servidor en un envío.
  static const _puntosPorEnvio = 500;
  static const _cadaGps = Duration(seconds: 3);
  static const _cadaEnvio = Duration(seconds: 10);

  ApiService? _api;
  int? _id;
  StreamSubscription<Position>? _gps;
  Timer? _timer;
  Future<void>? _envio;
  final List<Map<String, dynamic>> _pendientes = [];
  Position? _ultima;
  bool _retornoPorMarcar = false;

  bool grabando = false;

  /// Hay una petición de iniciar o terminar en curso.
  bool ocupada = false;
  bool retornoMarcado = false;
  bool sesionVencida = false;
  double km = 0;
  int puntos = 0;
  String? aviso;

  int get pendientes => _pendientes.length;

  /// Queda una grabación sin cerrar en este teléfono (grabando, o detenida con puntos sin enviar).
  bool get abierta => _id != null;

  /// La grabación que el servidor tiene sin terminar, o null.
  Future<Map<String, dynamic>?> consultar(ApiService api) async {
    final datos = await api.recorridoEnCurso();
    return datos['recorrido'] as Map<String, dynamic>?;
  }

  /// Empieza a grabar, o retoma la grabación que el servidor tenga abierta.
  Future<void> iniciar(ApiService api) async {
    if (ocupada || grabando) return;
    ocupada = true;
    aviso = null;
    sesionVencida = false;
    notifyListeners();
    try {
      await _pedirPermiso();
      final datos = await api.iniciarRecorrido();
      final recorrido = datos['recorrido'] as Map<String, dynamic>;
      final id = recorrido['id'] as int;
      if (id != _id) _pendientes.clear();
      _api = api;
      _id = id;
      km = (recorrido['km'] as num?)?.toDouble() ?? 0;
      puntos = (recorrido['puntos'] as num?)?.toInt() ?? 0;
      retornoMarcado = recorrido['retorno_marcado'] == true;
      _escuchar();
    } finally {
      ocupada = false;
      notifyListeners();
    }
  }

  Future<void> _pedirPermiso() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw ApiException('Activa el GPS para grabar el recorrido.');
    }
    var permiso = await Geolocator.checkPermission();
    if (permiso == LocationPermission.denied) {
      permiso = await Geolocator.requestPermission();
    }
    if (permiso == LocationPermission.denied || permiso == LocationPermission.deniedForever) {
      throw ApiException('Sin permiso de ubicación no se puede grabar el recorrido.');
    }
  }

  void _escuchar() {
    grabando = true;
    _ultima = null;
    _gps = Geolocator.getPositionStream(locationSettings: _ajustes()).listen(
      _anotar,
      onError: (Object _) {
        aviso = 'No se está recibiendo el GPS. Revisa que esté activado.';
        notifyListeners();
      },
    );
    _timer = Timer.periodic(_cadaEnvio, (_) => _enviar());
  }

  /// En Android el servicio en primer plano mantiene el GPS con la pantalla apagada.
  LocationSettings _ajustes() {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return const LocationSettings(accuracy: LocationAccuracy.high);
    }
    return AndroidSettings(
      accuracy: LocationAccuracy.high,
      intervalDuration: _cadaGps,
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'Grabando recorrido',
        notificationText: 'LocalBus Conductor está guardando el trayecto.',
        notificationChannelName: 'Grabación de recorridos',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
  }

  void _anotar(Position posicion) {
    _ultima = posicion;
    aviso = null;
    _agregar(posicion, retorno: _retornoPorMarcar);
    _retornoPorMarcar = false;
    notifyListeners();
  }

  void _agregar(Position posicion, {bool retorno = false}) {
    _pendientes.add({
      'latitud': posicion.latitude,
      'longitud': posicion.longitude,
      if (retorno) 'retorno': true,
    });
  }

  /// Marca el punto actual como retorno. Si se marca otra vez, vale el último.
  void marcarRetorno() {
    if (!grabando) return;
    final posicion = _ultima;
    if (posicion == null) {
      _retornoPorMarcar = true; // se marca en cuanto llegue la primera señal
    } else {
      _agregar(posicion, retorno: true);
    }
    retornoMarcado = true;
    notifyListeners();
    _enviar();
  }

  /// Envía lo acumulado. Si ya hay un envío en curso, espera a ese.
  Future<void> _enviar() => _envio ??= _enviarTandas().whenComplete(() => _envio = null);

  Future<void> _enviarTandas() async {
    while (_pendientes.isNotEmpty && _id != null) {
      final cuantos = _pendientes.length < _puntosPorEnvio ? _pendientes.length : _puntosPorEnvio;
      final tanda = _pendientes.sublist(0, cuantos);
      try {
        final datos = await _api!.enviarPuntosRecorrido(_id!, tanda);
        _pendientes.removeRange(0, cuantos);
        km = (datos['km'] as num?)?.toDouble() ?? km;
        puntos = (datos['puntos'] as num?)?.toInt() ?? puntos;
        aviso = null;
        notifyListeners();
      } on ApiException catch (e) {
        if (e.statusCode == 404 || e.statusCode == 409) {
          // Ya no existe o ya terminó en el servidor: no hay dónde enviar
          _soltar();
          aviso = e.mensaje;
        } else if (e.sesionVencida) {
          _detenerGps();
          sesionVencida = true;
          aviso = e.mensaje;
        } else {
          aviso = 'Sin conexión: los puntos se guardan y se envían al volver la señal.';
        }
        notifyListeners();
        return;
      }
    }
  }

  /// Envía lo que falte y termina. Si no se puede enviar, no termina: se puede volver a intentar.
  Future<bool> terminar() async {
    if (ocupada || _id == null) return false;
    ocupada = true;
    _detenerGps();
    notifyListeners();
    try {
      await _enviar();
      if (_id == null || _pendientes.isNotEmpty) {
        if (_pendientes.isNotEmpty) {
          aviso = 'No se pudo terminar: faltan puntos por enviar. Revisa la conexión e intenta de nuevo.';
        }
        return false;
      }
      await _api!.terminarRecorrido(_id!);
      _soltar();
      aviso = null;
      return true;
    } on ApiException catch (e) {
      aviso = e.mensaje;
      return false;
    } finally {
      ocupada = false;
      notifyListeners();
    }
  }

  /// Termina una grabación que quedó abierta en el servidor (p. ej. si la app se cerró).
  Future<void> terminarAbierta(ApiService api, int id) async {
    await api.terminarRecorrido(id);
    if (id == _id) _soltar();
    notifyListeners();
  }

  void _detenerGps() {
    _gps?.cancel();
    _gps = null;
    _timer?.cancel();
    _timer = null;
    _retornoPorMarcar = false;
    grabando = false;
  }

  void _soltar() {
    _detenerGps();
    _pendientes.clear();
    _id = null;
    _api = null;
  }

  /// Al cerrar sesión: se olvida todo lo de este conductor.
  void reiniciar() {
    _soltar();
    km = 0;
    puntos = 0;
    retornoMarcado = false;
    sesionVencida = false;
    aviso = null;
    notifyListeners();
  }
}
