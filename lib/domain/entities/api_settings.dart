/// Con qué "backend" trabaja la app.
enum ModoConexion {
  /// facturacion-api real (URL base + sesión JWT).
  api('api', 'Servidor'),

  /// Datos de demostración en memoria, sin backend (se pierden al cerrar).
  demo('demo', 'Demo sin backend');

  const ModoConexion(this.code, this.label);

  final String code;
  final String label;

  static ModoConexion fromCode(String? code) =>
      code == demo.code ? demo : api;
}

/// Conexión configurada por el usuario: modo y URL base.
/// La autenticación va por sesión (token JWT de `POST /auth/login`); la app
/// no usa `X-API-Key`, que queda para integraciones servidor a servidor.
class ApiSettings {
  const ApiSettings({required this.baseUrl, this.modo = ModoConexion.api});

  /// Desde el emulador de Android, `10.0.2.2` es el `localhost` del host.
  static const defaultBaseUrl = 'http://10.0.2.2:8000';

  static const defaults = ApiSettings(baseUrl: defaultBaseUrl);

  final String baseUrl;
  final ModoConexion modo;

  bool get esDemo => modo == ModoConexion.demo;

  /// URL base sin espacios ni `/` final.
  String get normalizedBaseUrl {
    var url = baseUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// Identifica el "servidor" para separar datos locales (historial): en
  /// demo no se mezclan con los de un backend real.
  String get claveServidor => esDemo ? 'demo' : normalizedBaseUrl;

  ApiSettings copyWith({String? baseUrl, ModoConexion? modo}) => ApiSettings(
        baseUrl: baseUrl ?? this.baseUrl,
        modo: modo ?? this.modo,
      );

  @override
  bool operator ==(Object other) =>
      other is ApiSettings && other.baseUrl == baseUrl && other.modo == modo;

  @override
  int get hashCode => Object.hash(baseUrl, modo);
}

/// Valida la URL base; devuelve mensaje de error o null.
String? validarBaseUrl(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) return 'Ingresa la URL de la API';
  final uri = Uri.tryParse(v);
  if (uri == null ||
      !(uri.scheme == 'http' || uri.scheme == 'https') ||
      uri.host.isEmpty) {
    return 'Debe empezar con http:// o https://';
  }
  return null;
}
