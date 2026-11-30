import 'package:decimal/decimal.dart';

class Producto {
  const Producto({
    required this.id,
    required this.descripcion,
    required this.precio,
    required this.stock,
    required this.activo,
    required this.gravadoIgv,
    required this.iscRate,
    required this.icbperUnit,
    required this.icbperGravado,
    this.codigo,
    this.productoIgvRate,
    this.almacenProductoRef,
    this.origen,
  });

  static const origenAlmacen = 'almacen';
  static const origenLocal = 'local';

  final int id;

  /// SKU.
  final String? codigo;
  final String descripcion;
  final Decimal precio;
  final int stock;
  final bool activo;
  final bool gravadoIgv;

  /// Override de IGV como fracción (0.18 = 18 %). Null = tasa global.
  final Decimal? productoIgvRate;

  /// ISC como porcentaje 0-100.
  final Decimal iscRate;

  /// ICBPER: monto fijo por unidad.
  final Decimal icbperUnit;
  final bool icbperGravado;
  final String? almacenProductoRef;

  /// De dónde salió en `GET /productos`: `almacen` (servicio de Almacén) o
  /// `local` (tabla de facturación). Null si el backend no lo informa.
  final String? origen;

  bool get disponible => activo && stock > 0;

  bool get vieneDeAlmacen => origen == origenAlmacen;

  Producto copyWith({int? stock}) => Producto(
        id: id,
        codigo: codigo,
        descripcion: descripcion,
        precio: precio,
        stock: stock ?? this.stock,
        activo: activo,
        gravadoIgv: gravadoIgv,
        productoIgvRate: productoIgvRate,
        iscRate: iscRate,
        icbperUnit: icbperUnit,
        icbperGravado: icbperGravado,
        almacenProductoRef: almacenProductoRef,
        origen: origen,
      );
}

/// Resultado de `GET /productos`: productos y origen del catálogo.
class Catalogo {
  const Catalogo({required this.productos, this.origenHeader});

  /// `almacen-mock` (header X-Catalogo-Origen): el backend usa el almacén
  /// simulado (ALMACEN_MODO=mock, o de respaldo si el real no responde).
  static const origenAlmacenSimulado = 'almacen-mock';

  final List<Producto> productos;

  /// Valor del header `X-Catalogo-Origen` (almacen | almacen-mock | local),
  /// null si el backend no lo envía.
  final String? origenHeader;

  /// Origen efectivo: el header si viene; si no, deducido de los productos.
  String? get origen {
    final h = origenHeader?.trim().toLowerCase();
    if (h != null && h.isNotEmpty) return h;
    return origenCatalogo(productos);
  }
}

/// Origen del catálogo completo: `almacen` si algún producto vino del
/// servicio de Almacén (el backend devuelve solo esos cuando responde),
/// `local` si todos son locales, null si el backend no informa el origen.
String? origenCatalogo(List<Producto> productos) {
  if (productos.any((p) => p.vieneDeAlmacen)) return Producto.origenAlmacen;
  if (productos.isNotEmpty && productos.every((p) => p.origen == Producto.origenLocal)) {
    return Producto.origenLocal;
  }
  return null;
}

/// Datos para `POST /productos`.
class NuevoProducto {
  NuevoProducto({
    required this.codigo,
    required this.descripcion,
    required this.precio,
    this.stock = 0,
    this.gravadoIgv = true,
    this.productoIgvRate,
    Decimal? iscRate,
    Decimal? icbperUnit,
    this.icbperGravado = true,
    this.almacenProductoRef,
  })  : iscRate = iscRate ?? Decimal.zero,
        icbperUnit = icbperUnit ?? Decimal.zero;

  final String codigo;
  final String descripcion;
  final Decimal precio;
  final int stock;
  final bool gravadoIgv;
  final Decimal? productoIgvRate;
  final Decimal iscRate;
  final Decimal icbperUnit;
  final bool icbperGravado;
  final String? almacenProductoRef;
}

/// Datos para `POST /productos/{id}/ajustar-stock`.
class AjusteStock {
  const AjusteStock({required this.delta, this.motivo = 'AJUSTE'});

  static const motivoMaxLength = 50;

  /// Positivo = ingreso, negativo = salida/merma. Nunca 0.
  final int delta;
  final String motivo;

  /// Mensaje de error o null si el ajuste es válido.
  String? validar() {
    if (delta == 0) return 'El ajuste no puede ser 0';
    final m = motivo.trim();
    if (m.isEmpty) return 'Ingresa un motivo';
    if (m.length > motivoMaxLength) {
      return 'El motivo admite hasta $motivoMaxLength caracteres';
    }
    return null;
  }
}
