import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/api/api_client.dart';
import '../../data/local/local_storage.dart';
import '../../data/mock/mock_backend.dart';
import '../../data/repositories/api_repositories.dart';
import '../../domain/entities/api_settings.dart';
import '../../domain/entities/cliente.dart';
import '../../domain/entities/factura.dart';
import '../../domain/entities/producto.dart';
import '../../domain/entities/sesion.dart';
import '../../domain/entities/sunat_config.dart';
import '../../domain/repositories/repositories.dart';

// ------------------------------------------------------------ Infraestructura
// Se sobrescriben en main.dart (y en los tests) con instancias reales.

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => throw UnimplementedError('Override en main.dart'),
);

final sesionStorageProvider = Provider<SesionStorage>(
  (ref) => throw UnimplementedError('Override en main.dart'),
);

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('Override en main.dart'),
);

/// Valores leídos al arrancar (antes de runApp).
final initialSettingsProvider =
    Provider<ApiSettings>((ref) => ApiSettings.defaults);
final initialSesionProvider = Provider<Sesion?>((ref) => null);

/// Cliente HTTP real (modo Servidor).
final realHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Backend en memoria del modo Demo. Vive mientras la app esté abierta, así
/// los clientes, productos y facturas creados se mantienen al navegar.
final mockBackendProvider = Provider<MockBackend>((ref) => MockBackend.demo());

/// Cliente HTTP según el modo: red real o backend simulado. El resto de la
/// app (ApiClient, repositorios, pantallas) es el mismo en ambos modos.
final httpClientProvider = Provider<http.Client>((ref) {
  if (ref.watch(settingsProvider.select((s) => s.esDemo))) {
    return ref.watch(mockBackendProvider).cliente();
  }
  return ref.watch(realHttpClientProvider);
});

/// Configuración efectiva para el ApiClient (en Demo, la URL ficticia).
final conexionProvider = Provider<ApiSettings>((ref) {
  final settings = ref.watch(settingsProvider);
  return settings.esDemo
      ? settings.copyWith(baseUrl: MockBackend.baseUrl)
      : settings;
});

// --------------------------------------------------------------- Settings

class SettingsController extends Notifier<ApiSettings> {
  @override
  ApiSettings build() => ref.watch(initialSettingsProvider);

  Future<void> save(ApiSettings settings) async {
    final normalized = ApiSettings(
      baseUrl: settings.normalizedBaseUrl,
      modo: settings.modo,
    );
    final cambioServidor = normalized.claveServidor != state.claveServidor;
    await ref.read(settingsRepositoryProvider).save(normalized);
    state = normalized;
    // El token de un servidor (o del modo Demo) no sirve en otro.
    if (cambioServidor) await ref.read(sesionProvider.notifier).logout();
  }
}

final settingsProvider =
    NotifierProvider<SettingsController, ApiSettings>(SettingsController.new);

// ----------------------------------------------------------------- Sesión

class SesionController extends Notifier<Sesion?> {
  /// true cuando la sesión terminó por un 401 (para avisar en el login).
  bool expiro = false;

  @override
  Sesion? build() => ref.watch(initialSesionProvider);

  Future<void> login(String usuario, String password) async {
    final api = ApiClient(
      httpClient: ref.read(httpClientProvider),
      settings: ref.read(conexionProvider),
    );
    final sesion = await ApiAuthRepository(api).login(usuario, password);
    await ref.read(sesionStorageProvider).save(sesion);
    expiro = false;
    state = sesion;
  }

  Future<void> logout() async {
    await ref.read(sesionStorageProvider).clear();
    state = null;
  }

  /// Token rechazado por el servidor (401).
  void expirar() {
    if (state == null) return;
    expiro = true;
    ref.read(sesionStorageProvider).clear();
    state = null;
  }
}

final sesionProvider =
    NotifierProvider<SesionController, Sesion?>(SesionController.new);

/// Hay una sesión vigente para usar la API.
final autenticadoProvider = Provider<bool>((ref) {
  final sesion = ref.watch(sesionProvider);
  return sesion != null && !sesion.vencida;
});

// ------------------------------------------------------------- API / repos
// Al cambiar la configuración o la sesión se reconstruyen el cliente y los
// repositorios, y con ellos todos los datos que dependen de la API.

