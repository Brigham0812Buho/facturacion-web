import 'dart:convert';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';

import '../../core/money.dart';
import '../../domain/api_exception.dart';
import '../../domain/entities/cliente.dart';
import '../../domain/entities/factura.dart';
import '../../domain/entities/producto.dart';
import '../../domain/entities/sesion.dart';
import '../../domain/entities/sunat_config.dart';

/// Conversión JSON ⇄ entidades. Tolerante a campos nuevos (se ignoran) y
/// estricto con los obligatorios: si falta uno se lanza [ApiException]
/// con código BAD_RESPONSE para que la UI lo muestre como error de la API.

T _req<T>(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is T) return value;
  throw ApiException(
    code: ApiException.badResponse,
    message: 'Campo "$key" ausente o con tipo inesperado ($value)',
  );
}

String? _str(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  return value.toString();
}

int _int(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw ApiException(
    code: ApiException.badResponse,
    message: 'Campo "$key" debe ser entero ($value)',
  );
}

/// La API manda flags como 0/1; se acepta también bool.
bool _flag(Map<String, Object?> json, String key, {bool fallback = false}) {
  final value = json[key];
  if (value == null) return fallback;
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) return value == '1' || value.toLowerCase() == 'true';
  return fallback;
}

Decimal _money(Map<String, Object?> json, String key, {Decimal? fallback}) {
  try {
    return parseDecimal(json[key], fallback: fallback);
  } on FormatException catch (e) {
    throw ApiException(
      code: ApiException.badResponse,
      message: 'Campo "$key": ${e.message}',
    );
  }
}

Decimal? _moneyOrNull(Map<String, Object?> json, String key) =>
    json[key] == null ? null : _money(json, key);

final _conZona = RegExp(r'(Z|[+-]\d{2}:?\d{2})$', caseSensitive: false);

/// Todas las fechas de la API son UTC y llegan con zona explícita
/// (`2026-11-30T16:10:00Z`). Por compatibilidad con versiones anteriores del
/// backend (y con el historial local guardado entonces), una fecha SIN zona
/// también se interpreta como UTC, nunca como hora local. Devuelve un
/// DateTime en UTC; la UI la pasa a hora local al mostrarla (`formatFecha`).
DateTime? _date(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) return null;
  final texto = value.trim();
  final esSoloFecha = !texto.contains('T') && !texto.contains(' ');
  if (esSoloFecha || _conZona.hasMatch(texto)) return DateTime.tryParse(texto);
  return DateTime.tryParse('${texto}Z');
}

Map<String, Object?> _map(Object? value) {
  if (value is Map) return value.cast<String, Object?>();
  throw const ApiException(
    code: ApiException.badResponse,
    message: 'Se esperaba un objeto JSON',
  );
}

/// Decimal → texto para enviar (Pydantic acepta Decimal como string sin
/// perder precisión).
String _decimalOut(Decimal d) => d.toString();

// ---------------------------------------------------------------- Cliente

abstract final class ClienteMapper {
  static Cliente fromJson(Object? raw) {
    final json = _map(raw);
    return Cliente(
      id: _int(json, 'id'),
      nombre: _req<String>(json, 'nombre'),
      tipoDocumento: _str(json, 'tipo_documento') ?? '',
      numeroDocumento: _str(json, 'numero_documento'),
      direccion: _str(json, 'direccion'),
      telefono: _str(json, 'telefono'),
      email: _str(json, 'email'),
    );
  }

  static Map<String, Object?> toCreateJson(NuevoCliente c) {
    String? opt(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    return {
      'nombre': c.nombre.trim(),
      'tipo_documento': c.tipoDocumento.code,
      'numero_documento': c.numeroDocumento.trim(),
      'direccion': opt(c.direccion),
      'telefono': opt(c.telefono),
      'email': opt(c.email),
    };
  }
}

// --------------------------------------------------------------- Producto

abstract final class ProductoMapper {
  static Producto fromJson(Object? raw) {
    final json = _map(raw);
    return Producto(
      id: _int(json, 'id'),
      codigo: _str(json, 'codigo'),
      descripcion: _req<String>(json, 'descripcion'),
      precio: _money(json, 'precio'),
      stock: _int(json, 'stock'),
      activo: _flag(json, 'activo', fallback: true),
      gravadoIgv: _flag(json, 'gravado_igv', fallback: true),
      productoIgvRate: _moneyOrNull(json, 'producto_igv_rate'),
      iscRate: _money(json, 'isc_rate', fallback: Decimal.zero),
      icbperUnit: _money(json, 'icbper_unit', fallback: Decimal.zero),
      icbperGravado: _flag(json, 'icbper_gravado', fallback: true),
      almacenProductoRef: _str(json, 'almacen_producto_ref'),
      origen: _str(json, 'origen'),
    );
  }

