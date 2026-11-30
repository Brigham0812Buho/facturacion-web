import 'package:decimal/decimal.dart';

enum TipoComprobante {
  factura('FACTURA'),
  boleta('BOLETA');

  const TipoComprobante(this.code);

  final String code;

  static TipoComprobante? fromCode(String? code) {
    for (final t in values) {
      if (t.code == code?.toUpperCase()) return t;
    }
    return null;
  }
}

/// Estados SUNAT que expone el backend. [desconocido] absorbe valores nuevos.
enum SunatEstado {
  pendiente('PENDIENTE'),
  simulado('SIMULADO'),
  aceptado('ACEPTADO'),
  observado('OBSERVADO'),
  rechazado('RECHAZADO'),
  error('ERROR'),
  desconocido('DESCONOCIDO');

  const SunatEstado(this.code);

  final String code;

  static SunatEstado fromCode(String? code) {
    for (final e in values) {
      if (e.code == code?.toUpperCase()) return e;
    }
    return SunatEstado.desconocido;
  }

  /// Se ofrece reenviar cuando no se envió aún o falló el envío.
  bool get permiteReenvio =>
      this == SunatEstado.pendiente || this == SunatEstado.error;

  /// Regla completa del backend (`POST /facturas/{id}/enviar-sunat`):
  /// PENDIENTE o ERROR, o SIMULADO si el modo actual ya envía a SUNAT.
  bool permiteReenvioCon({required bool modoEnviaASunat}) =>
      permiteReenvio || (this == SunatEstado.simulado && modoEnviaASunat);
}

/// Estado del comprobante ante SUNAT (`SunatEstadoOut`).
class SunatInfo {
  const SunatInfo({
    required this.estado,
    required this.estadoRaw,
    this.entorno,
    this.nombreArchivo,
    this.codigoRespuesta,
    this.descripcion,
    this.observaciones = const [],
    this.hash,
    this.intentos = 0,
    this.ultimoEnvio,
    this.tieneXml = false,
    this.tieneCdr = false,
    this.extra = const {},
  });

  final SunatEstado estado;

  /// Valor original recibido (útil si llega un estado que la app no conoce).
  final String estadoRaw;

  /// simulacion | beta | produccion.
  final String? entorno;
  final String? nombreArchivo;
  final String? codigoRespuesta;
  final String? descripcion;
  final List<String> observaciones;
  final String? hash;
  final int intentos;
  final DateTime? ultimoEnvio;
  final bool tieneXml;
  final bool tieneCdr;

  /// Campos que la app todavía no modela.
  final Map<String, Object?> extra;
}

/// Resultado de registrar la venta en el servicio de Almacén
/// (`AlmacenVentaOut`). [desconocido] absorbe estados nuevos.
enum EstadoVentaAlmacen {
  registrada('REGISTRADA'),
  pendiente('PENDIENTE'),
  rechazada('RECHAZADA'),
  noAplica('NO_APLICA'),
  desconocido('DESCONOCIDO');

  const EstadoVentaAlmacen(this.code);

  final String code;

  static EstadoVentaAlmacen fromCode(String? code) {
    for (final e in values) {
      if (e.code == code?.toUpperCase()) return e;
    }
    return EstadoVentaAlmacen.desconocido;
  }

  /// PENDIENTE: Almacén no respondió; se reintenta con
  /// `POST /facturas/{id}/registrar-almacen` (idempotente).
  bool get permiteReintento => this == EstadoVentaAlmacen.pendiente;
}

class VentaAlmacen {
  const VentaAlmacen({
    required this.estado,
    required this.estadoRaw,
    this.mensaje,
    this.intentos = 0,
    this.ultimoIntento,
  });

  final EstadoVentaAlmacen estado;
  final String estadoRaw;
  final String? mensaje;

  /// Veces que facturación intentó registrar la venta en Almacén.
  final int intentos;

  /// Momento (UTC) del último intento.
  final DateTime? ultimoIntento;
}

class FacturaItem {
  const FacturaItem({
    required this.productoId,
    required this.cantidad,
    required this.precioUnitario,
    required this.importe,
    required this.igv,
    required this.isc,
    required this.icbper,
  });

  final int productoId;
  final int cantidad;
  final Decimal precioUnitario;
  final Decimal importe;
  final Decimal igv;
  final Decimal isc;
  final Decimal icbper;
}

class Factura {
  const Factura({
    required this.id,
    required this.clienteId,
    required this.moneda,
    required this.tipoComprobante,
    required this.estado,
    required this.subtotal,
    required this.igv,
    required this.isc,
    required this.icbper,
    required this.total,
    required this.items,
    this.fecha,
    this.serie,
    this.numero,
    this.numeroCompleto,
    this.notas,
    this.sunat,
    this.almacen,
  });

  final int id;
  final int clienteId;
  final DateTime? fecha;
  final String moneda;

  /// Texto tal como llega (FACTURA | BOLETA).
  final String tipoComprobante;
  final String? serie;
  final String? numero;
  final String? numeroCompleto;
  final String estado;
  final Decimal subtotal;
  final Decimal igv;
  final Decimal isc;
  final Decimal icbper;
  final Decimal total;
  final List<FacturaItem> items;
  final String? notas;

  /// Null mientras el backend no exponga la integración SUNAT.
  final SunatInfo? sunat;

  /// Solo viene en la respuesta de `POST /facturas` (no en el GET): por eso
  /// la app lo guarda en el historial local.
  final VentaAlmacen? almacen;

  String get titulo => numeroCompleto ?? '$tipoComprobante #$id';
}

/// Línea para `POST /facturas`.
class NuevaFacturaItem {
  const NuevaFacturaItem({required this.productoId, required this.cantidad});

  final int productoId;
  final int cantidad;
}

/// Datos para `POST /facturas`.
class NuevaFactura {
  const NuevaFactura({
    required this.clienteId,
    required this.tipoComprobante,
    required this.items,
    this.notas,
  });

  final int clienteId;
  final TipoComprobante tipoComprobante;
  final List<NuevaFacturaItem> items;
  final String? notas;
}

/// Entrada del historial local (no existe `GET /facturas` en la API).
class FacturaResumen {
  const FacturaResumen({
    required this.id,
    required this.titulo,
    required this.tipoComprobante,
    required this.total,
    required this.moneda,
    required this.clienteId,
    this.fecha,
    this.almacen,
  });

  factory FacturaResumen.fromFactura(Factura f) => FacturaResumen(
        id: f.id,
        titulo: f.titulo,
        tipoComprobante: f.tipoComprobante,
        total: f.total,
        moneda: f.moneda,
        clienteId: f.clienteId,
        fecha: f.fecha,
        almacen: f.almacen,
      );

  final int id;
  final String titulo;
  final String tipoComprobante;
  final Decimal total;
  final String moneda;
  final int clienteId;
  final DateTime? fecha;

  /// Último resultado conocido del registro en Almacén.
  final VentaAlmacen? almacen;

  FacturaResumen conAlmacen(VentaAlmacen venta) => FacturaResumen(
        id: id,
        titulo: titulo,
        tipoComprobante: tipoComprobante,
        total: total,
        moneda: moneda,
        clienteId: clienteId,
        fecha: fecha,
        almacen: venta,
      );
}
