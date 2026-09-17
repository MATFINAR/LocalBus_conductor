class Conductor {
  final int id;
  final String nombre;
  final String cedula;
  final String ruta;
  final int rutaId;
  final int? busId;
  final String? busPlaca;
  final bool busActivo;

  Conductor({
    required this.id,
    required this.nombre,
    required this.cedula,
    required this.ruta,
    required this.rutaId,
    this.busId,
    this.busPlaca,
    this.busActivo = false,
  });

  factory Conductor.fromJson(Map<String, dynamic> json) {
    final conductor = json['conductor'];
    final bus = json['bus'];
    return Conductor(
      id: conductor['id'],
      nombre: conductor['nombre'],
      cedula: conductor['cedula'],
      ruta: conductor['ruta'],
      rutaId: conductor['ruta_id'],
      busId: bus?['id'],
      busPlaca: bus?['placa'],
      busActivo: bus?['activo'] ?? false,
    );
  }
}