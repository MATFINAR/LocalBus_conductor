import 'package:flutter/material.dart';

import '../services/servidor.dart';
import '../theme/app_theme.dart';
import 'lb.dart';

/// Ventana para cambiar el host, con el aspecto de la app monitor.
/// Devuelve la URL validada, o null si se cancela.
Future<String?> mostrarDialogoServidor(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (_) => const _DialogoServidor(),
  );
}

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
      setState(() => _error = 'Escribe una dirección válida.');
      return;
    }
    Navigator.pop(context, url);
  }

  @override
  Widget build(BuildContext context) {
    final lb = context.lb;
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radioVentana),
        side: BorderSide(color: lb.linea),
      ),
      title: Text('Servidor', style: Theme.of(context).textTheme.titleLarge),
      content: SingleChildScrollView(
        child: LbCampo(
          etiqueta: 'Dirección del servidor',
          controller: _controller,
          teclado: TextInputType.url,
          accion: TextInputAction.done,
          lineas: 2,
          estado: _error == null ? EstadoCampo.ninguno : EstadoCampo.mal,
          mensaje: _error,
          onSubmitted: (_) => _aceptar(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
      ),
      actions: [
        TextButton(
          // Solo rellena el campo; falta Guardar
          onPressed: () => setState(() {
            _controller.text = Servidor.predeterminado;
            _error = null;
          }),
          style: TextButton.styleFrom(foregroundColor: lb.grisTexto),
          child: const Text('Predeterminado'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _aceptar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
