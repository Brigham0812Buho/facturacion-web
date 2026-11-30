import '../documento.dart';

class Cliente {
  const Cliente({
    required this.id,
    required this.nombre,
    required this.tipoDocumento,
    this.numeroDocumento,
    this.direccion,
    this.telefono,
    this.email,
  });

  final int id;
  final String nombre;

  /// Código tal como lo envía la API (RUC | DNI). Se guarda como texto para
  /// tolerar tipos nuevos sin romper el parseo.
  final String tipoDocumento;
  final String? numeroDocumento;
  final String? direccion;
  final String? telefono;
  final String? email;

  TipoDocumento? get tipo => TipoDocumento.fromCode(tipoDocumento);

  bool get tieneRuc => tipo == TipoDocumento.ruc;

  String get documentoLabel =>
      '$tipoDocumento ${numeroDocumento ?? 'sin número'}';
}

/// Datos para `POST /clientes`.
class NuevoCliente {
  const NuevoCliente({
    required this.nombre,
    required this.tipoDocumento,
    required this.numeroDocumento,
    this.direccion,
    this.telefono,
    this.email,
  });

  final String nombre;
  final TipoDocumento tipoDocumento;
  final String numeroDocumento;
  final String? direccion;
  final String? telefono;
  final String? email;
}
