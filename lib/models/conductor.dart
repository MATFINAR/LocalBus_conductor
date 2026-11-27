/// Datos que devuelve POST /api/login_conductor/ cuando el conductor tiene un turno en curso.
class Conductor {
  final String token;
  final int tokenVenceEnHoras;
  final int id;
  final String nombre;
  final String cedula;
  final String empresa;
  final String ruta;
  final int rutaId;
  final int? busId;
  final String? busPlaca;
  final bool busActivo;
  final int? turnoId;
  final DateTime? turnoInicio;
  final DateTime? turnoFin;
  final bool turnoFijo;

  Conductor({
    required this.token,
    required this.tokenVenceEnHoras,
    required this.id,
    required this.nombre,
    required this.cedula,
    required this.empresa,
    required this.ruta,
    required this.rutaId,
    this.busId,
    this.busPlaca,
    this.busActivo = false,
    this.turnoId,
    this.turnoInicio,
    this.turnoFin,
    this.turnoFijo = false,
  });

  factory Conductor.fromJson(Map<String, dynamic> json) {
    final conductor = json['conductor'] as Map<String, dynamic>;
    final bus = json['bus'] as Map<String, dynamic>?;
    final turno = json['turno'] as Map<String, dynamic>?;
    return Conductor(
      token: json['token'] as String,
      tokenVenceEnHoras: (json['token_vence_en_horas'] as num?)?.toInt() ?? 16,
      id: conductor['id'] as int,
      nombre: conductor['nombre'] as String,
      cedula: conductor['cedula'] as String,
      empresa: (conductor['empresa'] as String?) ?? '',
      ruta: conductor['ruta'] as String,
      rutaId: conductor['ruta_id'] as int,
      busId: bus?['id'] as int?,
      busPlaca: bus?['placa'] as String?,
      busActivo: (bus?['activo'] as bool?) ?? false,
      turnoId: turno?['id'] as int?,
      turnoInicio: DateTime.tryParse((turno?['inicio'] as String?) ?? ''),
      turnoFin: DateTime.tryParse((turno?['fin'] as String?) ?? ''),
      turnoFijo: (turno?['fijo'] as bool?) ?? false,
    );
  }
}
