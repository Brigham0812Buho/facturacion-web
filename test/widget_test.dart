import 'package:facturacion_movil/domain/entities/api_settings.dart';
import 'package:facturacion_movil/domain/entities/sesion.dart';
import 'package:facturacion_movil/domain/repositories/repositories.dart';
import 'package:facturacion_movil/presentation/app.dart';
import 'package:facturacion_movil/presentation/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemorySettingsRepository implements SettingsRepository {
  _MemorySettingsRepository(this.value);

  ApiSettings value;

  @override
  Future<ApiSettings> load() async => value;

  @override
  Future<void> save(ApiSettings settings) async => value = settings;
}

class _MemorySesionStorage implements SesionStorage {
  Sesion? value;

  @override
  Future<Sesion?> load() async => value;

  @override
  Future<void> save(Sesion sesion) async => value = sesion;

  @override
  Future<void> clear() async => value = null;
}

Future<void> _pumpApp(
  WidgetTester tester, {
  ApiSettings settings = ApiSettings.defaults,
  Sesion? sesion,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final httpClient = MockClient(
    (_) async =>
        http.Response('[]', 200, headers: {'content-type': 'application/json'}),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider
            .overrideWithValue(_MemorySettingsRepository(settings)),
        sesionStorageProvider.overrideWithValue(_MemorySesionStorage()),
        initialSettingsProvider.overrideWithValue(settings),
        initialSesionProvider.overrideWithValue(sesion),
        sharedPreferencesProvider.overrideWithValue(prefs),
        // Solo la red real se simula aquí; el modo Demo usa su propio backend.
        realHttpClientProvider.overrideWithValue(httpClient),
      ],
      child: const FacturacionApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sin sesión muestra el login', (tester) async {
    await _pumpApp(tester);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('con sesión abre Comprobantes y navega a Clientes', (tester) async {
    await _pumpApp(
      tester,
      sesion: Sesion(
        token: 'jwt',
        expiraEn: DateTime.now().toUtc().add(const Duration(hours: 8)),
        usuario: const Usuario(
          id: 2,
          usuario: 'vendedor',
          nombre: 'Vendedor',
          rol: 'VENDEDOR',
        ),
      ),
    );
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.textContaining('Aún no emitiste comprobantes'), findsOneWidget);

    await tester.tap(find.widgetWithText(NavigationDestination, 'Clientes'));
    await tester.pumpAndSettle();
    expect(find.text('Sin clientes'), findsOneWidget);
  });

  testWidgets('modo Demo: login sin backend y catálogo de ejemplo', (tester) async {
    await _pumpApp(
      tester,
      settings: const ApiSettings(
        baseUrl: ApiSettings.defaultBaseUrl,
        modo: ModoConexion.demo,
      ),
    );
    expect(find.textContaining('admin / admin123'), findsOneWidget);
    // En Demo no se pide URL de servidor.
    expect(find.text('Servidor'), findsOneWidget); // solo el botón del selector
    await tester.enterText(find.widgetWithText(TextFormField, 'Usuario'), 'admin');
    await tester.enterText(find.widgetWithText(TextFormField, 'Contraseña'), 'admin123');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Productos'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Catálogo del Almacén simulado'), findsOneWidget);
    expect(find.text('Arroz extra 1 kg'), findsOneWidget);
  });

  testWidgets('con sesión vencida vuelve al login', (tester) async {
    await _pumpApp(
      tester,
      sesion: Sesion(
        token: 'jwt',
        expiraEn: DateTime.now().toUtc().subtract(const Duration(minutes: 5)),
        usuario: const Usuario(
          id: 1,
          usuario: 'admin',
          nombre: 'Admin',
          rol: 'ADMIN',
        ),
      ),
    );
    expect(find.text('Iniciar sesión'), findsOneWidget);
  });
}
