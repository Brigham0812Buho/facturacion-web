/// Configuración de facturación electrónica (`ConfiguracionSunatOut`).
/// La clave SOL y la contraseña del certificado nunca llegan a la app.
enum ModoSunat {
  simulacion(
    'simulacion',
    'Simulación',
    'Genera y firma el XML, pero no envía nada a SUNAT. '
        'Sirve para probar sin credenciales.',
  ),
  beta(
    'beta',
    'Beta',
    'Envía al entorno de pruebas de SUNAT. Sin credenciales usa '
        'MODDATOS y un certificado de prueba.',
  ),
  produccion(
    'produccion',
    'Producción',
    'Envío real a SUNAT. Exige RUC, razón social, dirección, ubigeo, '
        'usuario y clave SOL y un certificado digital .pfx válido.',
  );

  const ModoSunat(this.code, this.label, this.descripcion);

  final String code;
  final String label;

  /// Explicación para el usuario.
  final String descripcion;

  static ModoSunat? fromCode(String? code) {
    for (final m in values) {
      if (m.code == code?.toLowerCase()) return m;
    }
    return null;
  }
}

class EmisorSunat {
  const EmisorSunat({
    required this.ruc,
    required this.razonSocial,
    required this.nombreComercial,
    required this.direccion,
    required this.ubigeo,
    required this.codEstablecimiento,
  });

  final String ruc;
  final String razonSocial;
  final String nombreComercial;
  final String direccion;
  final String ubigeo;
  final String codEstablecimiento;
}

class CertificadoSunat {
  const CertificadoSunat({
    required this.configurado,
    required this.autofirmado,
    this.sujeto,
    this.vence,
  });

  final bool configurado;
  final bool autofirmado;
  final String? sujeto;
  final DateTime? vence;
}

class SuscripcionSunat {
  const SuscripcionSunat({
    required this.activa,
    required this.plan,
    this.mensaje,
  });

  final bool activa;
  final String plan;
  final String? mensaje;
}

class ConfiguracionSunat {
  const ConfiguracionSunat({
    required this.modoRaw,
    required this.enviaASunat,
    required this.origen,
    required this.emisor,
    required this.claveSolConfigurada,
    required this.certificado,
    required this.suscripcion,
    this.endpoint,
    this.usuarioSol,
    this.advertencias = const [],
    this.actualizadoEn,
    this.actualizadoPor,
  });

  final String modoRaw;
  final bool enviaASunat;
  final String? endpoint;

  /// `base_de_datos` | `env`.
  final String origen;
  final EmisorSunat emisor;
  final String? usuarioSol;
  final bool claveSolConfigurada;
  final CertificadoSunat certificado;
  final SuscripcionSunat suscripcion;
  final List<String> advertencias;
  final DateTime? actualizadoEn;
  final String? actualizadoPor;

  ModoSunat? get modo => ModoSunat.fromCode(modoRaw);
}

/// Datos para `PUT /sunat/configuracion` (solo ADMIN).
class ConfiguracionSunatInput {
  const ConfiguracionSunatInput({
    required this.modo,
    required this.ruc,
    required this.razonSocial,
    required this.direccion,
    required this.ubigeo,
    this.nombreComercial,
    this.codEstablecimiento,
    this.usuarioSol,
    this.claveSol,
  });

  final ModoSunat modo;
  final String ruc;
  final String razonSocial;
  final String? nombreComercial;
  final String direccion;

  /// Código INEI de 6 dígitos (p. ej. 080101 = Cusco).
  final String ubigeo;

  /// 4 dígitos (0000 = establecimiento principal).
  final String? codEstablecimiento;
  final String? usuarioSol;

  /// null = conservar la actual; '' = borrarla; texto = reemplazarla.
  final String? claveSol;
}