final apiClientProvider = Provider<ApiClient>((ref) {
  final sesion = ref.watch(sesionProvider);
  return ApiClient(
    httpClient: ref.watch(httpClientProvider),
    settings: ref.watch(conexionProvider),
    token: sesion?.token,
    onUnauthorized: () => ref.read(sesionProvider.notifier).expirar(),
  );
});

final clienteRepositoryProvider = Provider<ClienteRepository>(
  (ref) => ApiClienteRepository(ref.watch(apiClientProvider)),
);

final productoRepositoryProvider = Provider<ProductoRepository>(
  (ref) => ApiProductoRepository(ref.watch(apiClientProvider)),
);

final facturaRepositoryProvider = Provider<FacturaRepository>(
  (ref) => ApiFacturaRepository(ref.watch(apiClientProvider)),
);

final sunatRepositoryProvider = Provider<SunatRepository>(
  (ref) => ApiSunatRepository(ref.watch(apiClientProvider)),
);

final facturaHistoryRepositoryProvider = Provider<FacturaHistoryRepository>(
  (ref) => PrefsFacturaHistoryRepository(ref.watch(sharedPreferencesProvider)),
);

// ------------------------------------------------------------------ Datos

final clientesProvider = FutureProvider.autoDispose<List<Cliente>>((ref) async {
  final lista = await ref.watch(clienteRepositoryProvider).listar();
  return [...lista]
    ..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
});

final clienteProvider =
    FutureProvider.autoDispose.family<Cliente, int>((ref, id) {
  return ref.watch(clienteRepositoryProvider).obtener(id);
});

/// `GET /productos`: productos (ordenados) y origen del catálogo.
/// Para recargar, invalida ESTE provider (productosProvider deriva de él).
final catalogoProvider = FutureProvider.autoDispose<Catalogo>((ref) async {
  final c = await ref.watch(productoRepositoryProvider).catalogo();
  return Catalogo(
    productos: [...c.productos]
      ..sort(
        (a, b) =>
            a.descripcion.toLowerCase().compareTo(b.descripcion.toLowerCase()),
      ),
    origenHeader: c.origenHeader,
  );
});

final productosProvider =
    FutureProvider.autoDispose<List<Producto>>((ref) async {
  return (await ref.watch(catalogoProvider.future)).productos;
});

final facturaProvider =
    FutureProvider.autoDispose.family<Factura, int>((ref, id) {
  return ref.watch(facturaRepositoryProvider).obtener(id);
});

final sunatConfigProvider =
    FutureProvider.autoDispose<ConfiguracionSunat>((ref) {
  return ref.watch(sunatRepositoryProvider).configuracion();
});

// --------------------------------------------------------- Historial local

class FacturaHistoryController extends Notifier<List<FacturaResumen>> {
  @override
  List<FacturaResumen> build() {
    final baseUrl = ref.watch(settingsProvider).claveServidor;
    return ref.watch(facturaHistoryRepositoryProvider).listar(baseUrl);
  }

  String get _baseUrl => ref.read(settingsProvider).claveServidor;

  Future<void> registrar(Factura factura) async {
    final repo = ref.read(facturaHistoryRepositoryProvider);
    await repo.agregar(_baseUrl, FacturaResumen.fromFactura(factura));
    state = repo.listar(_baseUrl);
  }

  /// Guarda el nuevo estado del registro en Almacén (tras un reintento).
  Future<void> actualizarAlmacen(int facturaId, VentaAlmacen venta) async {
    final repo = ref.read(facturaHistoryRepositoryProvider);
    final actual = repo.listar(_baseUrl).where((r) => r.id == facturaId);
    if (actual.isEmpty) return;
    await repo.actualizar(_baseUrl, actual.first.conAlmacen(venta));
    state = repo.listar(_baseUrl);
  }

  Future<void> eliminar(int facturaId) async {
    final repo = ref.read(facturaHistoryRepositoryProvider);
    await repo.eliminar(_baseUrl, facturaId);
    state = repo.listar(_baseUrl);
  }
}

final facturaHistoryProvider =
    NotifierProvider<FacturaHistoryController, List<FacturaResumen>>(
  FacturaHistoryController.new,
);
