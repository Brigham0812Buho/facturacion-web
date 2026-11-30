import '../../domain/api_exception.dart';

/// Normaliza el cuerpo de error de la API a [ApiException].
///
/// - `{"detail": {"code": "X", "message": "..."}}` → code X.
/// - `{"detail": "texto"}` → código derivado del status (404 → NOT_FOUND).
/// - `{"detail": [{"loc": [...], "msg": "..."}]}` → VALIDATION_ERROR con los
///   mensajes de cada campo.
ApiException parseApiError(int statusCode, Object? body, {String? rawBody}) {
  final detail = body is Map ? body['detail'] : null;

  if (detail is Map) {
    final code = detail['code'];
    final message = detail['message'];
    return ApiException(
      code: code is String && code.isNotEmpty ? code : _codePorStatus(statusCode),
      message: message is String ? message : '',
      statusCode: statusCode,
    );
  }

  if (detail is String) {
    return ApiException(
      code: _codePorStatus(statusCode),
      message: detail,
      statusCode: statusCode,
    );
  }

  if (detail is List) {
    final mensajes = [
      for (final e in detail) _mensajeValidacion(e),
    ].where((m) => m.isNotEmpty).toList();
    return ApiException(
      code: ApiException.validationError,
      message: mensajes.join('\n'),
      statusCode: statusCode,
    );
  }

  final raw = (rawBody ?? '').trim();
  return ApiException(
    code: _codePorStatus(statusCode),
    message: raw.length > 300 ? '${raw.substring(0, 300)}…' : raw,
    statusCode: statusCode,
  );
}

String _codePorStatus(int status) => switch (status) {
      401 => 'UNAUTHORIZED',
      404 => ApiException.notFound,
      422 => ApiException.validationError,
      >= 500 => 'INTERNAL_ERROR',
      _ => ApiException.httpError,
    };

/// `{"loc": ["body", "items", 0, "cantidad"], "msg": "..."}` → `items[0].cantidad: ...`
String _mensajeValidacion(Object? error) {
  if (error is! Map) return error?.toString() ?? '';
  final msg = error['msg']?.toString() ?? '';
  final loc = error['loc'];
  if (loc is! List) return msg;
  final buffer = StringBuffer();
  for (final part in loc) {
    if (part == 'body' || part == 'query' || part == 'path') continue;
    if (part is int) {
      buffer.write('[$part]');
    } else {
      if (buffer.isNotEmpty) buffer.write('.');
      buffer.write(part);
    }
  }
  final campo = buffer.toString();
  return campo.isEmpty ? msg : '$campo: $msg';
}
