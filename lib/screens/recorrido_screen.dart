import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/grabadora.dart';
import '../theme/app_theme.dart';
import '../widgets/caja_con_franja.dart';
import '../widgets/common_widgets.dart';
import '../widgets/guia.dart';
import '../widgets/lb.dart';

/// Grabar un recorrido. No necesita turno ni ruta y los pasajeros no lo ven: la empresa lo carga en el
/// editor de rutas con «Cargar recorrido grabado».
class RecorridoScreen extends StatefulWidget {
  const RecorridoScreen({super.key, required this.token, this.sinTurno = false});

  final String token;

  /// Se llegó desde el login sin turno: la sesión no se guarda, así que no se sale a mitad de una grabación.
  final bool sinTurno;

  @override
  State<RecorridoScreen> createState() => _RecorridoScreenState();
}

class _RecorridoScreenState extends State<RecorridoScreen> {
  late final ApiService _api = ApiService(token: widget.token);
  final Grabadora _grabadora = Grabadora.i;
  final _guia = ClavesGuia();

  /// Grabación que el servidor tiene abierta y esta app no está grabando.
  Map<String, dynamic>? _enServidor;
  bool _consultando = true;
  bool _terminando = false;
  String? _error;
  String? _exito;

  @override
  void initState() {
    super.initState();
    _consultar();
  }

