import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/producto.dart';
import '../providers/providers.dart';

/// Aviso de dónde viene el catálogo de `GET /productos` (header
/// X-Catalogo-Origen, o el `origen` de cada producto):
/// - `almacen`: del servicio de Almacén (precio, stock y estado se gestionan allí).
/// - `almacen-mock`: del Almacén SIMULADO de facturacion-api (datos de prueba).
/// - `local`: de la tabla de facturación (Almacén no configurado o no disponible).
/// No muestra nada si el backend no informa el origen.
class CatalogoOrigenBanner extends ConsumerWidget {
  const CatalogoOrigenBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final origen = ref.watch(catalogoProvider).valueOrNull?.origen;
    if (origen == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final (IconData icono, Color fondo, String texto) = switch (origen) {
      Producto.origenAlmacen => (
          Icons.warehouse_outlined,
          theme.colorScheme.primaryContainer,
          'Catálogo del Almacén: precio, stock y estado se gestionan allí.',
        ),
      Catalogo.origenAlmacenSimulado => (
          Icons.science_outlined,
          theme.colorScheme.tertiaryContainer,
          'Catálogo del Almacén simulado: precios y stock de prueba, '
              'no del Almacén real.',
        ),
      _ => (
          Icons.storage_outlined,
          theme.colorScheme.surfaceContainerHighest,
          'Catálogo local de facturación (Almacén no configurado o no disponible).',
        ),
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icono, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(texto, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}
