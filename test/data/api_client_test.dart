import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:facturacion_movil/data/api/api_client.dart';
import 'package:facturacion_movil/data/repositories/api_repositories.dart';
import 'package:facturacion_movil/domain/api_exception.dart';
import 'package:facturacion_movil/domain/entities/api_settings.dart';
import 'package:facturacion_movil/domain/entities/factura.dart';
import 'package:facturacion_movil/domain/entities/producto.dart';
import 'package:facturacion_movil/domain/entities/sunat_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fixtures.dart';

const settings = ApiSettings(baseUrl: 'http://api.test:8000/');

http.Response jsonResponse(String body, [int status = 200]) => http.Response.bytes(
      utf8.encode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Cliente HTTP falso que registra las peticiones recibidas.
class FakeBackend {
  final requests = <http.Request>[];
  final _routes = <String, http.Response Function(http.Request)>{};

  void on(String method, String path, http.Response Function(http.Request) h) =>
      _routes['$method $path'] = h;

  late final client = MockClient((request) async {
    requests.add(request);
    final handler = _routes['${request.method} ${request.url.path}'];
    if (handler == null) {
      return jsonResponse('{"detail":"Not Found"}', 404);
    }
    return handler(request);
  });

  ApiClient api([ApiSettings s = settings, String? token]) =>
      ApiClient(httpClient: client, settings: s, token: token);
}

void main() {
  late FakeBackend backend;

  setUp(() => backend = FakeBackend());

  group('ApiClient', () {
    test('normaliza la URL y pide JSON', () async {
      backend.on('GET', '/clientes', (_) => jsonResponse('[]'));
      await backend.api().get('/clientes');

      final req = backend.requests.single;
      expect(req.url.toString(), 'http://api.test:8000/clientes');
      expect(req.headers['Accept'], 'application/json');
    });

    test('/ping no envía el token', () async {
      backend.on('GET', '/ping', (_) => jsonResponse('{"msg":"pong"}'));
      await ApiConexionRepository(backend.api(settings, 'jwt')).ping();
      expect(
        backend.requests.single.headers.containsKey('Authorization'),
        isFalse,
      );
    });

    test('con sesión manda Bearer y nunca X-API-Key', () async {
      backend.on('GET', '/clientes', (_) => jsonResponse('[]'));
      await backend.api(settings, 'jwt-123').get('/clientes');
      final req = backend.requests.single;
      expect(req.headers['Authorization'], 'Bearer jwt-123');
      expect(req.headers.containsKey('X-API-Key'), isFalse);
    });

    test('401 con token avisa onUnauthorized (sesión vencida)', () async {
      backend.on(
        'GET',
        '/clientes',
        (_) => jsonResponse(
          '{"detail":{"code":"UNAUTHORIZED","message":"Sesión vencida"}}',
          401,
        ),
      );
      var avisos = 0;
      final api = ApiClient(
        httpClient: backend.client,
        settings: settings,
        token: 'vencido',
        onUnauthorized: () => avisos++,
      );
      await expectLater(api.get('/clientes'), throwsA(isA<ApiException>()));
      expect(avisos, 1);
    });

    test('login fallido no dispara onUnauthorized', () async {
      backend.on(
        'POST',
        '/auth/login',
        (_) => jsonResponse(
          '{"detail":{"code":"INVALID_CREDENTIALS","message":"Incorrecto"}}',
          401,
        ),
      );
      var avisos = 0;
      final api = ApiClient(
        httpClient: backend.client,
        settings: settings,
        onUnauthorized: () => avisos++,
      );
      await expectLater(
        ApiAuthRepository(api).login('admin', 'mala'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'INVALID_CREDENTIALS'),
        ),
      );
      expect(avisos, 0);
    });

    test('sin sesión no manda Authorization', () async {
      backend.on('GET', '/clientes', (_) => jsonResponse('[]'));
      await backend.api().get('/clientes');
      final req = backend.requests.single;
      expect(req.headers.containsKey('Authorization'), isFalse);
      expect(req.headers.containsKey('X-API-Key'), isFalse);
    });

    test('POST codifica el cuerpo como JSON UTF-8', () async {
      backend.on('POST', '/x', (r) => jsonResponse(r.body, 201));
      final res = await backend.api().post('/x', body: {'nombre': 'Ñandú'});
      final req = backend.requests.single;
      expect(req.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(req.body), {'nombre': 'Ñandú'});
      expect(res, {'nombre': 'Ñandú'});
    });

    test('401 → ApiException UNAUTHORIZED', () async {
      backend.on(
        'GET',
        '/clientes',
        (_) => jsonResponse(
          '{"detail":{"code":"UNAUTHORIZED","message":"Falta iniciar sesión"}}',
          401,
        ),
      );
      await expectLater(
        backend.api().get('/clientes'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'UNAUTHORIZED')
              .having((e) => e.statusCode, 'status', 401),
        ),
      );
    });

    test('error de red → NETWORK_ERROR', () async {
      final api = ApiClient(
        httpClient: MockClient(
          (_) async => throw http.ClientException('Connection refused'),
        ),
        settings: settings,
      );
      await expectLater(
        api.get('/ping', auth: false),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', ApiException.networkError)
              .having((e) => e.statusCode, 'status', isNull),
        ),
      );
    });

    test('sin respuesta → TIMEOUT', () async {
      final api = ApiClient(
        httpClient: MockClient((_) => Completer<http.Response>().future),
        settings: settings,
        timeout: const Duration(milliseconds: 20),
      );
      await expectLater(
        api.get('/ping'),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', ApiException.timeout),
        ),
      );
    });

    test('2xx con cuerpo no JSON → BAD_RESPONSE', () async {
      backend.on('GET', '/ping', (_) => http.Response('<html>', 200));
      await expectLater(
        backend.api().get('/ping'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', ApiException.badResponse),
        ),
      );
    });
  });

  group('Repositorios sobre ApiClient', () {
    test('ClienteRepository.listar', () async {
      backend.on(
        'GET',
        '/clientes',
        (_) => jsonResponse('[$clienteJson, $clienteDniJson]'),
      );
      final clientes = await ApiClienteRepository(backend.api()).listar();
      expect(clientes.map((c) => c.nombre), ['ACME SAC', 'Juan Pérez']);
      expect(clientes.last.tieneRuc, isFalse);
    });

    test('ProductoRepository.ajustarStock envía delta y motivo', () async {
      backend.on(
        'POST',
        '/productos/4/ajustar-stock',
        (_) => jsonResponse(productoJson),
      );
      final p = await ApiProductoRepository(backend.api())
          .ajustarStock(4, const AjusteStock(delta: -2, motivo: 'MERMA'));
      expect(p.id, 4);
      expect(
        jsonDecode(backend.requests.single.body),
        {'delta': -2, 'motivo': 'MERMA'},
      );
    });

    test('FacturaRepository.crear devuelve la factura con totales', () async {
      backend.on('POST', '/facturas', (_) => jsonResponse(facturaJson, 201));
      final f = await ApiFacturaRepository(backend.api()).crear(
        const NuevaFactura(
          clienteId: 2,
          tipoComprobante: TipoComprobante.boleta,
          items: [NuevaFacturaItem(productoId: 4, cantidad: 2)],
        ),
      );
      expect(f.numeroCompleto, 'B001-00000001');
      expect(f.total.toStringAsFixed(2), '118.50');
      expect(jsonDecode(backend.requests.single.body), {
        'cliente_id': 2,
        'tipo_comprobante': 'BOLETA',
        'items': [
          {'producto_id': 4, 'cantidad': 2},
        ],
      });
    });

    test('FacturaRepository.crear propaga el error de negocio', () async {
      backend.on(
        'POST',
        '/facturas',
        (_) => jsonResponse(
          '{"detail":{"code":"INVALID_CUSTOMER_DOC","message":"FACTURA requiere RUC"}}',
          422,
        ),
      );
      await expectLater(
        ApiFacturaRepository(backend.api()).crear(
          const NuevaFactura(
            clienteId: 2,
            tipoComprobante: TipoComprobante.factura,
            items: [NuevaFacturaItem(productoId: 4, cantidad: 1)],
          ),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'INVALID_CUSTOMER_DOC')
              .having(
                (e) => e.userMessage,
                'userMessage',
                contains('requiere un cliente con RUC'),
              ),
        ),
      );
    });

    test('enviarASunat devuelve el SunatEstadoOut', () async {
      backend.on(
        'POST',
        '/facturas/15/enviar-sunat',
        (_) => jsonResponse(
          '{"estado":"ACEPTADO","codigo_respuesta":"0","intentos":2,'
          '"tiene_xml":true,"tiene_cdr":true}',
        ),
      );
      final s = await ApiFacturaRepository(backend.api()).enviarASunat(15);
      expect(s.estado, SunatEstado.aceptado);
      expect(s.intentos, 2);
      expect(s.tieneCdr, isTrue);
    });

    test('ALREADY_SENT llega como error legible', () async {
      backend.on(
        'POST',
        '/facturas/15/enviar-sunat',
        (_) => jsonResponse(
          '{"detail":{"code":"ALREADY_SENT","message":"Ya fue aceptado"}}',
          409,
        ),
      );
      await expectLater(
        ApiFacturaRepository(backend.api()).enviarASunat(15),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'ALREADY_SENT'),
        ),
      );
    });

    test('registrarEnAlmacen reintenta y devuelve el estado', () async {
      backend.on(
        'POST',
        '/facturas/15/registrar-almacen',
        (_) => jsonResponse(
          '{"estado":"REGISTRADA","mensaje":"Stock descontado en Almacén (B001-00000001)"}',
        ),
      );
      final v = await ApiFacturaRepository(backend.api(settings, 'jwt'))
          .registrarEnAlmacen(15);
      expect(v.estado, EstadoVentaAlmacen.registrada);
      expect(backend.requests.single.headers['Authorization'], 'Bearer jwt');
    });

    test('xmlFirmado devuelve el texto tal cual', () async {
      backend.on(
        'GET',
        '/facturas/15/sunat/xml',
        (_) => http.Response.bytes(
          utf8.encode('<Invoice>Señor</Invoice>'),
          200,
          headers: {'content-type': 'application/xml'},
        ),
      );
      expect(
        await ApiFacturaRepository(backend.api()).xmlFirmado(15),
        '<Invoice>Señor</Invoice>',
      );
    });
  });

  group('Autenticación y SUNAT', () {
    test('login envía credenciales sin auth y devuelve la sesión', () async {
      backend.on('POST', '/auth/login', (_) => jsonResponse(tokenJson));
      final sesion =
          await ApiAuthRepository(backend.api()).login(' admin ', 'admin123');
      expect(sesion.token, 'eyJ.abc.def');
      expect(sesion.usuario.esAdmin, isTrue);
      final req = backend.requests.single;
      expect(jsonDecode(req.body), {'usuario': 'admin', 'password': 'admin123'});
      expect(req.headers.containsKey('Authorization'), isFalse);
      expect(req.headers.containsKey('X-API-Key'), isFalse);
    });

    test('leer y actualizar configuración SUNAT', () async {
      backend
        ..on('GET', '/sunat/configuracion', (_) => jsonResponse(configSunatJson))
        ..on('PUT', '/sunat/configuracion', (_) => jsonResponse(configSunatJson));
      final repo = ApiSunatRepository(backend.api(settings, 'jwt'));
      final conf = await repo.configuracion();
      expect(conf.modo, ModoSunat.beta);

      await repo.actualizar(
        const ConfiguracionSunatInput(
          modo: ModoSunat.produccion,
          ruc: '20100070970',
          razonSocial: 'ACME SAC',
          direccion: 'Av. Sol 123',
          ubigeo: '080101',
        ),
      );
      final put = backend.requests.last;
      expect(put.method, 'PUT');
      expect(put.headers['Authorization'], 'Bearer jwt');
      final body = jsonDecode(put.body) as Map<String, dynamic>;
      expect(body['modo'], 'produccion');
      // Sin clave nueva no se manda el campo: el backend conserva la actual.
      expect(body.containsKey('clave_sol'), isFalse);
    });

    test('subir certificado manda base64', () async {
      backend.on(
        'PUT',
        '/sunat/configuracion/certificado',
        (_) => jsonResponse(
          '{"configurado":true,"autofirmado":false,"sujeto":"CN=ACME"}',
        ),
      );
      final cert = await ApiSunatRepository(backend.api(settings, 'jwt'))
          .subirCertificado(Uint8List.fromList([1, 2, 3]), 'clave');
      expect(cert.sujeto, 'CN=ACME');
      expect(jsonDecode(backend.requests.single.body), {
        'archivo_base64': 'AQID',
        'password': 'clave',
      });
    });

    test('borrar certificado acepta 204 sin cuerpo', () async {
      backend.on(
        'DELETE',
        '/sunat/configuracion/certificado',
        (_) => http.Response('', 204),
      );
      await ApiSunatRepository(backend.api(settings, 'jwt'))
          .borrarCertificado();
      expect(backend.requests.single.method, 'DELETE');
    });

    test('FORBIDDEN (no ADMIN) llega como error legible', () async {
      backend.on(
        'PUT',
        '/sunat/configuracion',
        (_) => jsonResponse(
          '{"detail":{"code":"FORBIDDEN","message":"Solo un administrador"}}',
          403,
        ),
      );
      await expectLater(
        ApiSunatRepository(backend.api(settings, 'jwt')).actualizar(
          const ConfiguracionSunatInput(
            modo: ModoSunat.beta,
            ruc: '20100070970',
            razonSocial: 'X',
            direccion: 'Y',
            ubigeo: '080101',
          ),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'FORBIDDEN')
              .having((e) => e.requiereLogin, 'requiereLogin', isFalse),
        ),
      );
    });

    test('catálogo lee X-Catalogo-Origen (almacen-mock / local)', () async {
      backend.on(
        'GET',
        '/productos',
        (_) => http.Response.bytes(
          utf8.encode('[$productoJson]'),
          200,
          headers: {
            'content-type': 'application/json',
            'x-catalogo-origen': 'almacen-mock',
          },
        ),
      );
      final c = await ApiProductoRepository(backend.api(settings, 'jwt')).catalogo();
      expect(c.productos.single.id, 4);
      expect(c.origen, Catalogo.origenAlmacenSimulado);

      // Sin header: se deduce del `origen` de cada producto (null si no viene).
      backend.on('GET', '/productos', (_) => jsonResponse('[$productoJson]'));
      final sinHeader = await ApiProductoRepository(backend.api(settings, 'jwt')).catalogo();
      expect(sinHeader.origenHeader, isNull);
      expect(sinHeader.origen, isNull);
    });

    test('verificarAcceso cuenta clientes', () async {
      backend.on('GET', '/clientes', (_) => jsonResponse('[$clienteJson]'));
      expect(await ApiConexionRepository(backend.api()).verificarAcceso(), 1);
    });
  });
}
