import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/api_exception.dart';
import '../../domain/entities/api_settings.dart';
import 'error_parser.dart';

/// Cliente HTTP delgado sobre `package:http`:
/// - antepone la URL base y agrega `Authorization: Bearer <token>`
///   (la app nunca manda `X-API-Key`: es solo para integraciones),
/// - codifica/decodifica JSON (UTF-8),
/// - convierte cualquier fallo en [ApiException].
class ApiClient {
  ApiClient({
    required http.Client httpClient,
    required ApiSettings settings,
    String? token,
    this.onUnauthorized,
    this.timeout = const Duration(seconds: 20),
  })  : _http = httpClient,
        _settings = settings,
        _token = token;

  final http.Client _http;
  final ApiSettings _settings;
  final String? _token;
  final Duration timeout;

  /// Se llama cuando una petición autenticada con token recibe 401
  /// (token vencido o usuario desactivado).
  final void Function()? onUnauthorized;

  ApiSettings get settings => _settings;

  Uri uri(String path) {
    final p = path.startsWith('/') ? path : '/$path';
    return Uri.parse('${_settings.normalizedBaseUrl}$p');
  }

  bool get _tieneToken => _token != null && _token.isNotEmpty;

  Map<String, String> _headers({
    required bool auth,
    bool json = false,
    String accept = 'application/json',
  }) =>
      {
        'Accept': accept,
        if (json) 'Content-Type': 'application/json; charset=utf-8',
        if (auth && _tieneToken) 'Authorization': 'Bearer $_token',
      };

  Future<Object?> get(String path, {bool auth = true}) => _json(
        () => _http.get(uri(path), headers: _headers(auth: auth)),
        auth: auth,
      );

  Future<Object?> post(String path, {Object? body, bool auth = true}) => _json(
        () => _http.post(
          uri(path),
          headers: _headers(auth: auth, json: true),
          body: body == null ? null : jsonEncode(body),
        ),
        auth: auth,
      );

  Future<Object?> put(String path, {Object? body}) => _json(
        () => _http.put(
          uri(path),
          headers: _headers(auth: true, json: true),
          body: body == null ? null : jsonEncode(body),
        ),
        auth: true,
      );

  Future<Object?> delete(String path) => _json(
        () => _http.delete(uri(path), headers: _headers(auth: true)),
        auth: true,
      );

  /// GET de un archivo de texto (p. ej. el XML firmado).
  Future<String> getText(String path) async {
    final response = await _send(
      () => _http.get(uri(path), headers: _headers(auth: true, accept: '*/*')),
      auth: true,
    );
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  /// GET de JSON que además devuelve los headers de la respuesta (con
  /// nombres en minúscula), p. ej. `x-catalogo-origen` de GET /productos.
  Future<({Object? cuerpo, Map<String, String> headers})> getConHeaders(
    String path,
  ) async {
    final response = await _send(
      () => _http.get(uri(path), headers: _headers(auth: true)),
      auth: true,
    );
    return (
      cuerpo: _decodificar(response),
      headers: {
        for (final e in response.headers.entries) e.key.toLowerCase(): e.value,
      },
    );
  }

  Future<Object?> _json(
    Future<http.Response> Function() request, {
    required bool auth,
  }) async =>
      _decodificar(await _send(request, auth: auth));

  Object? _decodificar(http.Response response) {
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (text.trim().isEmpty) return null; // p. ej. 204 No Content
    try {
      return jsonDecode(text);
    } on FormatException {
      throw ApiException(
        code: ApiException.badResponse,
        message: 'La respuesta no es JSON válido',
        statusCode: response.statusCode,
      );
    }
  }

  /// Ejecuta la petición y devuelve la respuesta 2xx; si no, lanza.
  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    required bool auth,
  }) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        code: ApiException.timeout,
        message: 'Sin respuesta del servidor',
      );
    } on ArgumentError catch (e) {
      throw ApiException(
        code: ApiException.networkError,
        message: 'URL inválida: ${e.message}',
      );
    } on FormatException catch (e) {
      throw ApiException(
        code: ApiException.networkError,
        message: 'URL inválida: ${e.message}',
      );
    } on http.ClientException catch (e) {
      throw ApiException(code: ApiException.networkError, message: e.message);
    } on Exception catch (e) {
      // SocketException, HandshakeException, etc. (dart:io no se importa para
      // mantener la capa testeable y multiplataforma).
      throw ApiException(code: ApiException.networkError, message: '$e');
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }

    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    Object? decoded;
    try {
      decoded = text.trim().isEmpty ? null : jsonDecode(text);
    } on FormatException {
      decoded = null;
    }
    final error = parseApiError(response.statusCode, decoded, rawBody: text);
    if (auth && _tieneToken && error.requiereLogin) onUnauthorized?.call();
    throw error;
  }

  void close() => _http.close();
}

/// Helpers de casteo para respuestas JSON.
Map<String, Object?> asJsonMap(Object? value) {
  if (value is Map) return value.cast<String, Object?>();
  throw const ApiException(
    code: ApiException.badResponse,
    message: 'Se esperaba un objeto JSON',
  );
}

List<Object?> asJsonList(Object? value) {
  if (value is List) return value.cast<Object?>();
  throw const ApiException(
    code: ApiException.badResponse,
    message: 'Se esperaba una lista JSON',
  );
}
