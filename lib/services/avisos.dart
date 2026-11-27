import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:workmanager/workmanager.dart';

import 'api_service.dart';
import 'servidor.dart';
import 'sesion.dart';

/// Lo que Android ejecuta de vez en cuando con la app cerrada. Corre aparte de la app, por eso vuelve a
/// cargar el servidor y la sesión.
@pragma('vm:entry-point')
void tareaDeMensajes() {
  Workmanager().executeTask((tarea, datos) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    await Servidor.cargar();
    await Avisos.i.revisar();
    return true;
  });
}

/// Notificaciones de los mensajes de la empresa, sin Firebase: la app pregunta al servidor. Con la app viva,
/// cada 20 s (lo llama el panel); cerrada, cada 15 min o cuando Android lo permita.
class Avisos {
  Avisos._();

  static final Avisos i = Avisos._();

  static const _tarea = 'localbus_conductor_mensajes';
  static const _claveCursor = 'avisos_cursor';
  static const _idNotificacion = 1001;
  static const _almacen = FlutterSecureStorage();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  /// Cambia cada vez que se toca la notificación: el panel abre el chat.
  final ValueNotifier<int> tocada = ValueNotifier(0);

  /// El chat está a la vista: no se avisa de lo que ya se está leyendo.
  bool chatVisible = false;

  bool _listo = false;
  bool _aperturaRevisada = false;
  Future<void>? _enCurso;

  bool get _enAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _preparar() async {
    if (_listo || !_enAndroid) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('@drawable/ic_notificacion')),
        onDidReceiveNotificationResponse: (_) => tocada.value++,
      );
      _listo = true;
    } catch (e) {
      debugPrint('Sin notificaciones del sistema: $e');
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Al entrar al panel: pide el permiso y programa la revisión con la app cerrada.
  Future<void> activar() async {
    await _preparar();
    if (!_listo) return;
    try {
      await _android?.requestNotificationsPermission();
      await Workmanager().initialize(tareaDeMensajes);
      await Workmanager().registerPeriodicTask(
        _tarea,
        'mensajes',
        frequency: const Duration(minutes: 15), // el mínimo que permite Android
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
      // La app se abrió tocando una notificación
      if (!_aperturaRevisada) {
        _aperturaRevisada = true;
        final origen = await _plugin.getNotificationAppLaunchDetails();
        if (origen?.didNotificationLaunchApp ?? false) tocada.value++;
      }
    } catch (e) {
      debugPrint('Sin avisos de mensajes: $e');
    }
    await revisar();
  }

  /// Busca mensajes nuevos de la empresa. Nunca hay dos revisiones a la vez.
  Future<void> revisar() => _enCurso ??= _revisar().whenComplete(() => _enCurso = null);

  Future<void> _revisar() async {
    if (chatVisible) return;
    try {
      await _preparar();
      // Sin permiso no se avanza: los mensajes se avisan cuando lo dé
      if (!_listo || !(await _android?.areNotificationsEnabled() ?? false)) return;

      final conductor = await Sesion.cargar();
      if (conductor == null) return;

      // El cursor es de este servidor y este conductor
      final dueno = '${Servidor.url}|${conductor.id}|';
      final guardado = await _almacen.read(key: _claveCursor) ?? '';
      final cursor = guardado.startsWith(dueno) ? int.tryParse(guardado.substring(dueno.length)) ?? 0 : 0;

      final datos = await ApiService(token: conductor.token).mensajes(desde: cursor);
      final mensajes = (datos['mensajes'] as List? ?? []).cast<Map<String, dynamic>>();
      if (mensajes.isEmpty) return;

      final nuevos = mensajes
          .where((m) => m['de_empresa'] == true && m['leido'] != true && (m['id'] as int) > cursor)
          .toList();
      if (nuevos.isNotEmpty && !chatVisible) {
        final empresa = (datos['empresa'] as String?) ?? 'tu empresa';
        await _mostrar(
          nuevos.length == 1 ? 'Mensaje de $empresa' : '${nuevos.length} mensajes nuevos de $empresa',
          '${nuevos.last['texto']}',
        );
      }
      final ultimo = mensajes.map((m) => m['id'] as int).reduce((a, b) => a > b ? a : b);
      await _almacen.write(key: _claveCursor, value: '$dueno$ultimo');
    } catch (e) {
      // Sin conexión o sesión vencida: se intenta en la próxima vuelta
      debugPrint('No se pudo revisar los mensajes: $e');
    }
  }

  Future<void> _mostrar(String titulo, String texto) => _plugin.show(
        id: _idNotificacion,
        title: titulo,
        body: texto,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'mensajes',
            'Mensajes de la empresa',
            channelDescription: 'Avisos cuando tu empresa te escribe',
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(texto),
          ),
        ),
      );

  /// Quita la notificación (al abrir el chat).
  Future<void> limpiar() async {
    if (!_listo) return;
    try {
      await _plugin.cancel(id: _idNotificacion);
    } catch (_) {}
  }

  /// Al cerrar sesión: no más avisos de este conductor.
  Future<void> detener() async {
    if (!_enAndroid) return;
    await limpiar();
    try {
      await Workmanager().initialize(tareaDeMensajes);
      await Workmanager().cancelByUniqueName(_tarea);
      await _almacen.delete(key: _claveCursor);
    } catch (e) {
      debugPrint('No se pudo detener los avisos: $e');
    }
  }
}