  static Map<String, Object?> toCreateJson(NuevoProducto p) {
    final ref = p.almacenProductoRef?.trim();
    return {
      'codigo': p.codigo.trim(),
      'descripcion': p.descripcion.trim(),
      'precio': _decimalOut(p.precio),
      'stock': p.stock,
      'gravado_igv': p.gravadoIgv ? 1 : 0,
      'producto_igv_rate':
          p.productoIgvRate == null ? null : _decimalOut(p.productoIgvRate!),
      'isc_rate': _decimalOut(p.iscRate),
      'icbper_unit': _decimalOut(p.icbperUnit),
      'icbper_gravado': p.icbperGravado ? 1 : 0,
      'almacen_producto_ref': (ref == null || ref.isEmpty) ? null : ref,
    };
  }

  static Map<String, Object?> ajusteToJson(AjusteStock a) => {
        'delta': a.delta,
        'motivo': a.motivo.trim(),
      };
}

// ---------------------------------------------------------------- Factura

abstract final class FacturaMapper {
  static Factura fromJson(Object? raw) {
    final json = _map(raw);
    final rawItems = json['items'];
    return Factura(
      id: _int(json, 'id'),
      clienteId: _int(json, 'cliente_id'),
      fecha: _date(json, 'fecha'),
      moneda: _str(json, 'moneda') ?? 'PEN',
      tipoComprobante: _str(json, 'tipo_comprobante') ?? '',
      serie: _str(json, 'serie'),
      numero: _str(json, 'numero'),
      numeroCompleto: _str(json, 'numero_completo'),
      estado: _str(json, 'estado') ?? '',
      subtotal: _money(json, 'subtotal'),
      igv: _money(json, 'igv', fallback: Decimal.zero),
      isc: _money(json, 'isc', fallback: Decimal.zero),
      icbper: _money(json, 'icbper', fallback: Decimal.zero),
      total: _money(json, 'total'),
      items: rawItems is List
          ? [for (final i in rawItems) itemFromJson(i)]
          : const [],
      notas: _str(json, 'notas'),
      sunat: json['sunat'] == null ? null : SunatMapper.fromJson(json['sunat']),
      almacen: json['almacen'] == null ? null : ventaAlmacenFromJson(json['almacen']),
    );
  }

  /// `AlmacenVentaOut`: {estado: REGISTRADA|PENDIENTE|RECHAZADA|NO_APLICA,
  /// mensaje, intentos, ultimo_intento (UTC)}.
  static VentaAlmacen ventaAlmacenFromJson(Object? raw) {
    final json = _map(raw);
    final estadoRaw = _str(json, 'estado') ?? '';
    return VentaAlmacen(
      estado: EstadoVentaAlmacen.fromCode(estadoRaw),
      estadoRaw: estadoRaw,
      mensaje: _str(json, 'mensaje'),
      intentos: json['intentos'] == null ? 0 : _int(json, 'intentos'),
      ultimoIntento: _date(json, 'ultimo_intento'),
    );
  }

  static Map<String, Object?> ventaAlmacenToJson(VentaAlmacen v) => {
        'estado': v.estadoRaw,
        'mensaje': v.mensaje,
        'intentos': v.intentos,
        'ultimo_intento': v.ultimoIntento?.toUtc().toIso8601String(),
      };

  static FacturaItem itemFromJson(Object? raw) {
    final json = _map(raw);
    return FacturaItem(
      productoId: _int(json, 'producto_id'),
      cantidad: _int(json, 'cantidad'),
      precioUnitario: _money(json, 'precio_unitario'),
      importe: _money(json, 'importe'),
      igv: _money(json, 'igv', fallback: Decimal.zero),
      isc: _money(json, 'isc', fallback: Decimal.zero),
      icbper: _money(json, 'icbper', fallback: Decimal.zero),
    );
  }

