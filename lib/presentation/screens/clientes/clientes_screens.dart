import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/documento.dart';
import '../../../domain/entities/cliente.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';

// ----------------------------------------------------------------- Lista

class ClientesScreen extends ConsumerStatefulWidget {
  const ClientesScreen({super.key});

  @override
  ConsumerState<ClientesScreen> createState() => _ClientesScreenState();
}

class _ClientesScreenState extends ConsumerState<ClientesScreen> {
  String _filtro = '';

  @override
  Widget build(BuildContext context) {
    final clientes = ref.watch(clientesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Clientes'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SearchBar(
              hintText: 'Buscar por nombre o documento',
              leading: const Icon(Icons.search),
              onChanged: (v) => setState(() => _filtro = v.trim().toLowerCase()),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final creado = await Navigator.of(context).push<Cliente>(
            MaterialPageRoute(builder: (_) => const ClienteFormScreen()),
          );
          if (creado != null) ref.invalidate(clientesProvider);
        },
        icon: const Icon(Icons.person_add),
        label: const Text('Nuevo'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(clientesProvider.future),
        child: AsyncValueView<List<Cliente>>(
          value: clientes,
          onRetry: () => ref.invalidate(clientesProvider),
          data: (lista) {
            final filtrados = lista
                .where(
                  (c) =>
                      _filtro.isEmpty ||
                      c.nombre.toLowerCase().contains(_filtro) ||
                      (c.numeroDocumento ?? '').contains(_filtro),
                )
                .toList();
            if (filtrados.isEmpty) {
              return ListView(
                children: const [
                  SizedBox(height: 120),
                  EmptyView(icon: Icons.people_outline, message: 'Sin clientes'),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: filtrados.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final c = filtrados[i];
                return ListTile(
                  leading: CircleAvatar(
                    child: Text(c.tieneRuc ? 'RUC' : 'DNI',
                        style: const TextStyle(fontSize: 11),),
                  ),
                  title: Text(c.nombre),
                  subtitle: Text(c.documentoLabel),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ClienteDetailScreen(clienteId: c.id),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- Detalle

class ClienteDetailScreen extends ConsumerWidget {
  const ClienteDetailScreen({super.key, required this.clienteId});

  final int clienteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cliente = ref.watch(clienteProvider(clienteId));
    return Scaffold(
      appBar: AppBar(title: const Text('Cliente')),
      body: AsyncValueView<Cliente>(
        value: cliente,
        onRetry: () => ref.invalidate(clienteProvider(clienteId)),
        data: (c) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(c.nombre, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 16),
            InfoRow(label: 'ID', value: '${c.id}'),
            InfoRow(label: 'Tipo de documento', value: c.tipoDocumento),
            InfoRow(label: 'Número', value: c.numeroDocumento ?? '—'),
            InfoRow(label: 'Dirección', value: c.direccion ?? '—'),
            InfoRow(label: 'Teléfono', value: c.telefono ?? '—'),
            InfoRow(label: 'Email', value: c.email ?? '—'),
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: const Icon(Icons.receipt_long),
                title: Text(
                  c.tieneRuc
                      ? 'Puede recibir FACTURA o BOLETA'
                      : 'Solo puede recibir BOLETA (no tiene RUC)',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Alta

class ClienteFormScreen extends ConsumerStatefulWidget {
  const ClienteFormScreen({super.key});

  @override
  ConsumerState<ClienteFormScreen> createState() => _ClienteFormScreenState();
}

class _ClienteFormScreenState extends ConsumerState<ClienteFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _numero = TextEditingController();
  final _direccion = TextEditingController();
  final _telefono = TextEditingController();
  final _email = TextEditingController();
  TipoDocumento _tipo = TipoDocumento.ruc;
  bool _enviando = false;

  static final _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    for (final c in [_nombre, _numero, _direccion, _telefono, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _enviando = true);
    try {
      final creado = await ref.read(clienteRepositoryProvider).crear(
            NuevoCliente(
              nombre: _nombre.text,
              tipoDocumento: _tipo,
              numeroDocumento: _numero.text,
              direccion: _direccion.text,
              telefono: _telefono.text,
              email: _email.text,
            ),
          );
      if (!mounted) return;
      showInfoSnackBar(context, 'Cliente "${creado.nombre}" creado');
      Navigator.of(context).pop(creado);
    } on Exception catch (e) {
      if (mounted) await showErrorDialog(context, e, title: 'No se creó el cliente');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  String? _maxLen(String? v, int max) =>
      (v?.trim().length ?? 0) > max ? 'Máximo $max caracteres' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nuevo cliente')),
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nombre,
              decoration: const InputDecoration(labelText: 'Nombre / razón social *'),
              textCapitalization: TextCapitalization.words,
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Obligatorio'
                  : _maxLen(v, 150),
            ),
            const SizedBox(height: 16),
            SegmentedButton<TipoDocumento>(
              segments: const [
                ButtonSegment(value: TipoDocumento.ruc, label: Text('RUC')),
                ButtonSegment(value: TipoDocumento.dni, label: Text('DNI')),
              ],
              selected: {_tipo},
              onSelectionChanged: (s) {
                setState(() => _tipo = s.first);
                _formKey.currentState?.validate();
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _numero,
              decoration: InputDecoration(
                labelText: 'Número de ${_tipo.code} *',
                helperText: '${_tipo.longitud} dígitos',
                counterText: '',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: _tipo.longitud,
              validator: (v) => validarNumeroDocumento(_tipo, v),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _direccion,
              decoration: const InputDecoration(labelText: 'Dirección'),
              validator: (v) => _maxLen(v, 300),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _telefono,
              decoration: const InputDecoration(labelText: 'Teléfono'),
              keyboardType: TextInputType.phone,
              validator: (v) => _maxLen(v, 50),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return null;
                if (!_emailRegex.hasMatch(t)) return 'Email inválido';
                return _maxLen(t, 150);
              },
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _enviando ? null : _guardar,
              icon: _enviando
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: const Text('Crear cliente'),
            ),
          ],
        ),
      ),
    );
  }
}
