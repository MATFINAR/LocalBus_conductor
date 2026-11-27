import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Host del servidor al que se conecta la app. Se puede cambiar desde el login y se
/// recuerda en el teléfono.
class Servidor {
  static const String predeterminado = 'https://vivacious-delight-production-469c5aef.up.railway.app';

  static const _almacen = FlutterSecureStorage();
  static const _clave = 'host_servidor';

  static String _url = predeterminado;

  /// Dirección actual, sin barra al final.
  static String get url => _url;

  /// Lee el host guardado. Si no hay o está dañado se usa el predeterminado.
  static Future<void> cargar() async {
    try {
      _url = normalizar(await _almacen.read(key: _clave) ?? '') ?? predeterminado;
    } catch (_) {
      _url = predeterminado;
    }
  }

  /// Guarda un host ya validado con [normalizar].
  static Future<void> guardar(String url) async {
    if (url == predeterminado) {
      // No se guarda: así una versión nueva de la app puede cambiar el predeterminado
      await _almacen.delete(key: _clave);
    } else {
      await _almacen.write(key: _clave, value: url);
    }
    _url = url;
  }

  /// Completa el https:// si falta y quita las barras del final. Devuelve null si no es válida.
  static String? normalizar(String texto) {
    var url = texto.trim();
    if (url.isEmpty) return null;
    if (!url.contains('://')) url = 'https://$url';
    url = url.replaceFirst(RegExp(r'/+$'), '');

    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.host.contains('%') ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    return url;
  }
}