  static Map<String, Object?> toCreateJson(NuevaFactura f) => {
        'cliente_id': f.clienteId,
        'tipo_comprobante': f.tipoComprobante.code,
        'items': [
          for (final i in f.items)
            {'producto_id': i.productoId, 'cantidad': i.cantidad},
        ],
        if (f.notas != null && f.notas!.trim().isNotEmpty)
          'notas': f.notas!.trim(),
      };

  // Historial local (shared_preferences).
  static Map<String, Object?> resumenToJson(FacturaResumen r) => {
        'id': r.id,
        'titulo': r.titulo,
        'tipo_comprobante': r.tipoComprobante,
        'total': r.total.toString(),
        'moneda': r.moneda,
        'cliente_id': r.clienteId,
        'fecha': r.fecha?.toIso8601String(),
        if (r.almacen != null) 'almacen': ventaAlmacenToJson(r.almacen!),
      };

  static FacturaResumen resumenFromJson(Object? raw) {
    final json = _map(raw);
    return FacturaResumen(
      id: _int(json, 'id'),
      titulo: _str(json, 'titulo') ?? '#${json['id']}',
      tipoComprobante: _str(json, 'tipo_comprobante') ?? '',
      total: _money(json, 'total', fallback: Decimal.zero),
      moneda: _str(json, 'moneda') ?? 'PEN',
      clienteId: _int(json, 'cliente_id'),
      fecha: _date(json, 'fecha'),
      almacen: json['almacen'] is Map ? ventaAlmacenFromJson(json['almacen']) : null,
    );
  }
}

// ------------------------------------------------------------------ SUNAT

abstract final class SunatMapper {
  static const _conocidos = {
    'estado',
    'entorno',
    'nombre_archivo',
    'codigo_respuesta',
    'descripcion',
    'observaciones',
    'hash',
    'intentos',
    'ultimo_envio',
    'tiene_xml',
    'tiene_cdr',
  };

  static SunatInfo fromJson(Object? raw) {
    final json = _map(raw);
    final estadoRaw = _str(json, 'estado') ?? '';
    return SunatInfo(
      estado: SunatEstado.fromCode(estadoRaw),
      estadoRaw: estadoRaw,
      entorno: _str(json, 'entorno'),
      nombreArchivo: _str(json, 'nombre_archivo'),
      codigoRespuesta: _str(json, 'codigo_respuesta'),
      descripcion: _str(json, 'descripcion'),
      observaciones: _observaciones(json['observaciones']),
      hash: _str(json, 'hash'),
      intentos: json['intentos'] == null ? 0 : _int(json, 'intentos'),
      ultimoEnvio: _date(json, 'ultimo_envio'),
      tieneXml: _flag(json, 'tiene_xml'),
      tieneCdr: _flag(json, 'tiene_cdr'),
      extra: {
        for (final e in json.entries)
          if (!_conocidos.contains(e.key)) e.key: e.value,
      },
    );
  }

