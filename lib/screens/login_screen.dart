import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../models/conductor.dart';
import '../services/api_service.dart';
import '../services/servidor.dart';
import '../services/sesion.dart';
import 'conductor_screen.dart';

/// Pide el host del servidor. Devuelve la URL validada, o null si se cancela.
class _DialogoServidor extends StatefulWidget {
  const _DialogoServidor();

  @override
  State<_DialogoServidor> createState() => _DialogoServidorState();
}

class _DialogoServidorState extends State<_DialogoServidor> {
  final _controller = TextEditingController(text: Servidor.url);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _aceptar() {
    final url = Servidor.normalizar(_controller.text);
    if (url == null) {
      setState(() => _error = 'Escribe una dirección válida');
      return;
    }
    Navigator.pop(context, url);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Host del servidor'),
      content: TextField(
        controller: _controller,
        keyboardType: TextInputType.url,
        autocorrect: false,
        enableSuggestions: false,
        minLines: 1,
        maxLines: 3,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _aceptar(),
        decoration: InputDecoration(
          labelText: 'URL',
          errorText: _error,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          // Solo rellena el campo; falta Guardar
          onPressed: () => setState(() {
            _controller.text = Servidor.predeterminado;
            _error = null;
          }),
          child: const Text('Predeterminado'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: _aceptar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

class LoginScreen extends StatefulWidget {
  /// Aviso para mostrar al llegar (p. ej. "Tu sesión expiró").
  final String? mensaje;

  const LoginScreen({super.key, this.mensaje});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _cedulaController = TextEditingController();
  final _contrasenaController = TextEditingController();
  final _captchaController = TextEditingController();
  final _random = Random();
  String _captchaText = '';
  bool _isLoading = false;
  bool _verContrasena = false;
  String? _errorMessage;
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

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;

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
        _isLoading = false;
        _contrasenaController.clear();
      });
      _generateCaptcha();
    }
  }

  Future<void> _cambiarServidor() async {
    if (_isLoading) return;
    Feedback.forLongPress(context);

    final url = await showDialog<String>(
      context: context,
      builder: (context) => const _DialogoServidor(),
    );
    if (url == null) return;

    String aviso;
    try {
      await Servidor.guardar(url);
      aviso = 'Servidor actualizado';
    } catch (_) {
      aviso = 'No se pudo guardar el servidor';
    }
    if (!mounted) return;
    setState(() => _errorMessage = null);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(aviso)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.bus_alert,
                    size: 80,
                    color: Colors.blue,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'LocalBus Conductor',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: Colors.blue,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Ingresa tu cédula y tu contraseña',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 40),
                  Form(
                    key: _formKey,
                    child: AutofillGroup(
                      child: Column(
                        children: [
                          // CAMPO CÉDULA
                          TextFormField(
                            controller: _cedulaController,
                            decoration: const InputDecoration(
                              labelText: 'Cédula',
                              prefixIcon: Icon(Icons.badge),
                              border: OutlineInputBorder(),
                            ),
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.username],
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Ingresa tu cédula';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          // CAMPO CONTRASEÑA
                          TextFormField(
                            controller: _contrasenaController,
                            obscureText: !_verContrasena,
                            enableSuggestions: false,
                            autocorrect: false,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.password],
                            decoration: InputDecoration(
                              labelText: 'Contraseña',
                              prefixIcon: const Icon(Icons.lock),
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                icon: Icon(_verContrasena ? Icons.visibility_off : Icons.visibility),
                                tooltip: _verContrasena ? 'Ocultar contraseña' : 'Mostrar contraseña',
                                onPressed: () => setState(() => _verContrasena = !_verContrasena),
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Ingresa tu contraseña';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 20),
                          // CAPTCHA
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                        vertical: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: Colors.grey.shade400),
                                      ),
                                      child: Text(
                                        _captchaText,
                                        style: const TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.bold,
                                          letterSpacing: 4,
                                          fontFamily: 'Courier',
                                          color: Colors.blue,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    IconButton(
                                      icon: const Icon(Icons.refresh, color: Colors.blue),
                                      onPressed: _generateCaptcha,
                                      tooltip: 'Generar nuevo CAPTCHA',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _captchaController,
                                  decoration: const InputDecoration(
                                    labelText: 'Ingresa el CAPTCHA',
                                    prefixIcon: Icon(Icons.shield),
                                    border: OutlineInputBorder(),
                                  ),
                                  textCapitalization: TextCapitalization.characters,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) => _isLoading ? null : _login(),
                                  validator: (value) {
                                    if (value == null || value.isEmpty) {
                                      return 'Ingresa el código CAPTCHA';
                                    }
                                    return null;
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_errorMessage != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error, color: Colors.red),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(color: Colors.red),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _login,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Iniciar Sesión',
                              style: TextStyle(
                                fontSize: 16,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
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
                    child: const Padding(
                      // Área de toque más grande que el texto
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'Sistema de Transporte - LocalBus',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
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
}
