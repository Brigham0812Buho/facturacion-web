import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/local/local_storage.dart';
import 'presentation/app.dart';
import 'presentation/providers/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final settingsRepo = SecureSettingsRepository(secureStorage);
  final sesionStorage = SecureSesionStorage(secureStorage);
  final initialSettings = await settingsRepo.load();
  final initialSesion = await sesionStorage.load();
  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(settingsRepo),
        sesionStorageProvider.overrideWithValue(sesionStorage),
        initialSettingsProvider.overrideWithValue(initialSettings),
        initialSesionProvider.overrideWithValue(initialSesion),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const FacturacionApp(),
    ),
  );
}