  /// Acepta lista de textos, lista de objetos (`{codigo, descripcion}`),
  /// un texto con saltos de línea / `|`, o null.
  static List<String> _observaciones(Object? value) {
    if (value == null) return const [];
    if (value is String) {
      return value
          .split(RegExp(r'[\n|]'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    if (value is List) {
      return [
        for (final o in value)
          if (o is Map)
            o.values.where((v) => v != null).map((v) => '$v').join(' - ')
          else if (o != null)
            '$o',
      ].where((s) => s.trim().isNotEmpty).toList();
    }
    return ['$value'];
  }

  static ConfiguracionSunat configuracionFromJson(Object? raw) {
    final json = _map(raw);
    Map<String, Object?> sub(String key) =>
        json[key] is Map ? _map(json[key]) : <String, Object?>{};
    final emisor = sub('emisor');
    final sus = sub('suscripcion');
    final advertencias = json['advertencias'];
    return ConfiguracionSunat(
      modoRaw: _str(json, 'modo') ?? '',
      enviaASunat: _flag(json, 'envia_a_sunat'),
      endpoint: _str(json, 'endpoint'),
      origen: _str(json, 'origen') ?? '',
      emisor: EmisorSunat(
        ruc: _str(emisor, 'ruc') ?? '',
        razonSocial: _str(emisor, 'razon_social') ?? '',
        nombreComercial: _str(emisor, 'nombre_comercial') ?? '',
        direccion: _str(emisor, 'direccion') ?? '',
        ubigeo: _str(emisor, 'ubigeo') ?? '',
        codEstablecimiento: _str(emisor, 'cod_establecimiento') ?? '',
      ),
      usuarioSol: _str(json, 'usuario_sol'),
      claveSolConfigurada: _flag(json, 'clave_sol_configurada'),
      certificado: certificadoFromJson(sub('certificado')),
      suscripcion: SuscripcionSunat(
        activa: _flag(sus, 'activa'),
        plan: _str(sus, 'plan') ?? '',
        mensaje: _str(sus, 'mensaje'),
      ),
      advertencias: advertencias is List
          ? [
              for (final a in advertencias)
                if (a != null) '$a',
            ]
          : const [],
      actualizadoEn: _date(json, 'actualizado_en'),
      actualizadoPor: _str(json, 'actualizado_por'),
    );
  }

  static CertificadoSunat certificadoFromJson(Object? raw) {
    final json = _map(raw);
    return CertificadoSunat(
      configurado: _flag(json, 'configurado'),
      autofirmado: _flag(json, 'autofirmado'),
      sujeto: _str(json, 'sujeto'),
      vence: _date(json, 'vence'),
    );
  }

  /// `clave_sol` se omite si es null (conserva la actual); '' la borra.
  static Map<String, Object?> configuracionToJson(ConfiguracionSunatInput c) {
    String? opt(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    return {
      'modo': c.modo.code,
      'ruc': c.ruc.trim(),
      'razon_social': c.razonSocial.trim(),
      'nombre_comercial': opt(c.nombreComercial),
      'direccion': c.direccion.trim(),
      'ubigeo': c.ubigeo.trim(),
      'cod_establecimiento': opt(c.codEstablecimiento),
      'usuario_sol': opt(c.usuarioSol),
      if (c.claveSol != null) 'clave_sol': c.claveSol,
    };
  }

  static Map<String, Object?> certificadoToJson(
    Uint8List pfx,
    String? password,
  ) =>
      {
        'archivo_base64': base64Encode(pfx),
        if (password != null && password.isNotEmpty) 'password': password,
      };
}

// ----------------------------------------------------------------- Sesión

abstract final class AuthMapper {
  static Usuario usuarioFromJson(Object? raw) {
    final json = _map(raw);
    return Usuario(
      id: _int(json, 'id'),
      usuario: _req<String>(json, 'usuario'),
      nombre: _str(json, 'nombre') ?? '',
      rol: _str(json, 'rol') ?? '',
    );
  }

  static Map<String, Object?> loginToJson(String usuario, String password) =>
      {'usuario': usuario.trim(), 'password': password};

  /// `TokenOut` → [Sesion]. [ahora] se inyecta para poder testear.
  static Sesion sesionFromTokenJson(Object? raw, {DateTime? ahora}) {
    final json = _map(raw);
    final segundos = _int(json, 'expira_en');
    return Sesion(
      token: _req<String>(json, 'access_token'),
      expiraEn:
          (ahora ?? DateTime.now()).toUtc().add(Duration(seconds: segundos)),
      usuario: usuarioFromJson(json['usuario']),
    );
  }

  // Persistencia local (almacenamiento seguro).
  static Map<String, Object?> sesionToJson(Sesion s) => {
        'token': s.token,
        'expira_en': s.expiraEn.toUtc().toIso8601String(),
        'usuario': {
          'id': s.usuario.id,
          'usuario': s.usuario.usuario,
          'nombre': s.usuario.nombre,
          'rol': s.usuario.rol,
        },
      };

  static Sesion sesionFromJson(Object? raw) {
    final json = _map(raw);
    final expira = _date(json, 'expira_en');
    if (expira == null) {
      throw const ApiException(
        code: ApiException.badResponse,
        message: 'Sesión guardada sin fecha de vencimiento',
      );
    }
    return Sesion(
      token: _req<String>(json, 'token'),
      expiraEn: expira.toUtc(),
      usuario: usuarioFromJson(json['usuario']),
    );
  }
}
