/// Conexión a la API configurada por el usuario: solo la URL base.
/// La autenticación va por sesión (token JWT de `POST /auth/login`); la app
/// no usa `X-API-Key`, que queda para integraciones servidor a servidor.
class ApiSettings {
  const ApiSettings({required this.baseUrl});

  /// Desde el emulador de Android, `10.0.2.2` es el `localhost` del host.
  static const defaultBaseUrl = 'http://10.0.2.2:8000';

  static const defaults = ApiSettings(baseUrl: defaultBaseUrl);

  final String baseUrl;

  /// URL base sin espacios ni `/` final.
  String get normalizedBaseUrl {
    var url = baseUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  @override
  bool operator ==(Object other) =>
      other is ApiSettings && other.baseUrl == baseUrl;

  @override
  int get hashCode => baseUrl.hashCode;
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
