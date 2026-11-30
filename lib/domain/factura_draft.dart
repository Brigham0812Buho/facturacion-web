import 'package:decimal/decimal.dart';

import 'entities/cliente.dart';
import 'entities/factura.dart';
import 'entities/producto.dart';

class LineaDraft {
  const LineaDraft({required this.producto, required this.cantidad});

  final Producto producto;
  final int cantidad;

  /// precio × cantidad, sin impuestos (referencial).
  Decimal get importeReferencial =>
      producto.precio * Decimal.fromInt(cantidad);

  bool get excedeStock => cantidad > producto.stock;

  LineaDraft copyWith({int? cantidad}) =>
      LineaDraft(producto: producto, cantidad: cantidad ?? this.cantidad);
}

/// Borrador inmutable de una nueva factura/boleta.
///
/// Los impuestos (IGV, ISC, ICBPER) los calcula el servidor; aquí solo se
/// suma precio × cantidad como referencia antes de emitir.
class FacturaDraft {
  const FacturaDraft({
    this.cliente,
    this.tipo = TipoComprobante.boleta,
    this.lineas = const [],
    this.notas = '',
  });

  static const notasMaxLength = 500;

  final Cliente? cliente;
  final TipoComprobante tipo;
  final List<LineaDraft> lineas;
  final String notas;

  /// Tipo sugerido según el documento: RUC → FACTURA, DNI → BOLETA.
  static TipoComprobante tipoSugerido(Cliente cliente) =>
      cliente.tieneRuc ? TipoComprobante.factura : TipoComprobante.boleta;

  /// FACTURA solo para clientes con RUC; BOLETA siempre.
  static bool tipoPermitido(Cliente? cliente, TipoComprobante tipo) =>
      tipo == TipoComprobante.boleta || (cliente?.tieneRuc ?? false);

  FacturaDraft conCliente(Cliente cliente) => FacturaDraft(
        cliente: cliente,
        tipo: tipoSugerido(cliente),
        lineas: lineas,
        notas: notas,
      );

  FacturaDraft conTipo(TipoComprobante nuevo) {
    if (!tipoPermitido(cliente, nuevo)) return this;
    return _copy(tipo: nuevo);
  }

  FacturaDraft conNotas(String notas) => _copy(notas: notas);

  /// Agrega el producto; si ya estaba, suma la cantidad.
  FacturaDraft agregar(Producto producto, int cantidad) {
    if (cantidad <= 0) return this;
    final idx = lineas.indexWhere((l) => l.producto.id == producto.id);
    final nuevas = [...lineas];
    if (idx >= 0) {
      nuevas[idx] = nuevas[idx].copyWith(cantidad: nuevas[idx].cantidad + cantidad);
    } else {
      nuevas.add(LineaDraft(producto: producto, cantidad: cantidad));
    }
    return _copy(lineas: nuevas);
  }

  /// Cambia la cantidad; 0 o menos elimina la línea.
  FacturaDraft conCantidad(int productoId, int cantidad) {
    if (cantidad <= 0) return quitar(productoId);
    return _copy(
      lineas: [
        for (final l in lineas)
          l.producto.id == productoId ? l.copyWith(cantidad: cantidad) : l,
      ],
    );
  }

  FacturaDraft quitar(int productoId) => _copy(
        lineas: lineas.where((l) => l.producto.id != productoId).toList(),
      );

  Decimal get totalReferencial =>
      lineas.fold(Decimal.zero, (acc, l) => acc + l.importeReferencial);

  /// Problemas que impiden emitir (vacío = se puede enviar).
  List<String> validar() {
    final errores = <String>[];
    if (cliente == null) errores.add('Elige un cliente');
    if (lineas.isEmpty) errores.add('Agrega al menos un producto');
    if (!tipoPermitido(cliente, tipo)) {
      errores.add('FACTURA solo para clientes con RUC; usa BOLETA');
    }
    for (final l in lineas) {
      if (l.cantidad <= 0) {
        errores.add('Cantidad inválida para ${l.producto.descripcion}');
      }
    }
    if (notas.length > notasMaxLength) {
      errores.add('Las notas admiten hasta $notasMaxLength caracteres');
    }
    return errores;
  }

  /// Avisos que no bloquean (el servidor tiene la última palabra).
  List<String> advertencias() => [
        for (final l in lineas)
          if (l.excedeStock)
            '${l.producto.descripcion}: pides ${l.cantidad} y hay ${l.producto.stock} en stock',
        for (final l in lineas)
          if (!l.producto.activo) '${l.producto.descripcion} está inactivo',
      ];

  NuevaFactura toNuevaFactura() {
    final c = cliente;
    if (c == null) throw StateError('Falta el cliente');
    final n = notas.trim();
    return NuevaFactura(
      clienteId: c.id,
      tipoComprobante: tipo,
      items: [
        for (final l in lineas)
          NuevaFacturaItem(productoId: l.producto.id, cantidad: l.cantidad),
      ],
      notas: n.isEmpty ? null : n,
    );
  }

  FacturaDraft _copy({
    TipoComprobante? tipo,
    List<LineaDraft>? lineas,
    String? notas,
  }) =>
      FacturaDraft(
        cliente: cliente,
        tipo: tipo ?? this.tipo,
        lineas: lineas ?? this.lineas,
        notas: notas ?? this.notas,
      );
}
