import 'package:flutter/material.dart';

import '../../domain/entities/factura.dart';

class SunatBadge extends StatelessWidget {
  const SunatBadge({super.key, required this.estado, this.label});

  final SunatEstado estado;

  /// Texto a mostrar (por defecto el código del estado).
  final String? label;

  static (Color, IconData) estilo(SunatEstado estado) => switch (estado) {
        SunatEstado.aceptado => (Colors.green, Icons.verified),
        SunatEstado.observado => (Colors.orange, Icons.report_outlined),
        SunatEstado.rechazado => (Colors.red, Icons.block),
        SunatEstado.error => (Colors.red, Icons.error_outline),
        SunatEstado.pendiente => (Colors.blueGrey, Icons.schedule),
        SunatEstado.simulado => (Colors.indigo, Icons.science_outlined),
        SunatEstado.desconocido => (Colors.grey, Icons.help_outline),
      };

  @override
  Widget build(BuildContext context) {
    final (color, icon) = estilo(estado);
    return Chip(
      avatar: Icon(icon, size: 18, color: color),
      label: Text(label ?? estado.code),
      side: BorderSide(color: color),
      visualDensity: VisualDensity.compact,
    );
  }
}
