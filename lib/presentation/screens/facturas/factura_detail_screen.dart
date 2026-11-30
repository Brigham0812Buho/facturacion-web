import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money.dart';
import '../../../domain/entities/factura.dart';
import '../../../domain/entities/producto.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/sunat_badge.dart';

class FacturaDetailScreen extends ConsumerStatefulWidget {
  const FacturaDetailScreen({super.key, required this.facturaId, this.inicial});

  final int facturaId;

  /// Respuesta del `POST /facturas`, para mostrarla sin esperar el GET.
  final Factura? inicial;

  @override
  ConsumerState<FacturaDetailScreen> createState() =>
      _FacturaDetailScreenState();
}

class _FacturaDetailScreenState extends ConsumerState<FacturaDetailScreen> {
  bool _enviando = false;
  bool _registrando = false;

  /// Estado en Almacén, por prioridad:
  /// 1. el resultado del último reintento hecho en esta pantalla;
  /// 2. el que devuelve el servidor (`almacen` en GET/POST /facturas);
  /// 3. el historial local, solo para facturas emitidas antes de que el
  ///    backend lo guardara (llegan con `almacen: null`).
  VentaAlmacen? _almacenReintento;
  VentaAlmacen? _almacenHistorial;

  @override
  void initState() {
    super.initState();
    for (final r in ref.read(facturaHistoryProvider)) {
      if (r.id == widget.facturaId) {
        _almacenHistorial = r.almacen;
        break;
      }
    }
  }

  VentaAlmacen? _almacenDe(Factura factura) =>
      _almacenReintento ?? factura.almacen ?? _almacenHistorial;

  Future<void> _reintentarAlmacen() async {
    setState(() => _registrando = true);
    final historial = ref.read(facturaHistoryProvider.notifier);
    try {
      final venta = await ref
          .read(facturaRepositoryProvider)
          .registrarEnAlmacen(widget.facturaId);
      await historial.actualizarAlmacen(widget.facturaId, venta);
      if (!mounted) return;
      setState(() => _almacenReintento = venta);
      ref.invalidate(facturaProvider(widget.facturaId));
      showInfoSnackBar(
        context,
        'Almacén: ${venta.estadoRaw}${venta.mensaje == null ? '' : ' · ${venta.mensaje}'}',
      );
    } on Exception catch (e) {
      if (mounted) {
        await showErrorDialog(context, e, title: 'No se pudo registrar en almacén');
      }
    } finally {
      if (mounted) setState(() => _registrando = false);
    }
  }

