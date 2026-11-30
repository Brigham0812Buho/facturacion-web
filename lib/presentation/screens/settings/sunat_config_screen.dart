import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/entities/sunat_config.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';

/// Edición de la configuración SUNAT (solo ADMIN):
/// `PUT /sunat/configuracion` y `PUT|DELETE /sunat/configuracion/certificado`.
class SunatConfigScreen extends ConsumerStatefulWidget {
  const SunatConfigScreen({super.key, required this.actual});

  final ConfiguracionSunat actual;

  @override
  ConsumerState<SunatConfigScreen> createState() => _SunatConfigScreenState();
}

class _SunatConfigScreenState extends ConsumerState<SunatConfigScreen> {
  final _formKey = GlobalKey<FormState>();
  late ModoSunat _modo;
  late final TextEditingController _ruc;
  late final TextEditingController _razonSocial;
  late final TextEditingController _nombreComercial;
  late final TextEditingController _direccion;
  late final TextEditingController _ubigeo;
  late final TextEditingController _codEstablecimiento;
  late final TextEditingController _usuarioSol;
  final _claveSol = TextEditingController();
  bool _borrarClave = false;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    final c = widget.actual;
    _modo = c.modo ?? ModoSunat.simulacion;
    _ruc = TextEditingController(text: c.emisor.ruc);
    _razonSocial = TextEditingController(text: c.emisor.razonSocial);
    _nombreComercial = TextEditingController(text: c.emisor.nombreComercial);
    _direccion = TextEditingController(text: c.emisor.direccion);
    _ubigeo = TextEditingController(text: c.emisor.ubigeo);
    _codEstablecimiento =
        TextEditingController(text: c.emisor.codEstablecimiento);
    _usuarioSol = TextEditingController(text: c.usuarioSol ?? '');
  }

  @override
  void dispose() {
    for (final c in [
      _ruc,
      _razonSocial,
      _nombreComercial,
      _direccion,
      _ubigeo,
      _codEstablecimiento,
      _usuarioSol,
      _claveSol,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _requerido(String? v, int max) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return 'Obligatorio';
    if (t.length > max) return 'Máximo $max caracteres';
    return null;
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;
    final clave = _claveSol.text;
    final input = ConfiguracionSunatInput(
      modo: _modo,
      ruc: _ruc.text,
      razonSocial: _razonSocial.text,
      nombreComercial: _nombreComercial.text,
      direccion: _direccion.text,
      ubigeo: _ubigeo.text,
      codEstablecimiento: _codEstablecimiento.text,
      usuarioSol: _usuarioSol.text,
      // null conserva la clave actual; '' la borra.
      claveSol: _borrarClave ? '' : (clave.isEmpty ? null : clave),
    );
    setState(() => _guardando = true);
    try {
      await ref.read(sunatRepositoryProvider).actualizar(input);
      ref.invalidate(sunatConfigProvider);
      if (!mounted) return;
      showInfoSnackBar(context, 'Configuración SUNAT guardada');
      Navigator.of(context).pop();
    } on Exception catch (e) {
      if (mounted) {
        await showErrorDialog(context, e, title: 'No se guardó la configuración');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _subirCertificado() async {
    final FilePickerResult? result;
    try {
      // FileType.any: en Android las extensiones .pfx/.p12 no siempre tienen
      // un MIME registrado y el filtro personalizado falla.
      result = await FilePicker.platform.pickFiles(withData: true);
    } on Exception catch (e) {
      if (mounted) showErrorSnackBar(context, e);
      return;
    }
    final file = result?.files.single;
    if (file == null || !mounted) return;
    final nombre = file.name.toLowerCase();
    if (!nombre.endsWith('.pfx') && !nombre.endsWith('.p12')) {
      showInfoSnackBar(context, 'Elige un archivo .pfx o .p12');
      return;
    }
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      showInfoSnackBar(context, 'No se pudo leer el archivo');
      return;
    }

    final password = await showDialog<String>(
      context: context,
      builder: (_) => _PasswordDialog(archivo: file.name),
    );
    if (password == null || !mounted) return;

    setState(() => _guardando = true);
    try {
      final cert = await ref
          .read(sunatRepositoryProvider)
          .subirCertificado(bytes, password.isEmpty ? null : password);
      ref.invalidate(sunatConfigProvider);
      if (mounted) {
        showInfoSnackBar(
          context,
          'Certificado cargado${cert.sujeto == null ? '' : ': ${cert.sujeto}'}',
        );
      }
    } on Exception catch (e) {
      if (mounted) {
        await showErrorDialog(context, e, title: 'Certificado rechazado');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _borrarCertificado() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Quitar certificado'),
        content: const Text(
          'Se volverá a usar un certificado autofirmado (válido solo para '
          'simulación y beta). ¿Continuar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _guardando = true);
    try {
      await ref.read(sunatRepositoryProvider).borrarCertificado();
      ref.invalidate(sunatConfigProvider);
      if (mounted) showInfoSnackBar(context, 'Certificado eliminado');
    } on Exception catch (e) {
      if (mounted) await showErrorDialog(context, e);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actual = ref.watch(sunatConfigProvider).valueOrNull ?? widget.actual;
    final cert = actual.certificado;
    final esProduccion = _modo == ModoSunat.produccion;

    return Scaffold(
      appBar: AppBar(title: const Text('Configuración SUNAT')),
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Modo', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<ModoSunat>(
              segments: const [
                ButtonSegment(
                  value: ModoSunat.simulacion,
                  label: Text('Simulación'),
                ),
                ButtonSegment(value: ModoSunat.beta, label: Text('Beta')),
                ButtonSegment(
                  value: ModoSunat.produccion,
                  label: Text('Producción'),
                ),
              ],
              selected: {_modo},
              onSelectionChanged: _guardando
                  ? null
                  : (s) => setState(() => _modo = s.first),
            ),
            const SizedBox(height: 8),
            for (final m in ModoSunat.values)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${m.label}: ',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(text: m.descripcion),
                    ],
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: m == _modo
                        ? (esProduccion
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary)
                        : null,
                  ),
                ),
              ),
            // Estado de la suscripción y advertencias del servidor.
            const SizedBox(height: 12),
            Text(
              'Suscripción: ${actual.suscripcion.plan} · '
              '${actual.suscripcion.activa ? 'activa' : 'inactiva'}'
              '${actual.suscripcion.mensaje == null ? '' : ' · ${actual.suscripcion.mensaje}'}',
              style: theme.textTheme.bodySmall,
            ),
            for (final a in actual.advertencias)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber,
                      size: 16,
                      color: Colors.orange,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(a, style: theme.textTheme.bodySmall),
                    ),
                  ],
                ),
              ),
            const Divider(height: 32),
            Text('Emisor', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            TextFormField(
              controller: _ruc,
              decoration: const InputDecoration(labelText: 'RUC *', counterText: ''),
              keyboardType: TextInputType.number,
              maxLength: 11,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              validator: (v) => RegExp(r'^\d{11}$').hasMatch(v?.trim() ?? '')
                  ? null
                  : '11 dígitos',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _razonSocial,
              decoration: const InputDecoration(labelText: 'Razón social *'),
              validator: (v) => _requerido(v, 200),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nombreComercial,
              decoration: const InputDecoration(labelText: 'Nombre comercial'),
              validator: (v) =>
                  (v?.trim().length ?? 0) > 200 ? 'Máximo 200 caracteres' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _direccion,
              decoration: const InputDecoration(labelText: 'Dirección fiscal *'),
              validator: (v) => _requerido(v, 300),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _ubigeo,
                    decoration: const InputDecoration(
                      labelText: 'Ubigeo *',
                      helperText: 'INEI, 6 dígitos',
                      counterText: '',
                    ),
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    validator: (v) => RegExp(r'^\d{6}$').hasMatch(v?.trim() ?? '')
                        ? null
                        : '6 dígitos',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _codEstablecimiento,
                    decoration: const InputDecoration(
                      labelText: 'Cód. establecimiento',
                      helperText: '4 dígitos (0000)',
                      counterText: '',
                    ),
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      return t.isEmpty || RegExp(r'^\d{4}$').hasMatch(t)
                          ? null
                          : '4 dígitos';
                    },
                  ),
                ),
              ],
            ),
            const Divider(height: 32),
            Text('Clave SOL', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            TextFormField(
              controller: _usuarioSol,
              decoration: const InputDecoration(labelText: 'Usuario SOL'),
              autocorrect: false,
              validator: (v) =>
                  (v?.trim().length ?? 0) > 50 ? 'Máximo 50 caracteres' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _claveSol,
              enabled: !_borrarClave,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Clave SOL',
                helperText: actual.claveSolConfigurada
                    ? 'Hay una clave guardada; déjalo vacío para conservarla'
                    : 'No hay clave guardada',
              ),
              validator: (v) =>
                  (v?.length ?? 0) > 100 ? 'Máximo 100 caracteres' : null,
            ),
            if (actual.claveSolConfigurada)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _borrarClave,
                title: const Text('Borrar la clave SOL guardada'),
                onChanged: (v) => setState(() => _borrarClave = v ?? false),
              ),
            const Divider(height: 32),
            Text('Certificado digital', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                cert.autofirmado ? Icons.gpp_maybe_outlined : Icons.verified_user,
                color: cert.autofirmado ? Colors.orange : Colors.green,
              ),
              title: Text(
                cert.autofirmado
                    ? 'Autofirmado (solo simulación/beta)'
                    : cert.sujeto ?? 'Certificado cargado',
              ),
              subtitle: cert.vence == null
                  ? null
                  : Text('Vence ${formatFecha(cert.vence)}'),
            ),
            Wrap(
              spacing: 12,
              children: [
                OutlinedButton.icon(
                  onPressed: _guardando ? null : _subirCertificado,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Subir .pfx / .p12'),
                ),
                if (cert.configurado)
                  TextButton.icon(
                    onPressed: _guardando ? null : _borrarCertificado,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Quitar'),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _guardando ? null : _guardar,
              icon: _guardando
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: const Text('Guardar configuración'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.archivo});

  final String archivo;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.archivo),
        content: TextField(
          controller: _ctrl,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Contraseña del certificado',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_ctrl.text),
            child: const Text('Subir'),
          ),
        ],
      );
}
