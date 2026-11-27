import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/avisos.dart';
import '../theme/app_theme.dart';
import '../widgets/guia.dart';
import '../widgets/lb.dart';

/// Chat del conductor con su empresa (ver core/mensajes.py en el proyecto Django). No necesita turno.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.token});

  final String token;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  /// La misma frecuencia con la que consulta la web de la empresa.
  static const _cada = Duration(seconds: 8);
  static const _maxTexto = 1000;

  late final ApiService _api = ApiService(token: widget.token);
  final _texto = TextEditingController();
  final _guia = ClavesGuia();

  /// Por id, para no repetir el que se acaba de enviar cuando vuelve en la consulta.
  final Map<int, Map<String, dynamic>> _mensajes = {};

  /// Último id recibido en una consulta. El enviado no lo mueve: se podría saltar uno de la empresa.
  int _ultimoId = 0;
  Timer? _timer;
  bool _consultando = false;
  bool _cargado = false;
  bool _enviando = false;
  bool _sesionVencida = false;
  String _empresa = '';
  String? _errorConsulta;
  String? _errorEnvio;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _empezar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Avisos.i.chatVisible = false;
    _timer?.cancel();
    _texto.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // En segundo plano no se consulta: así no quedan como leídos mensajes que nadie vio
    if (state == AppLifecycleState.resumed) {
      _empezar();
    } else {
      Avisos.i.chatVisible = false;
      _timer?.cancel();
    }
  }

  void _empezar() {
    Avisos.i.chatVisible = true;
    Avisos.i.limpiar();
    _timer?.cancel();
    if (_sesionVencida) return;
    _timer = Timer.periodic(_cada, (_) => _consultar());
    _consultar();
  }

  Future<void> _consultar() async {
    if (_consultando) return;
    _consultando = true;
    try {
      final datos = await _api.mensajes(desde: _ultimoId);
      if (!mounted) return;
      setState(() {
        for (final m in (datos['mensajes'] as List? ?? []).cast<Map<String, dynamic>>()) {
          final id = m['id'] as int;
          _mensajes[id] = m;
          if (id > _ultimoId) _ultimoId = id;
        }
        _empresa = (datos['empresa'] as String?) ?? _empresa;
        _cargado = true;
        _errorConsulta = null;
      });
      if (((datos['sin_leer'] as num?) ?? 0) > 0) await _api.marcarMensajesLeidos();
    } on ApiException catch (e) {
      if (mounted) setState(() => _fallo(e, (mensaje) => _errorConsulta = mensaje));
    } finally {
      _consultando = false;
    }
  }

  void _fallo(ApiException e, void Function(String) anotar) {
    if (e.sesionVencida) {
      _sesionVencida = true;
      _timer?.cancel();
    }
    anotar(e.mensaje);
  }

  Future<void> _enviar() async {
    final texto = _texto.text.trim();
    if (texto.isEmpty || _enviando || _sesionVencida) return;
    setState(() {
      _enviando = true;
      _errorEnvio = null;
    });
    try {
      final datos = await _api.enviarMensaje(texto);
      if (!mounted) return;
      final mensaje = datos['mensaje'] as Map<String, dynamic>;
      setState(() {
        _mensajes[mensaje['id'] as int] = mensaje;
        // Si se siguió escribiendo mientras se enviaba, no se borra
        if (_texto.text.trim() == texto) _texto.clear();
      });
    } on ApiException catch (e) {
      // El texto se queda en el campo para reintentar
      if (mounted) setState(() => _fallo(e, (mensaje) => _errorEnvio = mensaje));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lb = context.lb;
    final error = _errorEnvio ?? _errorConsulta;
    return Scaffold(
      appBar: AppBar(
        title: Text(_empresa.isEmpty ? 'Mensajes' : _empresa),
        actions: [
          BotonGuia(id: 'chat', titulo: 'Guía de mensajes', compacto: true, lista: _cargado, pasos: _pasosGuia),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(child: _lista(lb)),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: LbNota.error(context, error, margen: const EdgeInsets.only(bottom: 8)),
              ),
            _guia.marcar('redactar', _redactar(lb)),
          ],
        ),
      ),
    );
  }

  List<PasoGuia> _pasosGuia() => [
        const PasoGuia(
          'Tu conversación',
          'Aquí hablas con tu empresa. Si un mensaje fue para varios conductores, dice a qué grupo iba y '
              'tu respuesta solo la ve la empresa.',
        ),
        PasoGuia('Escribir', 'Escribe y pulsa enviar. No uses el teléfono mientras conduces.', _guia['redactar']),
      ];

  Widget _lista(LbColors lb) {
    if (!_cargado && _mensajes.isEmpty) {
      return _errorConsulta == null ? const Center(child: Aro(size: 28)) : const SizedBox.shrink();
    }
    if (_mensajes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Todavía no hay mensajes. Escribe a tu empresa cuando lo necesites.',
            textAlign: TextAlign.center,
            style: TextStyle(color: lb.grisTexto),
          ),
        ),
      );
    }
    final ids = _mensajes.keys.toList()..sort();
    return ListView.builder(
      // Empieza abajo, en lo más reciente
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      itemCount: ids.length,
      itemBuilder: (context, i) {
        final posicion = ids.length - 1 - i;
        final mensaje = _mensajes[ids[posicion]]!;
        final nuevoDia = posicion == 0 || _mensajes[ids[posicion - 1]]!['fecha'] != mensaje['fecha'];
        return Column(
          children: [
            if (nuevoDia)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  '${mensaje['fecha']}',
                  style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w700, color: lb.grisTexto),
                ),
              ),
            _burbuja(lb, mensaje),
          ],
        );
      },
    );
  }

  Widget _burbuja(LbColors lb, Map<String, dynamic> m) {
    final deEmpresa = m['de_empresa'] == true;
    final grupo = (m['grupo'] as String?) ?? '';
    return Align(
      alignment: deEmpresa ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: deEmpresa ? lb.concreto : lb.azulClaro,
          borderRadius: BorderRadius.circular(AppTheme.radioVentana),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Mensaje enviado a un grupo: se responde en privado
            if (grupo.isNotEmpty)
              Text(
                'Para: $grupo',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: lb.azul),
              ),
            Text('${m['texto']}', style: TextStyle(fontSize: 15.5, height: 1.4, color: lb.tinta)),
            const SizedBox(height: 2),
            Text(
              !deEmpresa && m['leido'] == true ? '${m['hora']} · Leído' : '${m['hora']}',
              style: TextStyle(fontSize: 12, color: lb.grisTexto),
            ),
          ],
        ),
      ),
    );
  }

  Widget _redactar(LbColors lb) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: lb.linea))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _texto,
              enabled: !_sesionVencida,
              minLines: 1,
              maxLines: 4,
              maxLength: _maxTexto,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Escribe un mensaje', counterText: ''),
            ),
          ),
          const SizedBox(width: 8),
          _enviando
              ? const Padding(padding: EdgeInsets.all(14), child: Aro(size: 20))
              : IconButton(
                  icon: const Icon(Icons.send),
                  tooltip: 'Enviar',
                  onPressed: _sesionVencida ? null : _enviar,
                ),
        ],
      ),
    );
  }
}