  Future<void> _reenviar() async {
    setState(() => _enviando = true);
    try {
      final s = await ref
          .read(facturaRepositoryProvider)
          .enviarASunat(widget.facturaId);
      if (!mounted) return;
      ref.invalidate(facturaProvider(widget.facturaId));
      showInfoSnackBar(
        context,
        'SUNAT: ${s.estadoRaw}'
        '${s.descripcion == null ? '' : ' · ${s.descripcion}'}',
      );
    } on Exception catch (e) {
      if (mounted) {
        // Aunque falle (p. ej. ALREADY_SENT), el estado pudo cambiar.
        ref.invalidate(facturaProvider(widget.facturaId));
        await showErrorDialog(context, e, title: 'No se pudo enviar a SUNAT');
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _verXml(Factura factura) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _XmlScreen(
            facturaId: factura.id,
            titulo: factura.sunat?.nombreArchivo ?? factura.titulo,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final facturaAsync = ref.watch(facturaProvider(widget.facturaId));
    final factura = facturaAsync.valueOrNull ?? widget.inicial;

    return Scaffold(
      appBar: AppBar(
        title: Text(factura?.titulo ?? 'Comprobante #${widget.facturaId}'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(facturaProvider(widget.facturaId)),
          ),
        ],
      ),
      body: factura == null
          ? AsyncValueView<Factura>(
              value: facturaAsync,
              onRetry: () => ref.invalidate(facturaProvider(widget.facturaId)),
              data: (_) => const SizedBox.shrink(),
            )
          : RefreshIndicator(
              onRefresh: () =>
                  ref.refresh(facturaProvider(widget.facturaId).future),
              child: _Contenido(
                factura: factura,
                cargando: facturaAsync.isLoading,
                enviando: _enviando,
                onReenviar: _reenviar,
                onVerXml: () => _verXml(factura),
                almacen: _almacenDe(factura),
                registrandoAlmacen: _registrando,
                onReintentarAlmacen: _reintentarAlmacen,
              ),
            ),
    );
  }
}

class _Contenido extends ConsumerWidget {
  const _Contenido({
    required this.factura,
    required this.cargando,
    required this.enviando,
    required this.onReenviar,
    required this.onVerXml,
    required this.almacen,
    required this.registrandoAlmacen,
    required this.onReintentarAlmacen,
  });

  final Factura factura;
  final bool cargando;
  final bool enviando;
  final VoidCallback onReenviar;
  final VoidCallback onVerXml;
  final VentaAlmacen? almacen;
  final bool registrandoAlmacen;
  final VoidCallback onReintentarAlmacen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final f = factura;
    final cliente = ref.watch(clienteProvider(f.clienteId)).valueOrNull;
    final productos = ref.watch(productosProvider).valueOrNull ?? const [];
    final porId = {for (final p in productos) p.id: p};
    String money(Decimal d) => formatMoney(d, moneda: f.moneda);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (cargando) const LinearProgressIndicator(),

        // ---- Cabecera
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(f.titulo, style: theme.textTheme.titleLarge),
                    ),
                    Chip(label: Text(f.tipoComprobante)),
                  ],
                ),
                const SizedBox(height: 8),
                InfoRow(label: 'ID interno', value: '${f.id}'),
                InfoRow(label: 'Serie', value: f.serie ?? '—'),
                InfoRow(label: 'Número', value: f.numero ?? '—'),
                InfoRow(label: 'Fecha', value: formatFecha(f.fecha)),
                InfoRow(label: 'Estado', value: f.estado),
                InfoRow(label: 'Moneda', value: f.moneda),
                InfoRow(
                  label: 'Cliente',
                  value: cliente == null
                      ? '#${f.clienteId}'
                      : '${cliente.nombre}\n${cliente.documentoLabel}',
                ),
                if (f.notas != null && f.notas!.isNotEmpty)
                  InfoRow(label: 'Notas', value: f.notas!),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // ---- Ítems
        Text('Ítems', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        for (final item in f.items)
          _ItemTile(item: item, producto: porId[item.productoId], money: money),
        const SizedBox(height: 12),

        // ---- Totales
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                InfoRow(label: 'Subtotal', value: money(f.subtotal)),
                InfoRow(label: 'IGV', value: money(f.igv)),
                if (f.isc != Decimal.zero)
                  InfoRow(label: 'ISC', value: money(f.isc)),
                if (f.icbper != Decimal.zero)
                  InfoRow(label: 'ICBPER', value: money(f.icbper)),
                const Divider(),
                InfoRow(label: 'Total', value: money(f.total), emphasize: true),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // ---- Almacén (solo si se conoce el resultado del registro)
        if (almacen != null) ...[
          _AlmacenCard(
            venta: almacen!,
            registrando: registrandoAlmacen,
            onReintentar: onReintentarAlmacen,
          ),
          const SizedBox(height: 12),
        ],

        // ---- SUNAT
        _SunatCard(
          sunat: f.sunat,
          enviando: enviando,
          onReenviar: onReenviar,
          onVerXml: onVerXml,
        ),
      ],
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.item,
    required this.producto,
    required this.money,
  });

  final FacturaItem item;
  final Producto? producto;
  final String Function(Decimal) money;

  @override
  Widget build(BuildContext context) {
    final impuestos = [
      'IGV ${money(item.igv)}',
      if (item.isc != Decimal.zero) 'ISC ${money(item.isc)}',
      if (item.icbper != Decimal.zero) 'ICBPER ${money(item.icbper)}',
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(producto?.descripcion ?? 'Producto #${item.productoId}'),
      subtitle: Text(
        '${item.cantidad} × ${money(item.precioUnitario)}\n$impuestos',
      ),
      isThreeLine: true,
      trailing: Text(
        money(item.importe),
        style: Theme.of(context).textTheme.titleSmall,
      ),
    );
  }
}

class _SunatCard extends ConsumerWidget {
  const _SunatCard({
    required this.sunat,
    required this.enviando,
    required this.onReenviar,
    required this.onVerXml,
  });

