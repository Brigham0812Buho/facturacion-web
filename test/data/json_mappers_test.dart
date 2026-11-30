import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:facturacion_movil/data/api/error_parser.dart';
import 'package:facturacion_movil/data/mappers/json_mappers.dart';
import 'package:facturacion_movil/domain/api_exception.dart';
import 'package:facturacion_movil/domain/documento.dart';
import 'package:facturacion_movil/domain/entities/cliente.dart';
import 'package:facturacion_movil/domain/entities/factura.dart';
import 'package:facturacion_movil/domain/entities/producto.dart';
import 'package:facturacion_movil/domain/entities/sunat_config.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Decimal d(String s) => Decimal.parse(s);

void main() {
  group('ClienteMapper', () {
    test('fromJson con campos opcionales nulos', () {
      final c = ClienteMapper.fromJson(jsonDecode(clienteJson));
      expect(c.id, 1);
      expect(c.nombre, 'ACME SAC');
      expect(c.tipo, TipoDocumento.ruc);
      expect(c.tieneRuc, isTrue);
      expect(c.numeroDocumento, '20100070970');
      expect(c.telefono, isNull);
    });

    test('toCreateJson recorta y manda null en opcionales vacíos', () {
      final json = ClienteMapper.toCreateJson(
        const NuevoCliente(
          nombre: '  Juan  ',
          tipoDocumento: TipoDocumento.dni,
          numeroDocumento: '12345678',
          direccion: '   ',
          email: 'juan@mail.pe',
        ),
      );
      expect(json, {
        'nombre': 'Juan',
        'tipo_documento': 'DNI',
        'numero_documento': '12345678',
        'direccion': null,
        'telefono': null,
        'email': 'juan@mail.pe',
      });
    });

    test('campo obligatorio ausente → ApiException BAD_RESPONSE', () {
      expect(
        () => ClienteMapper.fromJson({'id': 1}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', ApiException.badResponse),
        ),
      );
    });
  });

  group('ProductoMapper', () {
    test('fromJson convierte montos a Decimal y flags 0/1 a bool', () {
      final p = ProductoMapper.fromJson(jsonDecode(productoJson));
      expect(p.codigo, 'BOL-001');
      expect(p.precio, d('0.1'));
      expect(p.stock, 25);
      expect(p.activo, isTrue);
      expect(p.gravadoIgv, isFalse);
      expect(p.productoIgvRate, d('0.18'));
      expect(p.iscRate, d('10'));
      expect(p.icbperUnit, d('0.5'));
      expect(p.icbperGravado, isTrue);
    });

    test('ignora campos nuevos y acepta producto_igv_rate null', () {
      final json = jsonDecode(productoJson) as Map<String, dynamic>
        ..['producto_igv_rate'] = null
        ..['campo_futuro'] = {'x': 1};
      final p = ProductoMapper.fromJson(json);
      expect(p.productoIgvRate, isNull);
    });

    test('toCreateJson manda decimales como texto y flags como 0/1', () {
      final json = ProductoMapper.toCreateJson(
        NuevoProducto(
          codigo: ' SKU-1 ',
          descripcion: 'Arroz',
          precio: d('12.50'),
          stock: 3,
          gravadoIgv: false,
          productoIgvRate: d('0.18'),
          almacenProductoRef: '',
        ),
      );
      expect(json['codigo'], 'SKU-1');
      expect(Decimal.parse(json['precio']! as String), d('12.5'));
      expect(json['gravado_igv'], 0);
      expect(json['producto_igv_rate'], '0.18');
      expect(json['isc_rate'], '0');
      expect(json['icbper_unit'], '0');
      expect(json['icbper_gravado'], 1);
      expect(json['almacen_producto_ref'], isNull);
    });

    test('ajusteToJson', () {
      expect(
        ProductoMapper.ajusteToJson(
          const AjusteStock(delta: -3, motivo: ' MERMA '),
        ),
        {'delta': -3, 'motivo': 'MERMA'},
      );
    });
  });

  group('Origen del catálogo (Almacén / local)', () {
    Producto conOrigen(String? origen) {
      final json = jsonDecode(productoJson) as Map<String, dynamic>;
      if (origen != null) json['origen'] = origen;
      return ProductoMapper.fromJson(json);
    }

    test('lee origen y lo resume para la lista', () {
      expect(conOrigen('almacen').vieneDeAlmacen, isTrue);
      expect(conOrigen(null).origen, isNull);
      expect(origenCatalogo([conOrigen('almacen')]), Producto.origenAlmacen);
      expect(
        origenCatalogo([conOrigen('local'), conOrigen('local')]),
        Producto.origenLocal,
      );
      expect(origenCatalogo([conOrigen(null)]), isNull);
      expect(origenCatalogo(const []), isNull);
    });
  });

  group('Venta en Almacén (AlmacenVentaOut)', () {
    test('POST /facturas trae almacen; se guarda en el historial', () {
      final json = jsonDecode(facturaJson) as Map<String, dynamic>
        ..['almacen'] = {'estado': 'PENDIENTE', 'mensaje': 'Almacén no respondió'};
      final f = FacturaMapper.fromJson(json);
      expect(f.almacen!.estado, EstadoVentaAlmacen.pendiente);
      expect(f.almacen!.estado.permiteReintento, isTrue);
      expect(f.almacen!.mensaje, 'Almacén no respondió');

      final r = FacturaMapper.resumenFromJson(
        jsonDecode(jsonEncode(
          FacturaMapper.resumenToJson(FacturaResumen.fromFactura(f)),
        )),
      );
      expect(r.almacen!.estado, EstadoVentaAlmacen.pendiente);
      final registrada = r.conAlmacen(
        FacturaMapper.ventaAlmacenFromJson({'estado': 'REGISTRADA'}),
      );
      expect(registrada.almacen!.estado.permiteReintento, isFalse);
      expect(registrada.id, r.id);
    });

    test('intentos y ultimo_intento (UTC aunque llegue sin zona)', () {
      final v = FacturaMapper.ventaAlmacenFromJson({
        'estado': 'PENDIENTE',
        'intentos': 3,
        'ultimo_intento': '2026-11-30T16:10:00',
      });
      expect(v.intentos, 3);
      expect(v.ultimoIntento, DateTime.utc(2026, 11, 30, 16, 10));
      expect(
        FacturaMapper.ventaAlmacenFromJson(
          {'estado': 'PENDIENTE', 'ultimo_intento': '2026-11-30T11:10:00-05:00'},
        ).ultimoIntento,
        DateTime.utc(2026, 11, 30, 16, 10),
      );
      // Ida y vuelta por el historial local.
      final r = FacturaMapper.ventaAlmacenFromJson(
        jsonDecode(jsonEncode(FacturaMapper.ventaAlmacenToJson(v))),
      );
      expect((r.intentos, r.ultimoIntento), (3, DateTime.utc(2026, 11, 30, 16, 10)));
    });

    test('GET /facturas/{id} con almacen guardado', () {
      final json = jsonDecode(facturaJson) as Map<String, dynamic>
        ..['almacen'] = {
          'estado': 'REGISTRADA',
          'mensaje': 'Stock descontado',
          'intentos': 2,
          'ultimo_intento': null,
        };
      final a = FacturaMapper.fromJson(json).almacen!;
      expect(a.estado, EstadoVentaAlmacen.registrada);
      expect(a.intentos, 2);
      expect(a.ultimoIntento, isNull);
    });

    test('GET sin almacen y estados desconocidos', () {
      expect(FacturaMapper.fromJson(jsonDecode(facturaJson)).almacen, isNull);
      expect(
        FacturaMapper.ventaAlmacenFromJson({'estado': 'OTRO'}).estado,
        EstadoVentaAlmacen.desconocido,
      );
      expect(
        FacturaMapper.ventaAlmacenFromJson({'estado': 'no_aplica'}).estado,
        EstadoVentaAlmacen.noAplica,
      );
    });
  });

  group('FacturaMapper', () {
    test('fechas UTC con "Z" (backend actual) y sin zona dan el mismo instante', () {
      final conZ = jsonDecode(facturaJson) as Map<String, dynamic>
        ..['fecha'] = '2026-11-30T15:04:05Z';
      final f = FacturaMapper.fromJson(conZ);
      expect(f.fecha, DateTime.utc(2026, 11, 30, 15, 4, 5));
      expect(f.fecha!.isUtc, isTrue);
      expect(
        FacturaMapper.fromJson(jsonDecode(facturaJson)).fecha,
        f.fecha,
      );
    });

    test('fromJson de FacturaOut sin bloque sunat', () {
      final f = FacturaMapper.fromJson(jsonDecode(facturaJson));
      expect(f.id, 15);
      expect(f.numeroCompleto, 'B001-00000001');
      expect(f.titulo, 'B001-00000001');
      expect(f.tipoComprobante, 'BOLETA');
      // Sin zona (backend anterior) = UTC, no hora local.
      expect(f.fecha, DateTime.utc(2026, 11, 30, 15, 4, 5));
      expect(f.subtotal, d('100'));
      expect(f.igv, d('18'));
      expect(f.icbper, d('0.5'));
      expect(f.total, d('118.5'));
      expect(f.items, hasLength(1));
      expect(f.items.first.precioUnitario, d('50'));
      expect(f.items.first.importe, d('100'));
      expect(f.sunat, isNull);
      // La suma de componentes es exacta con Decimal.
      expect(f.subtotal + f.igv + f.isc + f.icbper, f.total);
    });

    test('fromJson con bloque sunat (SunatEstadoOut) y campos extra', () {
      final json = jsonDecode(facturaJson) as Map<String, dynamic>
        ..['sunat'] = {
          'estado': 'OBSERVADO',
          'entorno': 'beta',
          'nombre_archivo': '20000000001-03-B001-00000001',
          'hash': 'abc123=',
          'codigo_respuesta': '4252',
          'descripcion': 'Aceptada con observaciones',
          'observaciones': ['4252 - El dato ingresado no cumple', null],
          'intentos': 1,
          'ultimo_envio': '2026-11-30T15:05:00',
          'tiene_xml': true,
          'tiene_cdr': true,
          'ticket': 'futuro',
        };
      final s = FacturaMapper.fromJson(json).sunat!;
      expect(s.estado, SunatEstado.observado);
      expect(s.entorno, 'beta');
      expect(s.nombreArchivo, '20000000001-03-B001-00000001');
      expect(s.codigoRespuesta, '4252');
      expect(s.observaciones, ['4252 - El dato ingresado no cumple']);
      expect(s.hash, 'abc123=');
      expect(s.intentos, 1);
      expect(s.ultimoEnvio, DateTime.utc(2026, 11, 30, 15, 5));
      expect(s.tieneXml, isTrue);
      expect(s.tieneCdr, isTrue);
      expect(s.extra, {'ticket': 'futuro'});
      expect(s.estado.permiteReenvio, isFalse);
    });

    test('bloque sunat mínimo usa valores por defecto', () {
      final s = SunatMapper.fromJson({'estado': 'PENDIENTE'});
      expect(s.estado, SunatEstado.pendiente);
      expect(s.intentos, 0);
      expect(s.tieneXml, isFalse);
      expect(s.observaciones, isEmpty);
    });

    test('SIMULADO se reenvía solo si el modo actual envía a SUNAT', () {
      expect(
        SunatEstado.simulado.permiteReenvioCon(modoEnviaASunat: false),
        isFalse,
      );
      expect(
        SunatEstado.simulado.permiteReenvioCon(modoEnviaASunat: true),
        isTrue,
      );
      expect(
        SunatEstado.aceptado.permiteReenvioCon(modoEnviaASunat: true),
        isFalse,
      );
    });

    test('observaciones como objetos o texto', () {
      final objetos = SunatMapper.fromJson({
        'estado': 'RECHAZADO',
        'observaciones': [
          {'codigo': '2017', 'descripcion': 'RUC no existe'},
        ],
      });
      expect(objetos.observaciones, ['2017 - RUC no existe']);

      final texto = SunatMapper.fromJson({
        'estado': 'ERROR',
        'observaciones': 'uno|dos\ntres',
      });
      expect(texto.observaciones, ['uno', 'dos', 'tres']);
      expect(texto.estado.permiteReenvio, isTrue);
    });

    test('toCreateJson', () {
      final json = FacturaMapper.toCreateJson(
        const NuevaFactura(
          clienteId: 3,
          tipoComprobante: TipoComprobante.factura,
          items: [NuevaFacturaItem(productoId: 9, cantidad: 2)],
          notas: 'Entrega en tienda',
        ),
      );
      expect(json, {
        'cliente_id': 3,
        'tipo_comprobante': 'FACTURA',
        'items': [
          {'producto_id': 9, 'cantidad': 2},
        ],
        'notas': 'Entrega en tienda',
      });
    });

    test('resumen ida y vuelta (historial local)', () {
      final f = FacturaMapper.fromJson(jsonDecode(facturaJson));
      final r = FacturaMapper.resumenFromJson(
        jsonDecode(jsonEncode(
          FacturaMapper.resumenToJson(FacturaResumen.fromFactura(f)),
        )),
      );
      expect(r.id, 15);
      expect(r.titulo, 'B001-00000001');
      expect(r.total, d('118.5'));
      expect(r.clienteId, 1);
    });
  });

  group('SUNAT configuración', () {
    test('configuracionFromJson', () {
      final c = SunatMapper.configuracionFromJson(jsonDecode(configSunatJson));
      expect(c.modo, ModoSunat.beta);
      expect(c.enviaASunat, isTrue);
      expect(c.emisor.ruc, '20000000001');
      expect(c.emisor.ubigeo, '080101');
      expect(c.usuarioSol, 'MODDATOS');
      expect(c.claveSolConfigurada, isTrue);
      expect(c.certificado.autofirmado, isTrue);
      expect(c.suscripcion.activa, isTrue);
      expect(c.advertencias, hasLength(1));
      expect(c.actualizadoPor, 'admin');
    });

    test('configuracionToJson: clave_sol null se omite, vacía la borra', () {
      const base = ConfiguracionSunatInput(
        modo: ModoSunat.simulacion,
        ruc: '20000000001',
        razonSocial: ' DEMO ',
        nombreComercial: '',
        direccion: 'Av. Sol',
        ubigeo: '080101',
      );
      final sinClave = SunatMapper.configuracionToJson(base);
      expect(sinClave.containsKey('clave_sol'), isFalse);
      expect(sinClave['razon_social'], 'DEMO');
      expect(sinClave['nombre_comercial'], isNull);
      expect(sinClave['modo'], 'simulacion');

      final borrar = SunatMapper.configuracionToJson(
        const ConfiguracionSunatInput(
          modo: ModoSunat.simulacion,
          ruc: '20000000001',
          razonSocial: 'DEMO',
          direccion: 'Av. Sol',
          ubigeo: '080101',
          claveSol: '',
        ),
      );
      expect(borrar['clave_sol'], '');
    });
  });

  group('AuthMapper', () {
    test('TokenOut → Sesion con vencimiento calculado', () {
      final ahora = DateTime.utc(2026, 11, 30, 12);
      final s = AuthMapper.sesionFromTokenJson(
        jsonDecode(tokenJson),
        ahora: ahora,
      );
      expect(s.token, 'eyJ.abc.def');
      expect(s.expiraEn, DateTime.utc(2026, 11, 30, 20));
      expect(s.usuario.nombre, 'Administrador');
      expect(s.usuario.esAdmin, isTrue);
      expect(s.vencidaEn(DateTime.utc(2026, 11, 30, 19)), isFalse);
      expect(s.vencidaEn(DateTime.utc(2026, 11, 30, 19, 59, 30)), isTrue);
    });

    test('sesión ida y vuelta (almacenamiento seguro)', () {
      final s = AuthMapper.sesionFromTokenJson(jsonDecode(tokenJson));
      final r = AuthMapper.sesionFromJson(
        jsonDecode(jsonEncode(AuthMapper.sesionToJson(s))),
      );
      expect(r.token, s.token);
      expect(r.expiraEn, s.expiraEn);
      expect(r.usuario.rol, 'ADMIN');
    });
  });

  group('parseApiError', () {
    test('error de negocio {detail:{code,message}}', () {
      final e = parseApiError(409, {
        'detail': {
          'code': 'INSUFFICIENT_STOCK',
          'message': 'Stock insuficiente para: Arroz',
        },
      });
      expect(e.code, 'INSUFFICIENT_STOCK');
      expect(e.message, 'Stock insuficiente para: Arroz');
      expect(e.statusCode, 409);
    });

    test('401 UNAUTHORIZED', () {
      final e = parseApiError(401, {
        'detail': {'code': 'UNAUTHORIZED', 'message': 'Falta iniciar sesión'},
      });
      expect(e.code, 'UNAUTHORIZED');
    });

    test('detail como texto (404 de FastAPI)', () {
      final e = parseApiError(404, {'detail': 'Factura no encontrada'});
      expect(e.code, ApiException.notFound);
      expect(e.message, 'Factura no encontrada');
      expect(e.isNotFound, isTrue);
    });

    test('detail como lista (validación 422 de FastAPI)', () {
      final e = parseApiError(422, {
        'detail': [
          {
            'type': 'greater_than',
            'loc': ['body', 'items', 0, 'cantidad'],
            'msg': 'Input should be greater than 0',
          },
          {
            'loc': ['body', 'cliente_id'],
            'msg': 'Field required',
          },
        ],
      });
      expect(e.code, ApiException.validationError);
      expect(
        e.message,
        'items[0].cantidad: Input should be greater than 0\n'
        'cliente_id: Field required',
      );
    });

    test('422 de negocio INVALID_CUSTOMER_DOC no se confunde con validación', () {
      final e = parseApiError(422, {
        'detail': {
          'code': 'INVALID_CUSTOMER_DOC',
          'message': 'FACTURA requiere RUC',
        },
      });
      expect(e.code, 'INVALID_CUSTOMER_DOC');
    });

    test('cuerpo no JSON', () {
      final e = parseApiError(502, null, rawBody: 'Bad Gateway');
      expect(e.code, 'INTERNAL_ERROR');
      expect(e.message, 'Bad Gateway');
    });
  });
}
