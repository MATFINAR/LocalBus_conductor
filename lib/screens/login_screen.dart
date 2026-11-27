import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../models/conductor.dart';
import '../services/api_service.dart';
import '../services/grabadora.dart';
import '../services/servidor.dart';
import '../services/sesion.dart';
import '../theme/app_theme.dart';
import '../widgets/caja_con_franja.dart';
import '../widgets/guia.dart';
import '../widgets/lb.dart';
import '../widgets/servidor_dialog.dart';
import 'chat_screen.dart';
import 'conductor_screen.dart';
import 'recorrido_screen.dart';

class LoginScreen extends StatefulWidget {
  /// Aviso para mostrar al llegar (p. ej. "Tu sesión expiró").
  final String? mensaje;

  const LoginScreen({super.key, this.mensaje});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _cedulaController = TextEditingController();
  final _contrasenaController = TextEditingController();
  final _captchaController = TextEditingController();
  final _random = Random();
  final _guia = ClavesGuia();
  String _captchaText = '';
  bool _isLoading = false;
  String? _errorMessage;
  String? _errorCedula;
  String? _errorContrasena;
  String? _errorCaptcha;
  // Token del login sin turno: sirve para grabar recorridos y para el chat
  String? _tokenSinTurno;
  final ApiService _apiService = ApiService();

  @override
  void initState() {
    super.initState();
    _errorMessage = widget.mensaje;
    _generateCaptcha();
  }

