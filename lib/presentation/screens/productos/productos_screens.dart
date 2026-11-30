import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money.dart';
import '../../../domain/entities/producto.dart';
import '../../providers/providers.dart';
import '../../widgets/catalogo_origen.dart';
import '../../widgets/common.dart';

// ----------------------------------------------------------------- Lista

class ProductosScreen extends ConsumerStatefulWidget {
  const ProductosScreen({super.key});

  @override
  ConsumerState<ProductosScreen> createState() => _ProductosScreenState();
}

class _ProductosScreenState extends ConsumerState<ProductosScreen> {
  String _filtro = '';

  Future<void> _ajustar(Producto p) async {
    final actualizado = await showDialog<Producto>(
      context: context,
      builder: (_) => AjusteStockDialog(producto: p),
    );
    if (actualizado != null && mounted) {
      ref.invalidate(productosProvider);
      showInfoSnackBar(
        context,
        'Stock de ${actualizado.descripcion}: ${actualizado.stock}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final productos = ref.watch(productosProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Productos'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SearchBar(
              hintText: 'Buscar por descripción o código',
              leading: const Icon(Icons.search),
              onChanged: (v) => setState(() => _filtro = v.trim().toLowerCase()),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final creado = await Navigator.of(context).push<Producto>(
            MaterialPageRoute(builder: (_) => const ProductoFormScreen()),
          );
          if (creado != null) ref.invalidate(productosProvider);
        },
        icon: const Icon(Icons.add),
        label: const Text('Nuevo'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(productosProvider.future),
        child: AsyncValueView<List<Producto>>(
          value: productos,
          onRetry: () => ref.invalidate(productosProvider),
          data: (lista) {
            final filtrados = lista
                .where(
                  (p) =>
                      _filtro.isEmpty ||
                      p.descripcion.toLowerCase().contains(_filtro) ||
                      (p.codigo ?? '').toLowerCase().contains(_filtro),
                )
                .toList();
            if (filtrados.isEmpty) {
              return ListView(
                children: const [
                  SizedBox(height: 120),
                  EmptyView(
                    icon: Icons.inventory_2_outlined,
                    message: 'Sin productos',
                  ),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.only(bottom: 88),
              // Fila 0: aviso del origen del catálogo (Almacén o local).
              itemCount: filtrados.length + 1,
              separatorBuilder: (_, i) =>
                  i == 0 ? const SizedBox.shrink() : const Divider(height: 1),
              itemBuilder: (context, i) => i == 0
                  ? CatalogoOrigenBanner(productos: lista)
                  : _ProductoTile(
                      producto: filtrados[i - 1],
                      onAjustar: () => _ajustar(filtrados[i - 1]),
                    ),
            );
          },
        ),
      ),
    );
  }
}

class _ProductoTile extends StatelessWidget {
  const _ProductoTile({required this.producto, required this.onAjustar});

  final Producto producto;
  final VoidCallback onAjustar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = producto;
    final stockColor = p.stock <= 0
        ? theme.colorScheme.error
        : (p.stock < 5 ? Colors.orange : theme.colorScheme.primary);
    return ListTile(
      title: Text(
        p.descripcion,
        style: p.activo
            ? null
            : const TextStyle(decoration: TextDecoration.lineThrough),
      ),
      subtitle: Text(
        [
          if (p.codigo != null) p.codigo!,
          formatMoney(p.precio),
          if (!p.activo) 'INACTIVO',
          if (!p.gravadoIgv) 'Exonerado IGV',
        ].join(' · '),
      ),
      leading: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${p.stock}',
            style: theme.textTheme.titleMedium
                ?.copyWith(color: stockColor, fontWeight: FontWeight.bold),
          ),
          Text('stock', style: theme.textTheme.labelSmall),
        ],
      ),
      trailing: IconButton(
        tooltip: 'Ajustar stock',
        icon: const Icon(Icons.tune),
        onPressed: onAjustar,
      ),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => _ProductoDetalle(producto: p),
      ),
    );
  }
}

class _ProductoDetalle extends StatelessWidget {
  const _ProductoDetalle({required this.producto});

  final Producto producto;

  @override
  Widget build(BuildContext context) {
    final p = producto;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(p.descripcion, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        InfoRow(label: 'ID', value: '${p.id}'),
        InfoRow(label: 'Código (SKU)', value: p.codigo ?? '—'),
        InfoRow(label: 'Precio', value: formatMoney(p.precio)),
        InfoRow(label: 'Stock', value: '${p.stock}'),
        InfoRow(label: 'Activo', value: p.activo ? 'Sí' : 'No'),
        InfoRow(label: 'Gravado IGV', value: p.gravadoIgv ? 'Sí' : 'No'),
        InfoRow(
          label: 'Tasa IGV propia',
          value: p.productoIgvRate == null
              ? 'Tasa global'
              : formatRateAsPercent(p.productoIgvRate!),
        ),
        InfoRow(label: 'ISC', value: '${p.iscRate.toStringAsFixed(2)} %'),
        InfoRow(
          label: 'ICBPER por unidad',
          value: formatMoney(p.icbperUnit),
        ),
        InfoRow(label: 'ICBPER gravado', value: p.icbperGravado ? 'Sí' : 'No'),
        InfoRow(label: 'Ref. almacén', value: p.almacenProductoRef ?? '—'),
      ],
    );
  }
}

