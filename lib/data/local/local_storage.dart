import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/api_settings.dart';
import '../../domain/entities/factura.dart';
import '../../domain/entities/sesion.dart';
import '../../domain/repositories/repositories.dart';
import '../mappers/json_mappers.dart';

/// URL base en el almacenamiento seguro del sistema
/// (Keychain en iOS, Keystore/EncryptedSharedPreferences en Android).
class SecureSettingsRepository implements SettingsRepository {
  SecureSettingsRepository(this._storage);

  static const _kBaseUrl = 'api_base_url';
  static const _kModo = 'modo_conexion';

  /// Clave de versiones previas de la app (API key); se borra al guardar.
  static const _kApiKeyObsoleta = 'api_key';

  final FlutterSecureStorage _storage;

  @override
  Future<ApiSettings> load() async {
    try {
      final baseUrl = await _storage.read(key: _kBaseUrl);
      final modo = ModoConexion.fromCode(await _storage.read(key: _kModo));
      return ApiSettings(
        baseUrl: (baseUrl == null || baseUrl.isEmpty)
            ? ApiSettings.defaultBaseUrl
            : baseUrl,
        modo: modo,
      );
    } on Exception {
      // Keystore corrupto o no disponible: arrancar con valores por defecto.
      return ApiSettings.defaults;
    }
  }

  @override
  Future<void> save(ApiSettings settings) async {
    await _storage.write(key: _kBaseUrl, value: settings.normalizedBaseUrl);
    await _storage.write(key: _kModo, value: settings.modo.code);
    await _storage.delete(key: _kApiKeyObsoleta);
  }
}

/// Token JWT y datos del usuario en el almacenamiento seguro.
class SecureSesionStorage implements SesionStorage {
  SecureSesionStorage(this._storage);

  static const _kSesion = 'sesion';

  final FlutterSecureStorage _storage;

  @override
  Future<Sesion?> load() async {
    try {
      final raw = await _storage.read(key: _kSesion);
      if (raw == null || raw.isEmpty) return null;
      final sesion = AuthMapper.sesionFromJson(jsonDecode(raw));
      return sesion.vencida ? null : sesion;
    } on Exception {
      return null;
    }
  }

  @override
  Future<void> save(Sesion sesion) => _storage.write(
        key: _kSesion,
        value: jsonEncode(AuthMapper.sesionToJson(sesion)),
      );

  @override
  Future<void> clear() => _storage.delete(key: _kSesion);
}

/// Historial local de comprobantes emitidos, separado por URL base (cada
/// backend tiene sus propios IDs). Se necesita porque la API no expone
/// `GET /facturas`.
class PrefsFacturaHistoryRepository implements FacturaHistoryRepository {
  PrefsFacturaHistoryRepository(this._prefs);

  static const maxEntradas = 200;

  final SharedPreferences _prefs;

  String _key(String baseUrl) => 'facturas_historial::$baseUrl';

  @override
  List<FacturaResumen> listar(String baseUrl) {
    final raw = _prefs.getString(_key(baseUrl));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final result = <FacturaResumen>[];
      for (final e in decoded) {
        try {
          result.add(FacturaMapper.resumenFromJson(e));
        } on Exception {
          // Entrada corrupta: se omite.
        }
      }
      return result;
    } on FormatException {
      return const [];
    }
  }

  @override
  Future<void> agregar(String baseUrl, FacturaResumen resumen) async {
    final actuales = listar(baseUrl).where((r) => r.id != resumen.id);
    final nuevas = [resumen, ...actuales].take(maxEntradas).toList();
    await _guardar(baseUrl, nuevas);
  }

  @override
  Future<void> actualizar(String baseUrl, FacturaResumen resumen) => _guardar(
        baseUrl,
        [for (final r in listar(baseUrl)) r.id == resumen.id ? resumen : r],
      );

  @override
  Future<void> eliminar(String baseUrl, int facturaId) async {
    final nuevas = listar(baseUrl).where((r) => r.id != facturaId).toList();
    await _guardar(baseUrl, nuevas);
  }

  Future<void> _guardar(String baseUrl, List<FacturaResumen> lista) =>
      _prefs.setString(
        _key(baseUrl),
        jsonEncode([for (final r in lista) FacturaMapper.resumenToJson(r)]),
      );
}