  final SunatInfo? sunat;
  final bool enviando;
  final VoidCallback onReenviar;
  final VoidCallback onVerXml;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final s = sunat;
    // SIMULADO también se puede enviar si el modo actual ya va a SUNAT.
    final modoEnvia =
        ref.watch(sunatConfigProvider).valueOrNull?.enviaASunat ?? false;
    final puedeReenviar =
        s != null && s.estado.permiteReenvioCon(modoEnviaASunat: modoEnvia);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('SUNAT', style: theme.textTheme.titleMedium),
                const Spacer(),
                if (s != null) SunatBadge(estado: s.estado, label: s.estadoRaw),
              ],
            ),
            const SizedBox(height: 8),
            if (s == null)
              const Text(
                'Sin información SUNAT para este comprobante '
                '(el backend no la devolvió).',
              )
            else ...[
              Text(
                _explicacion(s.estado),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              if (s.entorno != null) InfoRow(label: 'Entorno', value: s.entorno!),
              InfoRow(
                label: 'Código respuesta',
                value: s.codigoRespuesta ?? '—',
              ),
              InfoRow(label: 'Descripción', value: s.descripcion ?? '—'),
              InfoRow(label: 'Intentos', value: '${s.intentos}'),
              if (s.ultimoEnvio != null)
                InfoRow(
                  label: 'Último envío',
                  value: formatFecha(s.ultimoEnvio),
                ),
              if (s.nombreArchivo != null)
                InfoRow(label: 'Archivo', value: s.nombreArchivo!),
              if (s.hash != null) InfoRow(label: 'Hash', value: s.hash!),
              InfoRow(
                label: 'XML / CDR',
                value: '${s.tieneXml ? 'XML ✓' : 'sin XML'} · '
                    '${s.tieneCdr ? 'CDR ✓' : 'sin CDR'}',
              ),
              if (s.observaciones.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Observaciones', style: theme.textTheme.labelLarge),
                for (final o in s.observaciones)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('• $o'),
                  ),
              ],
              for (final e in s.extra.entries)
                if (e.value != null && e.value is! Map && e.value is! List)
                  InfoRow(label: e.key, value: '${e.value}'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  if (puedeReenviar)
                    FilledButton.icon(
                      onPressed: enviando ? null : onReenviar,
                      icon: enviando
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_upload_outlined),
                      label: const Text('Reenviar a SUNAT'),
                    ),
                  if (s.tieneXml)
                    OutlinedButton.icon(
                      onPressed: onVerXml,
                      icon: const Icon(Icons.code),
                      label: const Text('Ver XML firmado'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _explicacion(SunatEstado estado) => switch (estado) {
        SunatEstado.pendiente => 'Aún no se envió a SUNAT.',
        SunatEstado.simulado =>
          'XML generado y firmado en modo simulación (no se envió).',
        SunatEstado.aceptado => 'Aceptado por SUNAT (CDR 0).',
        SunatEstado.observado =>
          'Aceptado con observaciones (CDR ≥ 4000).',
        SunatEstado.rechazado =>
          'Rechazado por SUNAT: hay que emitir otro comprobante.',
        SunatEstado.error =>
          'No llegó a SUNAT o devolvió una excepción: se puede reenviar.',
        SunatEstado.desconocido => 'Estado no reconocido por la app.',
      };
}

class _AlmacenCard extends StatelessWidget {
  const _AlmacenCard({
    required this.venta,
    required this.registrando,
    required this.onReintentar,
  });

  final VentaAlmacen venta;
  final bool registrando;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (IconData icono, Color color, String texto) = switch (venta.estado) {
      EstadoVentaAlmacen.registrada =>
        (Icons.inventory, Colors.green, 'Stock descontado en el Almacén.'),
      EstadoVentaAlmacen.pendiente => (
          Icons.schedule,
          Colors.orange,
          'El Almacén no respondió: el stock aún no se descontó allí.',
        ),
      EstadoVentaAlmacen.rechazada =>
        (Icons.block, theme.colorScheme.error, 'El Almacén rechazó la venta.'),
      EstadoVentaAlmacen.noAplica => (
          Icons.remove_circle_outline,
          Colors.blueGrey,
          'No aplica (Almacén no configurado o productos locales).',
        ),
      EstadoVentaAlmacen.desconocido =>
        (Icons.help_outline, Colors.grey, 'Estado no reconocido por la app.'),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Almacén', style: theme.textTheme.titleMedium),
                const Spacer(),
                Chip(
                  avatar: Icon(icono, size: 18, color: color),
                  label: Text(venta.estadoRaw),
                  side: BorderSide(color: color),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(texto, style: theme.textTheme.bodySmall),
            if (venta.mensaje != null) ...[
              const SizedBox(height: 4),
              Text(venta.mensaje!),
            ],
            if (venta.intentos > 0 || venta.ultimoIntento != null) ...[
              const SizedBox(height: 4),
              Text(
                [
                  if (venta.intentos > 0)
                    venta.intentos == 1 ? '1 intento' : '${venta.intentos} intentos',
                  if (venta.ultimoIntento != null)
                    'último intento ${formatFecha(venta.ultimoIntento)}',
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (venta.estado.permiteReintento) ...[
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: registrando ? null : onReintentar,
                icon: registrando
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync),
                label: const Text('Reintentar registro en almacén'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Muestra el XML UBL firmado (`GET /facturas/{id}/sunat/xml`).
class _XmlScreen extends ConsumerStatefulWidget {
  const _XmlScreen({required this.facturaId, required this.titulo});

  final int facturaId;
  final String titulo;

  @override
  ConsumerState<_XmlScreen> createState() => _XmlScreenState();
}

class _XmlScreenState extends ConsumerState<_XmlScreen> {
  late Future<String> _xml;

  @override
  void initState() {
    super.initState();
    _xml = ref.read(facturaRepositoryProvider).xmlFirmado(widget.facturaId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.titulo),
        actions: [
          FutureBuilder<String>(
            future: _xml,
            builder: (context, snap) => IconButton(
              tooltip: 'Copiar',
              icon: const Icon(Icons.copy),
              onPressed: snap.hasData
                  ? () {
                      Clipboard.setData(ClipboardData(text: snap.data!));
                      showInfoSnackBar(context, 'XML copiado');
                    }
                  : null,
            ),
          ),
        ],
      ),
      body: FutureBuilder<String>(
        future: _xml,
        builder: (context, snap) {
          if (snap.hasError) {
            return ErrorView(
              error: snap.error!,
              onRetry: () => setState(() {
                _xml = ref
                    .read(facturaRepositoryProvider)
                    .xmlFirmado(widget.facturaId);
              }),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              snap.data!,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          );
        },
      ),
    );
  }
}
