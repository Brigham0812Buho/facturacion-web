/// Usuario autenticado (`UsuarioOut` del backend).
class Usuario {
  const Usuario({
    required this.id,
    required this.usuario,
    required this.nombre,
    required this.rol,
  });

  static const rolAdmin = 'ADMIN';
  static const rolVendedor = 'VENDEDOR';
  static const rolIntegracion = 'INTEGRACION';

  final int id;
  final String usuario;
  final String nombre;

  /// ADMIN | VENDEDOR | INTEGRACION (texto, para tolerar roles nuevos).
  final String rol;

  bool get esAdmin => rol.toUpperCase() == rolAdmin;
}

/// Sesión obtenida con `POST /auth/login` (token JWT tipo Bearer).
class Sesion {
  const Sesion({
    required this.token,
    required this.expiraEn,
    required this.usuario,
  });

  final String token;

  /// Momento (UTC) en que vence el token.
  final DateTime expiraEn;
  final Usuario usuario;

  /// Se considera vencida un minuto antes para no enviar tokens al límite.
  bool vencidaEn(DateTime ahora) =>
      !ahora.toUtc().isBefore(expiraEn.subtract(const Duration(minutes: 1)));

  bool get vencida => vencidaEn(DateTime.now());
}