  Future<void> _consultar() async {
    if (_grabadora.abierta) {
      setState(() => _consultando = false);
      return;
    }
    setState(() {
      _consultando = true;
      _error = null;
    });
    try {
      final recorrido = await _grabadora.consultar(_api);
      if (!mounted) return;
      setState(() => _enServidor = recorrido);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _consultando = false);
    }
  }

  Future<void> _iniciar() async {
    setState(() {
      _error = null;
      _exito = null;
    });
    try {
      await _grabadora.iniciar(_api);
      if (mounted) setState(() => _enServidor = null);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo empezar a grabar. Intenta de nuevo.');
    }
  }

  Future<bool> _confirmar() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Terminar grabación'),
        content: const Text('Después no se le pueden agregar más puntos. ¿Quieres terminar?'),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Terminar')),
        ],
      ),
    );
    return si == true;
  }

  Future<void> _terminar() async {
    if (!await _confirmar() || !mounted) return;
    setState(() {
      _terminando = true;
      _error = null;
      _exito = null;
    });
    const listo = 'Recorrido guardado. Tu empresa ya puede cargarlo en el editor de rutas.';
    try {
      if (_grabadora.abierta) {
        if (await _grabadora.terminar() && mounted) setState(() => _exito = listo);
      } else {
        await _grabadora.terminarAbierta(_api, _enServidor!['id'] as int);
        if (mounted) {
          setState(() {
            _enServidor = null;
            _exito = listo;
          });
        }
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _terminando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lb = context.lb;
    return ListenableBuilder(
      listenable: _grabadora,
      builder: (context, _) {
        final bloquear = widget.sinTurno && _grabadora.abierta && !_grabadora.sesionVencida;
        return PopScope(
          canPop: !bloquear,
          onPopInvokedWithResult: (salio, _) {
            if (!salio) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Termina la grabación antes de salir.')),
              );
            }
          },
          child: Scaffold(
            appBar: AppBar(title: const Text('Grabar recorrido')),
            body: SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: BotonGuia(
                      id: 'recorrido',
                      titulo: 'Guía de grabación',
                      lista: !_consultando,
                      pasos: _pasosGuia,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const CabeceraPagina(
                    etiqueta: 'Trazado de rutas',
                    titulo: 'Recorrido del bus',
                    subtitulo: 'Haz el trayecto y la app lo guarda para tu empresa. No necesitas turno y los '
                        'pasajeros no lo ven.',
                  ),
                  const SizedBox(height: 18),
                  if (_exito != null) LbNota(_exito!, color: lb.verde),
                  if (_error != null) LbNota.error(context, _error!),
                  if (_grabadora.aviso != null) LbNota(_grabadora.aviso!, color: lb.amarillo),
                  if (_consultando)
                    const Center(child: CargandoTexto('Consultando…'))
                  else if (_grabadora.abierta)
                    ..._enCurso(lb)
                  else if (_enServidor != null)
                    ..._pendiente(lb)
                  else ...[
                    _guia.marcar(
                      'iniciar',
                      LbBoton(
                        'Iniciar grabación',
                        ancho: true,
                        cargando: _grabadora.ocupada,
                        onPressed: _iniciar,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<PasoGuia> _pasosGuia() => [
        PasoGuia(
          'Empezar',
          'Pulsa al salir y acepta el permiso de ubicación. Puedes apagar la pantalla, pero no cierres la app.',
          _guia['iniciar'],
        ),
        PasoGuia(
          'Cómo va',
          'Distancia y puntos guardados. Sin señal, los puntos quedan por enviar y salen cuando vuelve.',
          _guia['estado'],
        ),
        const PasoGuia(
          'Marcar retorno',
          'Mientras grabas, púlsalo donde el bus da la vuelta. Si lo marcas otra vez, vale el último.',
        ),
        const PasoGuia(
          'Terminar',
          'Al acabar pulsa «Terminar grabación». Haz más de 300 metros para que la empresa pueda usarlo.',
        ),
      ];

  List<Widget> _enCurso(LbColors lb) {
    final grabando = _grabadora.grabando;
    return [
      _guia.marcar('estado', CajaConFranja(
        color: lb.blanco,
        radio: AppTheme.radioVentana,
        borde: Border(
          top: BorderSide(color: grabando ? lb.rojoInterfaz : lb.tinta, width: 4),
          left: BorderSide(color: lb.linea),
          right: BorderSide(color: lb.linea),
          bottom: BorderSide(color: lb.linea),
        ),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              grabando ? 'Grabando…' : 'Grabación detenida',
              style: AppTheme.titulo(size: 24, color: grabando ? lb.rojoInterfaz : lb.tinta),
            ),
            LbDato(etiqueta: 'Distancia', valor: '${_grabadora.km.toStringAsFixed(2)} km'),
            LbDato(etiqueta: 'Puntos guardados', valor: '${_grabadora.puntos}'),
            LbDato(etiqueta: 'Puntos por enviar', valor: '${_grabadora.pendientes}'),
            LbDato(etiqueta: 'Retorno', valor: _grabadora.retornoMarcado ? 'Marcado' : 'Sin marcar'),
          ],
        ),
      )),
      const SizedBox(height: 16),
      if (grabando) ...[
        LbBoton(
          _grabadora.retornoMarcado ? 'Marcar retorno otra vez' : 'Marcar retorno',
          estilo: EstiloBoton.secundario,
          ancho: true,
          onPressed: _grabadora.marcarRetorno,
        ),
        const SizedBox(height: 10),
      ] else if (!_grabadora.sesionVencida) ...[
        LbBoton(
          'Seguir grabando',
          estilo: EstiloBoton.secundario,
          ancho: true,
          onPressed: _grabadora.ocupada ? null : _iniciar,
        ),
        const SizedBox(height: 10),
      ],
      LbBoton(
        'Terminar grabación',
        ancho: true,
        cargando: _terminando,
        onPressed: _grabadora.sesionVencida ? null : _terminar,
      ),
    ];
  }

  List<Widget> _pendiente(LbColors lb) {
    final r = _enServidor!;
    return [
      LbNota('Tienes una grabación sin terminar del ${r['fecha']} a las ${r['hora']}: ${r['km']} km.'),
      LbBoton('Continuar grabación', ancho: true, cargando: _grabadora.ocupada, onPressed: _iniciar),
      const SizedBox(height: 10),
      LbBoton(
        'Terminar grabación',
        estilo: EstiloBoton.secundario,
        ancho: true,
        cargando: _terminando,
        onPressed: _terminar,
      ),
    ];
  }
}
