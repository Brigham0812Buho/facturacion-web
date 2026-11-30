import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money.dart';
import '../../../domain/entities/cliente.dart';
import '../../../domain/entities/factura.dart';
import '../../../domain/entities/producto.dart';
import '../../../domain/factura_draft.dart';
import '../../providers/providers.dart';
import '../../widgets/catalogo_origen.dart';
import '../../widgets/common.dart';
import 'factura_detail_screen.dart';

class NuevaFacturaScreen extends ConsumerStatefulWidget {
  const NuevaFacturaScreen({super.key});

  @override
  ConsumerState<NuevaFacturaScreen> createState() => _NuevaFacturaScreenState();
}

class _NuevaFacturaScreenState extends ConsumerState<NuevaFacturaScreen> {
  FacturaDraft _draft = const FacturaDraft();
  final _notas = TextEditingController();
  bool _enviando = false;

  @override
  void dispose() {
    _notas.dispose();
    super.dispose();
  }

  Future<void> _elegirCliente() async {
    final cliente = await showModalBottomSheet<Cliente>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ClientePicker(),
    );
    if (cliente != null) setState(() => _draft = _draft.conCliente(cliente));
  }

  Future<void> _agregarProducto() async {
    final seleccion = await showModalBottomSheet<(Producto, int)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ProductoPicker(),
    );
    if (seleccion != null) {
      final (producto, cantidad) = seleccion;
      setState(() => _draft = _draft.agregar(producto, cantidad));
    }
  }

  Future<void> _emitir() async {
    final draft = _draft.conNotas(_notas.text);
    final errores = draft.validar();
    if (errores.isNotEmpty) {
      showInfoSnackBar(context, errores.join('\n'));
      return;
    }
    setState(() => _enviando = true);
    // Se capturan antes del await: si el usuario sale de la pantalla mientras
    // se emite, el comprobante igual queda en el historial.
    final repo = ref.read(facturaRepositoryProvider);
    final historial = ref.read(facturaHistoryProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final factura = await repo.crear(draft.toNuevaFactura());
      await historial.registrar(factura);
      container.invalidate(productosProvider); // el stock cambió
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => FacturaDetailScreen(
            facturaId: factura.id,
            inicial: factura,
          ),
        ),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      await showErrorDialog(context, e, title: 'No se emitió el comprobante');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cliente = _draft.cliente;
    final advertencias = _draft.advertencias();

    return Scaffold(
      appBar: AppBar(title: const Text('Nuevo comprobante')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          // ---- Cliente
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(cliente?.nombre ?? 'Elegir cliente'),
              subtitle: cliente == null ? null : Text(cliente.documentoLabel),
              trailing: const Icon(Icons.chevron_right),
              onTap: _enviando ? null : _elegirCliente,
            ),
          ),
          const SizedBox(height: 12),

          // ---- Tipo de comprobante
          SegmentedButton<TipoComprobante>(
            segments: [
              ButtonSegment(
                value: TipoComprobante.factura,
                label: const Text('FACTURA'),
                icon: const Icon(Icons.request_quote_outlined),
                enabled: FacturaDraft.tipoPermitido(
                  cliente,
                  TipoComprobante.factura,
                ),
              ),
              const ButtonSegment(
                value: TipoComprobante.boleta,
                label: Text('BOLETA'),
                icon: Icon(Icons.receipt_outlined),
              ),
            ],
            selected: {_draft.tipo},
            onSelectionChanged: (s) =>
                setState(() => _draft = _draft.conTipo(s.first)),
          ),
          if (cliente != null && !cliente.tieneRuc)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'El cliente tiene ${cliente.tipoDocumento}: se emite BOLETA '
                '(FACTURA requiere RUC).',
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 16),

          // ---- Ítems
          Row(
            children: [
              Text('Productos', style: theme.textTheme.titleMedium),
              const Spacer(),
              TextButton.icon(
                onPressed: _enviando ? null : _agregarProducto,
                icon: const Icon(Icons.add),
                label: const Text('Agregar'),
              ),
            ],
          ),
          if (_draft.lineas.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('Sin productos todavía')),
            ),
          for (final l in _draft.lineas)
            _LineaTile(
              linea: l,
              enabled: !_enviando,
              onCantidad: (c) => setState(
                () => _draft = _draft.conCantidad(l.producto.id, c),
              ),
            ),
          for (final a in advertencias)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber, size: 18, color: Colors.orange),
                  const SizedBox(width: 6),
                  Expanded(child: Text(a, style: theme.textTheme.bodySmall)),
                ],
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _notas,
            enabled: !_enviando,
            maxLength: FacturaDraft.notasMaxLength,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Notas (opcional)'),
          ),
        ],
      ),
      bottomSheet: SafeArea(
        child: Material(
          elevation: 8,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatMoney(_draft.totalReferencial),
                        style: theme.textTheme.titleLarge,
                      ),
                      Text(
                        'Precio × cantidad (referencial). '
                        'IGV/ISC/ICBPER los calcula el servidor.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _enviando ? null : _emitir,
                  icon: _enviando
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                  label: Text('Emitir ${_draft.tipo.code}'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LineaTile extends StatelessWidget {
  const _LineaTile({
    required this.linea,
    required this.onCantidad,
    required this.enabled,
  });

  final LineaDraft linea;
  final ValueChanged<int> onCantidad;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = linea.producto;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.descripcion, style: Theme.of(context).textTheme.titleSmall),
                  Text(
                    '${formatMoney(p.precio)} c/u · '
                    '${formatMoney(linea.importeReferencial)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: linea.cantidad == 1 ? 'Quitar' : 'Menos',
              icon: Icon(
                linea.cantidad == 1 ? Icons.delete_outline : Icons.remove,
              ),
              onPressed: enabled ? () => onCantidad(linea.cantidad - 1) : null,
            ),
            Text('${linea.cantidad}', style: Theme.of(context).textTheme.titleMedium),
            IconButton(
              tooltip: 'Más',
              icon: const Icon(Icons.add),
              onPressed: enabled ? () => onCantidad(linea.cantidad + 1) : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Pickers

class _ClientePicker extends ConsumerStatefulWidget {
  const _ClientePicker();

  @override
  ConsumerState<_ClientePicker> createState() => _ClientePickerState();
}

class _ClientePickerState extends ConsumerState<_ClientePicker> {
  String _filtro = '';

  @override
  Widget build(BuildContext context) {
    final clientes = ref.watch(clientesProvider);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SearchBar(
              hintText: 'Buscar cliente',
              leading: const Icon(Icons.search),
              onChanged: (v) => setState(() => _filtro = v.trim().toLowerCase()),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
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
                  return const EmptyView(
                    icon: Icons.people_outline,
                    message: 'Sin clientes. Créalos en la pestaña Clientes.',
                  );
                }
                return ListView.builder(
                  itemCount: filtrados.length,
                  itemBuilder: (context, i) {
                    final c = filtrados[i];
                    return ListTile(
                      title: Text(c.nombre),
                      subtitle: Text(c.documentoLabel),
                      trailing: Text(
                        c.tieneRuc ? 'FACTURA' : 'BOLETA',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      onTap: () => Navigator.of(context).pop(c),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductoPicker extends ConsumerStatefulWidget {
  const _ProductoPicker();

  @override
  ConsumerState<_ProductoPicker> createState() => _ProductoPickerState();
}

class _ProductoPickerState extends ConsumerState<_ProductoPicker> {
  String _filtro = '';

  Future<void> _elegirCantidad(Producto p) async {
    var cantidad = 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(p.descripcion),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${formatMoney(p.precio)} · stock ${p.stock}'),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.outlined(
                    onPressed: cantidad > 1
                        ? () => setLocal(() => cantidad--)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      '$cantidad',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton.outlined(
                    onPressed: () => setLocal(() => cantidad++),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              if (cantidad > p.stock)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Supera el stock disponible; el servidor lo rechazará.',
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Agregar'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) Navigator.of(context).pop((p, cantidad));
  }

  @override
  Widget build(BuildContext context) {
    final productos = ref.watch(productosProvider);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SearchBar(
              hintText: 'Buscar producto',
              leading: const Icon(Icons.search),
              onChanged: (v) => setState(() => _filtro = v.trim().toLowerCase()),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: AsyncValueView<List<Producto>>(
              value: productos,
              onRetry: () => ref.invalidate(productosProvider),
              data: (lista) {
                final filtrados = lista
                    .where((p) => p.activo)
                    .where(
                      (p) =>
                          _filtro.isEmpty ||
                          p.descripcion.toLowerCase().contains(_filtro) ||
                          (p.codigo ?? '').toLowerCase().contains(_filtro),
                    )
                    .toList();
                if (filtrados.isEmpty) {
                  return const EmptyView(
                    icon: Icons.inventory_2_outlined,
                    message: 'Sin productos activos',
                  );
                }
                // Los inactivos (p. ej. desactivados en Almacén) no se
                // listan: facturarlos daría 409 PRODUCT_INACTIVE.
                return ListView.builder(
                  itemCount: filtrados.length + 1,
                  itemBuilder: (context, indice) {
                    if (indice == 0) return CatalogoOrigenBanner(productos: lista);
                    final p = filtrados[indice - 1];
                    return ListTile(
                      enabled: p.stock > 0,
                      title: Text(p.descripcion),
                      subtitle: Text(
                        '${p.codigo ?? ''} · ${formatMoney(p.precio)}',
                      ),
                      trailing: Text(
                        p.stock > 0 ? 'Stock ${p.stock}' : 'Sin stock',
                      ),
                      onTap: () => _elegirCantidad(p),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
