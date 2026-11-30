import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money.dart';
import '../../../domain/entities/factura.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';
import 'factura_detail_screen.dart';
import 'nueva_factura_screen.dart';

/// Historial local: la API no tiene `GET /facturas`, así que se listan los
/// comprobantes emitidos desde este dispositivo (y se puede abrir otro por ID).
class FacturasScreen extends ConsumerWidget {
  const FacturasScreen({super.key});

  void _abrir(BuildContext context, int id) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => FacturaDetailScreen(facturaId: id),
        ),
      );

  Future<void> _abrirPorId(BuildContext context) async {
    final ctrl = TextEditingController();
    final id = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Abrir comprobante por ID'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: 'ID interno'),
          onSubmitted: (v) => Navigator.of(context).pop(int.tryParse(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(int.tryParse(ctrl.text)),
            child: const Text('Abrir'),
          ),
        ],
      ),
    );
    // El controller no se dispone aquí: el diálogo aún lo usa durante la
    // animación de cierre y no tiene listeners propios que liberar.
    if (id != null && id > 0 && context.mounted) _abrir(context, id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historial = ref.watch(facturaHistoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Comprobantes'),
        actions: [
          IconButton(
            tooltip: 'Abrir por ID',
            icon: const Icon(Icons.manage_search),
            onPressed: () => _abrirPorId(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const NuevaFacturaScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Nueva'),
      ),
      body: historial.isEmpty
          ? const EmptyView(
              icon: Icons.receipt_long_outlined,
              message: 'Aún no emitiste comprobantes desde este dispositivo.\n'
                  'La API no ofrece un listado general (GET /facturas), '
                  'por eso aquí solo aparecen los creados en la app.',
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: historial.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final r = historial[i];
                return Dismissible(
                  key: ValueKey(r.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: Theme.of(context).colorScheme.errorContainer,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 24),
                    child: const Icon(Icons.delete_outline),
                  ),
                  onDismissed: (_) {
                    ref.read(facturaHistoryProvider.notifier).eliminar(r.id);
                    showInfoSnackBar(
                      context,
                      '${r.titulo} quitado del historial local '
                      '(no se borra en el servidor)',
                    );
                  },
                  child: ListTile(
                    leading: Icon(
                      r.tipoComprobante == TipoComprobante.factura.code
                          ? Icons.request_quote_outlined
                          : Icons.receipt_outlined,
                    ),
                    title: Text(r.titulo),
                    subtitle: Text(
                      '${r.tipoComprobante} · ${formatFecha(r.fecha)}',
                    ),
                    trailing: Text(
                      formatMoney(r.total, moneda: r.moneda),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    onTap: () => _abrir(context, r.id),
                  ),
                );
              },
            ),
    );
  }
}
