import 'package:flutter/material.dart';

import '../../domain/entities/producto.dart';

/// Aviso de dónde viene el catálogo de `GET /productos`:
/// - `almacen`: del servicio de Almacén (precio, stock y estado se gestionan allí).
/// - `local`: de la tabla de facturación (Almacén no configurado o no disponible).
/// No muestra nada si el backend no informa el origen.
class CatalogoOrigenBanner extends StatelessWidget {
  const CatalogoOrigenBanner({super.key, required this.productos});

  final List<Producto> productos;

  @override
  Widget build(BuildContext context) {
    final origen = origenCatalogo(productos);
    if (origen == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final deAlmacen = origen == Producto.origenAlmacen;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: deAlmacen
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            deAlmacen ? Icons.warehouse_outlined : Icons.storage_outlined,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              deAlmacen
                  ? 'Catálogo del Almacén: precio, stock y estado se gestionan allí.'
                  : 'Catálogo local de facturación (Almacén no configurado o no disponible).',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
