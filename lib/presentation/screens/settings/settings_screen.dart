import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/api/api_client.dart';
import '../../../data/mock/mock_backend.dart';
import '../../../data/repositories/api_repositories.dart';
import '../../../domain/api_exception.dart';
import '../../../domain/entities/api_settings.dart';
import '../../../domain/entities/sunat_config.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';
import 'sunat_config_screen.dart';

enum _Estado { ok, error, info }

class _Resultado {
  const _Resultado(this.titulo, this.estado, this.detalle);

  final String titulo;
  final _Estado estado;
  final String detalle;
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlCtrl;
  bool _guardando = false;
  bool _probando = false;
  List<_Resultado> _resultados = const [];

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: ref.read(settingsProvider).baseUrl);
    _modo = ref.read(settingsProvider).modo;
  }

  late ModoConexion _modo;

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  ApiSettings get _formSettings =>
      ApiSettings(baseUrl: _urlCtrl.text, modo: _modo);

  Future<void> _guardar() async {
    if (_modo == ModoConexion.api && !_formKey.currentState!.validate()) return;
    final cambiaServidor = _formSettings.claveServidor !=
        ref.read(settingsProvider).claveServidor;
    if (cambiaServidor && ref.read(sesionProvider) != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Cambiar de servidor'),
          content: const Text(
            'Al cambiar de servidor o de modo se cierra la sesión actual. '
            '¿Continuar?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Cambiar'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _guardando = true);
    try {
      await ref.read(settingsProvider.notifier).save(_formSettings);
      if (mounted) showInfoSnackBar(context, 'Configuración guardada');
    } on Exception catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  /// Prueba con lo escrito en el formulario (aunque aún no se haya guardado)
  /// y con la sesión actual.
  Future<void> _probar() async {
    final demo = _modo == ModoConexion.demo;
    if (!demo && !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _probando = true;
      _resultados = const [];
    });

    final api = ApiClient(
      httpClient: demo
          ? ref.read(mockBackendProvider).cliente()
          : ref.read(realHttpClientProvider),
      settings: demo
          ? const ApiSettings(baseUrl: MockBackend.baseUrl, modo: ModoConexion.demo)
          : _formSettings,
      token: ref.read(sesionProvider)?.token,
      timeout: const Duration(seconds: 8),
    );
    final conexion = ApiConexionRepository(api);
    final resultados = <_Resultado>[];

    try {
      await conexion.ping();
      resultados.add(
        const _Resultado('GET /ping', _Estado.ok, 'La API responde'),
      );
    } on Exception catch (e) {
      resultados.add(_Resultado('GET /ping', _Estado.error, mensajeDeError(e)));
    }

    try {
      final n = await conexion.verificarAcceso();
      resultados.add(
        _Resultado(
          'GET /clientes',
          _Estado.ok,
          'Sesión válida · $n clientes',
        ),
      );
    } on Exception catch (e) {
      resultados.add(
        _Resultado('GET /clientes', _Estado.error, mensajeDeError(e)),
      );
    }

    if (!mounted) return;
    setState(() {
      _probando = false;
      _resultados = resultados;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sesion = ref.watch(sesionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Configuración')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(sunatConfigProvider.future),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ---- Sesión
            Card(
              child: ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: Text(
                  sesion == null
                      ? 'Sin sesión'
                      : '${sesion.usuario.nombre} (${sesion.usuario.usuario})',
                ),
                subtitle: Text(
                  sesion == null
                      ? ''
                      : 'Rol ${sesion.usuario.rol} · '
                          'vence ${formatFecha(sesion.expiraEn)}',
                ),
                trailing: TextButton(
                  onPressed: () => ref.read(sesionProvider.notifier).logout(),
                  child: const Text('Cerrar sesión'),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // ---- Servidor
            Text('Conexión', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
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
              selected: {_modo},
              onSelectionChanged: (sel) => setState(() {
                _modo = sel.first;
                _resultados = const [];
              }),
            ),
            const SizedBox(height: 12),
            if (_modo == ModoConexion.demo)
              Text(
                'Demo: datos de ejemplo en memoria (clientes, productos, '
                'facturas y SUNAT simulado). No llama a ningún servidor y se '
                'reinicia al cerrar la app. Pulsa Guardar para aplicarlo.',
                style: theme.textTheme.bodySmall,
              ),
            Form(
              key: _formKey,
              child: Column(
                children: [
                  if (_modo == ModoConexion.api)
                  TextFormField(
                    controller: _urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'URL base de la API',
                      helperText: 'Emulador Android: http://10.0.2.2:8000 · '
                          'Simulador iOS: http://localhost:8000',
                      helperMaxLines: 2,
                      prefixIcon: Icon(Icons.link),
                    ),
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    validator: validarBaseUrl,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _probando ? null : _probar,
                    icon: _probando
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering),
                    label: const Text('Probar conexión'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _guardando ? null : _guardar,
                    icon: const Icon(Icons.save),
                    label: const Text('Guardar'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final r in _resultados) _ResultadoTile(resultado: r),
            Text(
              'La URL y el token de sesión se guardan cifrados en el '
              'dispositivo (Keychain / Keystore).',
              style: theme.textTheme.bodySmall,
            ),
            const Divider(height: 32),

            // ---- SUNAT
            _SunatResumen(esAdmin: sesion?.usuario.esAdmin ?? false),
          ],
        ),
      ),
    );
  }
}

class _SunatResumen extends ConsumerWidget {
  const _SunatResumen({required this.esAdmin});

  final bool esAdmin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final config = ref.watch(sunatConfigProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Facturación electrónica SUNAT', style: theme.textTheme.titleMedium),
            const Spacer(),
            IconButton(
              tooltip: 'Actualizar',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(sunatConfigProvider),
            ),
          ],
        ),
        config.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.cloud_off, color: theme.colorScheme.error),
            title: Text(
              e is ApiException && e.isNotFound
                  ? 'El backend no expone /sunat/configuracion'
                  : mensajeDeError(e),
            ),
          ),
          data: (c) => _SunatConfigResumen(config: c),
        ),
        if (esAdmin && config.hasValue) ...[
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SunatConfigScreen(actual: config.requireValue),
              ),
            ),
            icon: const Icon(Icons.edit),
            label: const Text('Editar configuración SUNAT'),
          ),
        ] else if (!esAdmin)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Solo un usuario ADMIN puede cambiar la configuración SUNAT '
              '(modo, emisor, clave SOL y certificado).',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _SunatConfigResumen extends StatelessWidget {
  const _SunatConfigResumen({required this.config});

  final ConfiguracionSunat config;

  @override
  Widget build(BuildContext context) {
    final c = config;
    final cert = c.certificado;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InfoRow(label: 'Modo', value: c.modo?.label ?? c.modoRaw),
        if (c.modo != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              c.modo!.descripcion,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        InfoRow(label: 'Envía a SUNAT', value: c.enviaASunat ? 'Sí' : 'No'),
        if (c.endpoint != null) InfoRow(label: 'Endpoint', value: c.endpoint!),
        InfoRow(
          label: 'Emisor',
          value: '${c.emisor.razonSocial}\nRUC ${c.emisor.ruc}',
        ),
        InfoRow(label: 'Ubigeo', value: c.emisor.ubigeo),
        InfoRow(label: 'Usuario SOL', value: c.usuarioSol ?? '—'),
        InfoRow(
          label: 'Clave SOL',
          value: c.claveSolConfigurada ? 'Configurada' : 'No configurada',
        ),
        InfoRow(
          label: 'Certificado',
          value: cert.autofirmado
              ? 'Autofirmado (solo simulación/beta)'
              : [
                  if (cert.sujeto != null) cert.sujeto!,
                  if (cert.vence != null) 'vence ${formatFecha(cert.vence)}',
                ].join('\n'),
        ),
        InfoRow(
          label: 'Suscripción',
          value: '${c.suscripcion.plan} · '
              '${c.suscripcion.activa ? 'activa' : 'inactiva'}',
        ),
        InfoRow(
          label: 'Origen',
          value: c.origen == 'env' ? 'Variables .env' : 'Base de datos',
        ),
        if (c.actualizadoEn != null)
          InfoRow(
            label: 'Actualizado',
            value: '${formatFecha(c.actualizadoEn)}'
                '${c.actualizadoPor == null ? '' : ' por ${c.actualizadoPor}'}',
          ),
        for (final a in c.advertencias)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.warning_amber, size: 18, color: Colors.orange),
                const SizedBox(width: 6),
                Expanded(child: Text(a)),
              ],
            ),
          ),
      ],
    );
  }
}

class _ResultadoTile extends StatelessWidget {
  const _ResultadoTile({required this.resultado});

  final _Resultado resultado;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) = switch (resultado.estado) {
      _Estado.ok => (Icons.check_circle, Colors.green),
      _Estado.error => (Icons.cancel, Theme.of(context).colorScheme.error),
      _Estado.info => (Icons.info_outline, Colors.blueGrey),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(resultado.titulo),
      subtitle: Text(resultado.detalle),
    );
  }
}
