import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:facturacion_movil/data/api/api_client.dart';
import 'package:facturacion_movil/data/mock/mock_backend.dart';
import 'package:facturacion_movil/data/repositories/api_repositories.dart';
import 'package:facturacion_movil/domain/api_exception.dart';
import 'package:facturacion_movil/domain/documento.dart';
import 'package:facturacion_movil/domain/entities/api_settings.dart';
import 'package:facturacion_movil/domain/entities/cliente.dart';
import 'package:facturacion_movil/domain/entities/factura.dart';
import 'package:facturacion_movil/domain/entities/producto.dart';
import 'package:facturacion_movil/domain/entities/sunat_config.dart';
import 'package:flutter_test/flutter_test.dart';

const _demo = ApiSettings(baseUrl: MockBackend.baseUrl, modo: ModoConexion.demo);

Matcher _codigo(String code) =>
    throwsA(isA<ApiException>().having((e) => e.code, 'code', code));

/// Modo Demo: el mismo ApiClient + repositorios que en producción, pero el
/// http.Client es el backend en memoria.
void main() {
  late MockBackend backend;

  setUp(() => backend = MockBackend.demo());

  Future<ApiClient> sesion([String usuario = 'admin', String password = 'admin123']) async {
    final anonimo = ApiClient(httpClient: backend.cliente(), settings: _demo);
    final s = await ApiAuthRepository(anonimo).login(usuario, password);
    return ApiClient(httpClient: backend.cliente(), settings: _demo, token: s.token);
  }

  test('ping y login con usuarios demo; sin token responde 401', () async {
    final anonimo = ApiClient(httpClient: backend.cliente(), settings: _demo);
    await ApiConexionRepository(anonimo).ping();
    await expectLater(ApiClienteRepository(anonimo).listar(), _codigo('UNAUTHORIZED'));
    await expectLater(
      ApiAuthRepository(anonimo).login('admin', 'mala'),
      _codigo('INVALID_CREDENTIALS'),
    );
    final api = await sesion('vendedor', 'vendedor123');
    expect((await ApiAuthRepository(api).yo()).rol, 'VENDEDOR');
  });

  test('datos de ejemplo: clientes RUC/DNI y catálogo "del Almacén"', () async {
    final api = await sesion();
    final clientes = await ApiClienteRepository(api).listar();
    expect(clientes.length, 3);
    expect(clientes.where((c) => c.tieneRuc).length, 2);
    final productos = await ApiProductoRepository(api).listar();
    expect(productos.length, greaterThanOrEqualTo(5));
    expect(origenCatalogo(productos), Producto.origenAlmacen);
    final catalogo = await ApiProductoRepository(api).catalogo();
    expect(catalogo.origen, Catalogo.origenAlmacenSimulado);
    expect(productos.any((p) => !p.activo), isTrue);
  });

  test('emitir factura calcula IGV/ICBPER, descuenta stock y numera', () async {
    final api = await sesion();
    final productos = await ApiProductoRepository(api).listar();
    final arroz = productos.firstWhere((p) => p.codigo == 'ARROZ-1KG');
    final bolsa = productos.firstWhere((p) => p.codigo == 'BOLSA');

    final f = await ApiFacturaRepository(api).crear(
      NuevaFactura(
        clienteId: 1, // ACME SAC (RUC)
        tipoComprobante: TipoComprobante.factura,
        items: [
          NuevaFacturaItem(productoId: arroz.id, cantidad: 2), // 9.00 + IGV 1.62
          NuevaFacturaItem(productoId: bolsa.id, cantidad: 1), // 0.10 + IGV 0.02 + ICBPER 0.50
        ],
      ),
    );
    expect(f.numeroCompleto, 'F001-00000001');
    expect(f.subtotal, Decimal.parse('9.10'));
    expect(f.igv, Decimal.parse('1.64'));
    expect(f.icbper, Decimal.parse('0.50'));
    expect(f.total, Decimal.parse('11.24'));
    expect(f.subtotal + f.igv + f.isc + f.icbper, f.total);
    expect(f.fecha!.isUtc, isTrue);
    expect(f.sunat!.estado, SunatEstado.simulado);
    expect(f.almacen!.estado, EstadoVentaAlmacen.registrada);

    final despues = await ApiProductoRepository(api).obtener(arroz.id);
    expect(despues.stock, arroz.stock - 2);
    expect((await ApiFacturaRepository(api).obtener(f.id)).total, f.total);
    expect(await ApiFacturaRepository(api).xmlFirmado(f.id), contains('F001-00000001'));

    final boleta = await ApiFacturaRepository(api).crear(
      NuevaFactura(
        clienteId: 2,
        tipoComprobante: TipoComprobante.boleta,
        items: [NuevaFacturaItem(productoId: arroz.id, cantidad: 1)],
      ),
    );
    expect(boleta.numeroCompleto, 'B001-00000001');
  });

  test('errores de negocio iguales a la API', () async {
    final api = await sesion();
    final facturas = ApiFacturaRepository(api);
    final productos = await ApiProductoRepository(api).listar();
    final arroz = productos.firstWhere((p) => p.codigo == 'ARROZ-1KG');
    final sinStock = productos.firstWhere((p) => p.stock == 0);
    final inactivo = productos.firstWhere((p) => !p.activo);

    NuevaFactura f(int cliente, TipoComprobante t, int producto, int cant) => NuevaFactura(
          clienteId: cliente,
          tipoComprobante: t,
          items: [NuevaFacturaItem(productoId: producto, cantidad: cant)],
        );

    await expectLater(
      facturas.crear(f(2, TipoComprobante.factura, arroz.id, 1)),
      _codigo('INVALID_CUSTOMER_DOC'),
    );
    await expectLater(
      facturas.crear(f(1, TipoComprobante.factura, sinStock.id, 1)),
      _codigo('INSUFFICIENT_STOCK'),
    );
    await expectLater(
      facturas.crear(f(1, TipoComprobante.factura, inactivo.id, 1)),
      _codigo('PRODUCT_INACTIVE'),
    );
    await expectLater(
      facturas.crear(f(99, TipoComprobante.boleta, arroz.id, 1)),
      _codigo('CUSTOMER_NOT_FOUND'),
    );
    await expectLater(
      ApiClienteRepository(api).crear(
        const NuevoCliente(
          nombre: 'Otro',
          tipoDocumento: TipoDocumento.ruc,
          numeroDocumento: '20100070970',
        ),
      ),
      _codigo('DUPLICATE_CUSTOMER'),
    );
    await expectLater(
      ApiProductoRepository(api).ajustarStock(sinStock.id, const AjusteStock(delta: -1)),
      _codigo('INSUFFICIENT_STOCK'),
    );
  });

  test('alta de cliente, producto local y ajuste de stock', () async {
    final api = await sesion();
    final c = await ApiClienteRepository(api).crear(
      const NuevoCliente(nombre: 'Ana', tipoDocumento: TipoDocumento.dni, numeroDocumento: '87654321'),
    );
    expect(c.id, 4);
    final p = await ApiProductoRepository(api).crear(
      NuevoProducto(codigo: 'NUEVO', descripcion: 'Nuevo', precio: Decimal.parse('3.50'), stock: 5),
    );
    expect(p.origen, Producto.origenLocal);
    final ajustado = await ApiProductoRepository(api).ajustarStock(p.id, const AjusteStock(delta: 10));
    expect(ajustado.stock, 15);
  });

  test('SUNAT: vendedor no edita; admin pasa a beta y reenvía un SIMULADO', () async {
    final vendedor = await sesion('vendedor', 'vendedor123');
    final input = const ConfiguracionSunatInput(
      modo: ModoSunat.beta,
      ruc: '20000000001',
      razonSocial: 'EMPRESA DEMO SAC',
      direccion: 'Av. Demo 123',
      ubigeo: '080101',
    );
    await expectLater(ApiSunatRepository(vendedor).actualizar(input), _codigo('FORBIDDEN'));

    final admin = await sesion();
    final f = await ApiFacturaRepository(admin).crear(
      const NuevaFactura(
        clienteId: 2,
        tipoComprobante: TipoComprobante.boleta,
        items: [NuevaFacturaItem(productoId: 1, cantidad: 1)],
      ),
    );
    // En simulación un SIMULADO no se reenvía.
    await expectLater(ApiFacturaRepository(admin).enviarASunat(f.id), _codigo('ALREADY_SENT'));

    final conf = await ApiSunatRepository(admin).actualizar(input);
    expect(conf.modo, ModoSunat.beta);
    expect(conf.enviaASunat, isTrue);
    final s = await ApiFacturaRepository(admin).enviarASunat(f.id);
    expect(s.estado, SunatEstado.aceptado);
    expect(s.intentos, 2);

    // Producción exige clave SOL y certificado.
    await expectLater(
      ApiSunatRepository(admin).actualizar(
        const ConfiguracionSunatInput(
          modo: ModoSunat.produccion,
          ruc: '20000000001',
          razonSocial: 'X',
          direccion: 'Y',
          ubigeo: '080101',
        ),
      ),
      _codigo('INVALID_SUNAT_CONFIG'),
    );
    final cert = await ApiSunatRepository(admin).subirCertificado(Uint8List.fromList([1, 2, 3]), 'x');
    expect(cert.configurado, isTrue);
    await ApiSunatRepository(admin).borrarCertificado();
    expect((await ApiSunatRepository(admin).configuracion()).certificado.configurado, isFalse);
  });

  test('registrar en almacén devuelve el estado guardado', () async {
    final api = await sesion();
    final f = await ApiFacturaRepository(api).crear(
      const NuevaFactura(
        clienteId: 2,
        tipoComprobante: TipoComprobante.boleta,
        items: [NuevaFacturaItem(productoId: 2, cantidad: 1)],
      ),
    );
    final v = await ApiFacturaRepository(api).registrarEnAlmacen(f.id);
    expect(v.estado, EstadoVentaAlmacen.registrada);
  });
}