// --------------------------------------------------------- Ajuste stock

class AjusteStockDialog extends ConsumerStatefulWidget {
  const AjusteStockDialog({super.key, required this.producto});

  final Producto producto;

  @override
  ConsumerState<AjusteStockDialog> createState() => _AjusteStockDialogState();
}

class _AjusteStockDialogState extends ConsumerState<AjusteStockDialog> {
  final _formKey = GlobalKey<FormState>();
  final _delta = TextEditingController();
  final _motivo = TextEditingController(text: 'AJUSTE');
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _delta.dispose();
    _motivo.dispose();
    super.dispose();
  }

  int? get _deltaValue => int.tryParse(_delta.text.trim());

  Future<void> _enviar() async {
    if (!_formKey.currentState!.validate()) return;
    final ajuste = AjusteStock(delta: _deltaValue!, motivo: _motivo.text.trim());
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final actualizado = await ref
          .read(productoRepositoryProvider)
          .ajustarStock(widget.producto.id, ajuste);
      if (mounted) Navigator.of(context).pop(actualizado);
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _enviando = false;
          _error = mensajeDeError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.producto;
    final delta = _deltaValue;
    final resultante = delta == null ? null : p.stock + delta;
    return AlertDialog(
      title: Text('Ajustar stock\n${p.descripcion}'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Stock actual: ${p.stock}'),
            const SizedBox(height: 12),
            TextFormField(
              controller: _delta,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Cantidad (+ ingreso / − salida)',
                hintText: 'p. ej. 10 o -3',
              ),
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^-?\d{0,7}')),
              ],
              onChanged: (_) => setState(() {}),
              validator: (v) {
                final d = int.tryParse(v?.trim() ?? '');
                if (d == null) return 'Ingresa un entero';
                if (d == 0) return 'No puede ser 0';
                if (p.stock + d < 0) return 'El stock quedaría negativo';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _motivo,
              maxLength: AjusteStock.motivoMaxLength,
              decoration: const InputDecoration(labelText: 'Motivo'),
              validator: (v) =>
                  AjusteStock(delta: 1, motivo: v ?? '').validar(),
            ),
            if (resultante != null && delta != 0)
              Text(
                'Stock resultante: $resultante',
                style: TextStyle(
                  color: resultante < 0
                      ? Theme.of(context).colorScheme.error
                      : null,
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _enviando ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _enviando ? null : _enviar,
          child: _enviando
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Aplicar'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Alta

final _precioRegex = RegExp(r'^\d{1,8}(\.\d{1,2})?$');
final _porcentajeRegex = RegExp(r'^\d{1,3}(\.\d{1,2})?$');

class ProductoFormScreen extends ConsumerStatefulWidget {
  const ProductoFormScreen({super.key});

  @override
  ConsumerState<ProductoFormScreen> createState() => _ProductoFormScreenState();
}

class _ProductoFormScreenState extends ConsumerState<ProductoFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _codigo = TextEditingController();
  final _descripcion = TextEditingController();
  final _precio = TextEditingController();
  final _stock = TextEditingController(text: '0');
  final _igvPct = TextEditingController();
  final _iscPct = TextEditingController(text: '0');
  final _icbper = TextEditingController(text: '0');
  final _almacenRef = TextEditingController();
  bool _gravadoIgv = true;
  bool _icbperGravado = true;
  bool _enviando = false;

  @override
  void dispose() {
    for (final c in [
      _codigo,
      _descripcion,
      _precio,
      _stock,
      _igvPct,
      _iscPct,
      _icbper,
      _almacenRef,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _texto(String? v, int max, {bool requerido = true}) {
    final t = v?.trim() ?? '';
    if (requerido && t.isEmpty) return 'Obligatorio';
    if (t.length > max) return 'Máximo $max caracteres';
    return null;
  }

  String? _monto(String? v, {bool permitirCero = false, bool requerido = true}) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return requerido ? 'Obligatorio' : null;
    if (!_precioRegex.hasMatch(t)) return 'Número con hasta 2 decimales';
    if (!permitirCero && Decimal.parse(t) <= Decimal.zero) {
      return 'Debe ser mayor que 0';
    }
    return null;
  }

  String? _porcentaje(String? v, {bool requerido = true}) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return requerido ? 'Obligatorio' : null;
    if (!_porcentajeRegex.hasMatch(t)) return 'Porcentaje con hasta 2 decimales';
    if (Decimal.parse(t) > Decimal.fromInt(100)) return 'Máximo 100';
    return null;
  }

  static Decimal _decimalOCero(String text) {
    final t = text.trim();
    return t.isEmpty ? Decimal.zero : Decimal.parse(t);
  }

  Decimal? _igvFraccion() {
    final t = _igvPct.text.trim();
    if (t.isEmpty) return null;
    // 18 → 0.18 (la API espera fracción con hasta 4 decimales).
    return (Decimal.parse(t) / Decimal.fromInt(100)).toDecimal();
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) {
      showInfoSnackBar(
        context,
        'Revisa los campos marcados (también en "Impuestos avanzados")',
      );
      return;
    }
    setState(() => _enviando = true);
    try {
      final creado = await ref.read(productoRepositoryProvider).crear(
            NuevoProducto(
              codigo: _codigo.text,
              descripcion: _descripcion.text,
              precio: Decimal.parse(_precio.text.trim()),
              stock: int.parse(_stock.text.trim()),
              gravadoIgv: _gravadoIgv,
              productoIgvRate: _gravadoIgv ? _igvFraccion() : null,
              iscRate: _decimalOCero(_iscPct.text),
              icbperUnit: _decimalOCero(_icbper.text),
              icbperGravado: _icbperGravado,
              almacenProductoRef: _almacenRef.text,
            ),
          );
      if (!mounted) return;
      showInfoSnackBar(context, 'Producto "${creado.descripcion}" creado');
      Navigator.of(context).pop(creado);
    } on Exception catch (e) {
      if (mounted) {
        await showErrorDialog(context, e, title: 'No se creó el producto');
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const decimalKeyboard = TextInputType.numberWithOptions(decimal: true);
    final decimalFormatter =
        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));
    return Scaffold(
      appBar: AppBar(title: const Text('Nuevo producto')),
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _codigo,
              decoration: const InputDecoration(labelText: 'Código (SKU) *'),
              textCapitalization: TextCapitalization.characters,
              validator: (v) => _texto(v, 50),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _descripcion,
              decoration: const InputDecoration(labelText: 'Descripción *'),
              validator: (v) => _texto(v, 150),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _precio,
                    decoration: const InputDecoration(
                      labelText: 'Precio *',
                      prefixText: 'S/ ',
                    ),
                    keyboardType: decimalKeyboard,
                    inputFormatters: [decimalFormatter],
                    validator: _monto,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _stock,
                    decoration:
                        const InputDecoration(labelText: 'Stock inicial'),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    validator: (v) => int.tryParse(v?.trim() ?? '') == null
                        ? 'Entero ≥ 0'
                        : null,
                  ),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Gravado con IGV'),
              value: _gravadoIgv,
              onChanged: (v) => setState(() => _gravadoIgv = v),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              maintainState: true,
              title: const Text('Impuestos avanzados'),
              subtitle: const Text('IGV propio, ISC, ICBPER, almacén'),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                if (_gravadoIgv)
                  TextFormField(
                    controller: _igvPct,
                    decoration: const InputDecoration(
                      labelText: 'Tasa IGV propia (%)',
                      helperText: 'Vacío = tasa global (18 %)',
                      suffixText: '%',
                    ),
                    keyboardType: decimalKeyboard,
                    inputFormatters: [decimalFormatter],
                    validator: (v) => _porcentaje(v, requerido: false),
                  ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _iscPct,
                  decoration: const InputDecoration(
                    labelText: 'ISC (%)',
                    suffixText: '%',
                  ),
                  keyboardType: decimalKeyboard,
                  inputFormatters: [decimalFormatter],
                  validator: (v) => _porcentaje(v, requerido: false),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _icbper,
                  decoration: const InputDecoration(
                    labelText: 'ICBPER por unidad',
                    prefixText: 'S/ ',
                    helperText: 'Impuesto a bolsas plásticas (monto fijo)',
                  ),
                  keyboardType: decimalKeyboard,
                  inputFormatters: [decimalFormatter],
                  validator: (v) =>
                      _monto(v, permitirCero: true, requerido: false),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('ICBPER gravado'),
                  value: _icbperGravado,
                  onChanged: (v) => setState(() => _icbperGravado = v),
                ),
                TextFormField(
                  controller: _almacenRef,
                  decoration: const InputDecoration(
                    labelText: 'Referencia de almacén',
                  ),
                  validator: (v) => _texto(v, 100, requerido: false),
                ),
              ],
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
              label: const Text('Crear producto'),
            ),
          ],
        ),
      ),
    );
  }
}
