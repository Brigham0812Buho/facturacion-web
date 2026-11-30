import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/api/api_client.dart';
import '../../../data/repositories/api_repositories.dart';
import '../../../domain/entities/api_settings.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';

/// Inicio de sesión (`POST /auth/login`). También permite fijar la URL del
/// servidor. Usuarios demo del backend: admin/admin123 y vendedor/vendedor123.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _url;
  final _usuario = TextEditingController();
  final _password = TextEditingController();
  bool _ocultar = true;
  bool _enviando = false;
  String? _error;
  String? _ping;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: ref.read(settingsProvider).baseUrl);
    if (ref.read(sesionProvider.notifier).expiro) {
      _error = 'Tu sesión venció. Vuelve a iniciar sesión.';
    }
  }

  @override
  void dispose() {
    for (final c in [_url, _usuario, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Guarda la URL si cambió (solo en modo Servidor).
  Future<void> _guardarServidor() async {
    final actual = ref.read(settingsProvider);
    if (actual.esDemo) return;
    final nuevo = actual.copyWith(baseUrl: _url.text);
    if (nuevo.normalizedBaseUrl != actual.normalizedBaseUrl) {
      await ref.read(settingsProvider.notifier).save(nuevo);
    }
  }

  Future<void> _cambiarModo(ModoConexion modo) async {
    setState(() {
      _error = null;
      _ping = null;
    });
    final actual = ref.read(settingsProvider);
    await ref.read(settingsProvider.notifier).save(
          actual.copyWith(modo: modo, baseUrl: _url.text.trim().isEmpty ? null : _url.text),
        );
  }

  Future<void> _entrar() async {
    final esDemo = ref.read(settingsProvider).esDemo;
    final errorUrl = esDemo ? null : validarBaseUrl(_url.text);
    if (errorUrl != null) {
      _formKey.currentState!.validate();
      setState(() => _error = 'Servidor: $errorUrl');
      return;
    }
    if (_usuario.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Ingresa usuario y contraseña');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await _guardarServidor();
      await ref
          .read(sesionProvider.notifier)
          .login(_usuario.text, _password.text);
      // El widget se reemplaza por el home al cambiar la sesión.
    } on Exception catch (e) {
      if (mounted) setState(() => _error = mensajeDeError(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _probar() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _ping = 'Probando…');
    final api = ApiClient(
      httpClient: ref.read(realHttpClientProvider),
      settings: ApiSettings(baseUrl: _url.text),
      timeout: const Duration(seconds: 8),
    );
    String resultado;
    try {
      await ApiConexionRepository(api).ping();
      resultado = 'La API responde en ${api.settings.normalizedBaseUrl}';
    } on Exception catch (e) {
      resultado = mensajeDeError(e);
    }
    if (mounted) setState(() => _ping = resultado);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final modo = ref.watch(settingsProvider.select((s) => s.modo));
    final esDemo = modo == ModoConexion.demo;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.receipt_long,
                        size: 56,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Facturación',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 16),
                      SegmentedButton<ModoConexion>(
                        segments: const [
                          ButtonSegment(
                            value: ModoConexion.api,
                            label: Text('Servidor'),
                            icon: Icon(Icons.dns_outlined),
                          ),
                          ButtonSegment(
                            value: ModoConexion.demo,
                            label: Text('Demo sin backend'),
                            icon: Icon(Icons.science_outlined),
                          ),
                        ],
                        selected: {modo},
                        onSelectionChanged: _enviando
                            ? null
                            : (s) => _cambiarModo(s.first),
                      ),
                      if (esDemo) ...[
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              'Datos de demostración en el teléfono, sin '
                              'servidor. Lo que crees se pierde al cerrar '
                              'la app.
Usuarios: admin / admin123 '
                              '(ADMIN) · vendedor / vendedor123.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      TextFormField(
                        controller: _usuario,
                        decoration: const InputDecoration(
                          labelText: 'Usuario',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.username],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: _ocultar,
                        decoration: InputDecoration(
                          labelText: 'Contraseña',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: _ocultar ? 'Mostrar' : 'Ocultar',
                            icon: Icon(
                              _ocultar ? Icons.visibility : Icons.visibility_off,
                            ),
                            onPressed: () => setState(() => _ocultar = !_ocultar),
                          ),
                        ),
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        onFieldSubmitted: (_) => _entrar(),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _enviando ? null : _entrar,
                        icon: _enviando
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.login),
                        label: const Text('Iniciar sesión'),
                      ),
                      const SizedBox(height: 24),
                      if (!esDemo)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        maintainState: true,
                        initiallyExpanded:
                            ref.read(settingsProvider).baseUrl ==
                                ApiSettings.defaultBaseUrl,
                        title: const Text('Servidor'),
                        subtitle: Text(
                          _url.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        childrenPadding: const EdgeInsets.only(bottom: 8),
                        children: [
                          TextFormField(
                            controller: _url,
                            decoration: const InputDecoration(
                              labelText: 'URL base de la API',
                              helperText:
                                  'Emulador Android: http://10.0.2.2:8000 · '
                                  'Simulador iOS: http://localhost:8000',
                              helperMaxLines: 2,
                              prefixIcon: Icon(Icons.link),
                            ),
                            keyboardType: TextInputType.url,
                            autocorrect: false,
                            validator: validarBaseUrl,
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _probar,
                              icon: const Icon(Icons.wifi_tethering),
                              label: const Text('Probar conexión'),
                            ),
                          ),
                          if (_ping != null)
                            Text(_ping!, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
