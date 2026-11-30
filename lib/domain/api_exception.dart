/// Error devuelto por la API o por la red, ya normalizado.
///
/// Formatos que llegan del backend:
/// - negocio: `{"detail": {"code": "...", "message": "..."}}`
/// - 404 de FastAPI: `{"detail": "Cliente no encontrado"}`
/// - validación (422): `{"detail": [{"loc": [...], "msg": "...", ...}]}`
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
  });

  /// Código de negocio (p. ej. `INSUFFICIENT_STOCK`) o uno local:
  /// [networkError], [timeout], [validationError], [httpError], [badResponse].
  final String code;

  /// Mensaje del servidor (o local) tal como vino.
  final String message;

  /// HTTP status; null si no hubo respuesta.
  final int? statusCode;

  static const networkError = 'NETWORK_ERROR';
  static const timeout = 'TIMEOUT';
  static const validationError = 'VALIDATION_ERROR';
  static const httpError = 'HTTP_ERROR';
  static const badResponse = 'BAD_RESPONSE';
  static const notFound = 'NOT_FOUND';

  bool get isNotFound => statusCode == 404;

  /// Título legible para mostrar al usuario.
  String get titulo => _titulos[code] ?? _tituloPorStatus(statusCode);

  /// Texto completo para la UI: título + detalle del servidor.
  String get userMessage {
    final t = titulo;
    if (message.isEmpty || message == t) return t;
    return '$t\n$message';
  }

  static String _tituloPorStatus(int? status) => switch (status) {
        400 => 'Solicitud inválida',
        401 => 'No autorizado',
        403 => 'Acceso denegado',
        404 => 'No encontrado',
        409 => 'Conflicto con los datos actuales',
        422 => 'Datos inválidos',
        int s when s >= 500 => 'Error del servidor',
        _ => 'Error inesperado',
      };

  /// La sesión no es válida (token vencido / ausente): hay que volver a entrar.
  bool get requiereLogin => statusCode == 401 && code == 'UNAUTHORIZED';

  static const _titulos = <String, String>{
    'UNAUTHORIZED': 'Sesión no válida o vencida. Vuelve a iniciar sesión.',
    'INVALID_CREDENTIALS': 'Usuario o contraseña incorrectos',
    'FORBIDDEN': 'Solo un administrador puede hacer esto',
    'SUBSCRIPTION_REQUIRED': 'Se requiere una suscripción activa',
    'INVALID_SUNAT_CONFIG': 'Configuración SUNAT incompleta o inválida',
    'INVALID_CERTIFICATE': 'Certificado digital o contraseña inválidos',
    'ALREADY_SENT': 'El comprobante ya fue procesado por SUNAT',
    'INVOICE_NOT_FOUND': 'El comprobante no existe',
    'FILE_NOT_FOUND': 'El archivo no está disponible',
    'INVALID_DOCUMENT': 'Documento de identidad inválido',
    'EMPTY_ITEMS': 'La factura no tiene ítems',
    'INVALID_QUANTITY': 'Cantidad inválida',
    'INVALID_INVOICE_TYPE': 'Tipo de comprobante inválido',
    'CUSTOMER_NOT_FOUND': 'El cliente no existe',
    'PRODUCT_NOT_FOUND': 'El producto no existe',
    'DUPLICATE_CUSTOMER': 'Ya existe un cliente con ese documento',
    'DUPLICATE_PRODUCT': 'Ya existe un producto con ese código',
    'INSUFFICIENT_STOCK': 'Stock insuficiente',
    'PRODUCT_INACTIVE': 'El producto está inactivo',
    'INVALID_CUSTOMER_DOC':
        'Una FACTURA requiere un cliente con RUC. Usa BOLETA para DNI.',
    'CONSTRAINT_VIOLATION': 'La operación viola una restricción de datos',
    'INTERNAL_ERROR': 'Error interno del servidor',
    validationError: 'Datos inválidos',
    networkError: 'No se pudo conectar con la API. Revisa la URL y la red.',
    timeout: 'La API tardó demasiado en responder',
    badResponse: 'Respuesta inesperada de la API',
  };

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}