  @override
  void dispose() {
    _cedulaController.dispose();
    _contrasenaController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  void _generateCaptcha() {
    // 6 caracteres sin los que se confunden (0/O, 1/I)
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final result = List.generate(6, (_) => chars[_random.nextInt(chars.length)]).join();
    setState(() {
      _captchaText = result;
      _captchaController.clear();
    });
  }

  /// Marca los campos vacíos. Devuelve true si están todos.
  bool _validar() {
    setState(() {
      _errorCedula = _cedulaController.text.trim().isEmpty ? 'Ingresa tu cédula' : null;
      _errorContrasena = _contrasenaController.text.isEmpty ? 'Ingresa tu contraseña' : null;
      _errorCaptcha = _captchaController.text.isEmpty ? 'Ingresa el código CAPTCHA' : null;
    });
    return _errorCedula == null && _errorContrasena == null && _errorCaptcha == null;
  }

  Future<void> _login() async {
    if (_isLoading || !_validar()) return;

    // Verificar CAPTCHA
    if (_captchaController.text.trim().toUpperCase() != _captchaText) {
      setState(() {
        _errorMessage = 'El CAPTCHA es incorrecto';
      });
      _generateCaptcha();
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _tokenSinTurno = null;
    });

    try {
      final datos = await _apiService.login(
        _cedulaController.text.trim(),
        _contrasenaController.text,
      );
      final conductor = Conductor.fromJson(datos);
      await Sesion.guardar(datos);

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => ConductorScreen(conductor: conductor),
        ),
      );
    } catch (e) {
      // ApiException ya trae el mensaje del servidor: datos incorrectos, cuenta inhabilitada,
      // sin turno (con el próximo), ruta en pausa o demasiados intentos
      if (!mounted) return;
      setState(() {
        _errorMessage = e is ApiException ? e.mensaje : 'No se pudo iniciar sesión. Intenta de nuevo.';
        _tokenSinTurno = e is ApiException && e.statusCode == 409 ? e.token : null;
        _isLoading = false;
        _contrasenaController.clear();
      });
      _generateCaptcha();
    }
  }

  Future<void> _grabarSinTurno() async {
    // Puede ser otro conductor: no se hereda nada de una grabación anterior
    Grabadora.i.reiniciar();
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RecorridoScreen(token: _tokenSinTurno!, sinTurno: true)),
    );
  }

  Future<void> _cambiarServidor() async {
    if (_isLoading) return;
    Feedback.forLongPress(context);

    final url = await mostrarDialogoServidor(context);
    if (url == null) return;

    String aviso;
    try {
      await Servidor.guardar(url);
      aviso = 'Servidor actualizado';
    } catch (_) {
      aviso = 'No se pudo guardar el servidor';
    }
    if (!mounted) return;
    setState(() {
      _errorMessage = null;
      _tokenSinTurno = null; // era del servidor anterior
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(aviso)));
  }

  /// Campo con el aspecto de la app monitor; el aviso de error se borra al escribir.
  Widget _campo({
    required String etiqueta,
    required TextEditingController controller,
    required String? error,
    required VoidCallback alEscribir,
    bool contrasena = false,
    TextInputType? teclado,
    TextInputAction accion = TextInputAction.next,
    Iterable<String>? autofill,
    TextCapitalization mayusculas = TextCapitalization.none,
    ValueChanged<String>? onSubmitted,
  }) {
    return LbCampo(
      etiqueta: etiqueta,
      controller: controller,
      contrasena: contrasena,
      teclado: teclado,
      accion: accion,
      autofill: autofill,
      mayusculas: mayusculas,
      onSubmitted: onSubmitted,
      estado: error == null ? EstadoCampo.ninguno : EstadoCampo.mal,
      mensaje: error,
      onChanged: (_) {
        if (error != null) setState(alEscribir);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final lb = context.lb;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: BotonGuia(id: 'login', titulo: 'Guía de ingreso', pasos: _pasosGuia),
                  ),
                  const SizedBox(height: 8),
                  _tarjeta(lb),
                  const SizedBox(height: 8),
                  // Mantener oprimido 15 segundos permite cambiar el host del servidor
                  RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    gestures: {
                      LongPressGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                        () => LongPressGestureRecognizer(duration: const Duration(seconds: 15)),
                        (reconocedor) => reconocedor.onLongPress = _cambiarServidor,
                      ),
                    },
                    child: Padding(
                      // Área de toque más grande que el texto
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'Sistema de Transporte - LocalBus',
                        style: TextStyle(fontSize: 12.8, color: lb.grisTexto),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// La misma tarjeta de acceso de la app monitor: logo sobre negro, título y formulario.
  Widget _tarjeta(LbColors lb) {
    return CajaConFranja(
      color: lb.blanco,
      radio: AppTheme.radioVentana,
      borde: Border(
        top: BorderSide(color: lb.tinta, width: 4),
        left: BorderSide(color: lb.linea),
        right: BorderSide(color: lb.linea),
        bottom: BorderSide(color: lb.linea),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: lb.linea))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    height: 110,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF080707), // el logo tiene partes blancas: siempre sobre negro
                      borderRadius: BorderRadius.circular(AppTheme.radio),
                    ),
                    child: Image.asset('assets/img/LocalBus-Logo.png', semanticLabel: 'LocalBus'),
                  ),
                ),
                const SizedBox(height: 16),
                Semantics(
                  header: true,
                  child: Text('LocalBus Conductor', style: AppTheme.titulo(size: 27, color: lb.tinta)),
                ),
                const SizedBox(height: 4),
                Text(
                  'Ingresa tu cédula y tu contraseña.',
                  style: TextStyle(fontSize: 15.2, height: 1.4, color: lb.grisTexto),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 26),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_errorMessage != null)
                    LbNota.error(context, _errorMessage!, margen: const EdgeInsets.only(bottom: 18)),
                  if (_tokenSinTurno != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: LbBoton(
                        'Mensajes con la empresa',
                        estilo: EstiloBoton.secundario,
                        ancho: true,
                        onPressed: _isLoading
                            ? null
                            : () => Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => ChatScreen(token: _tokenSinTurno!)),
                                ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: LbBoton(
                        'Grabar recorrido sin turno',
                        estilo: EstiloBoton.secundario,
                        ancho: true,
                        onPressed: _isLoading ? null : _grabarSinTurno,
                      ),
                    ),
                  ],
                  _guia.marcar('cedula', _campo(
                    etiqueta: 'Cédula',
                    controller: _cedulaController,
                    error: _errorCedula,
                    alEscribir: () => _errorCedula = null,
                    teclado: TextInputType.number,
                    autofill: const [AutofillHints.username],
                  )),
                  _guia.marcar('contrasena', _campo(
                    etiqueta: 'Contraseña',
                    controller: _contrasenaController,
                    error: _errorContrasena,
                    alEscribir: () => _errorContrasena = null,
                    contrasena: true,
                    autofill: const [AutofillHints.password],
                  )),
                  _guia.marcar('captcha', _captcha(lb)),
                  _campo(
                    etiqueta: 'Código CAPTCHA',
                    controller: _captchaController,
                    error: _errorCaptcha,
                    alEscribir: () => _errorCaptcha = null,
                    mayusculas: TextCapitalization.characters,
                    accion: TextInputAction.done,
                    onSubmitted: (_) => _login(),
                  ),
                  const SizedBox(height: 4),
                  _guia.marcar(
                    'entrar',
                    LbBoton('Iniciar sesión', ancho: true, cargando: _isLoading, onPressed: _login),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<PasoGuia> _pasosGuia() => [
        PasoGuia('Tu cédula', 'Escribe tu número de cédula, sin puntos.', _guia['cedula']),
        PasoGuia('Contraseña', 'La que te dio tu empresa. Si no la recuerdas, pídele una nueva.', _guia['contrasena']),
        PasoGuia('Código', 'Copia estas letras en «Código CAPTCHA». Con la flecha pides otras.', _guia['captcha']),
        PasoGuia(
          'Entrar',
          'Pulsa para ingresar. Si no tienes turno, igual podrás grabar recorridos y escribir a tu empresa.',
          _guia['entrar'],
        ),
      ];

  Widget _captcha(LbColors lb) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      color: lb.concreto,
      child: Row(
        children: [
          Expanded(
            child: Text(
              _captchaText,
              textAlign: TextAlign.center,
              style: AppTheme.titulo(size: 30, color: lb.tinta).copyWith(letterSpacing: 8),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _generateCaptcha,
            tooltip: 'Generar nuevo CAPTCHA',
          ),
        ],
      ),
    );
  }
}
