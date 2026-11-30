import 'dart:typed_data';

import '../../domain/entities/cliente.dart';
import '../../domain/entities/factura.dart';
import '../../domain/entities/producto.dart';
import '../../domain/entities/sesion.dart';
import '../../domain/entities/sunat_config.dart';
import '../../domain/repositories/repositories.dart';
import '../api/api_client.dart';
import '../mappers/json_mappers.dart';

class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository(this._api);

  final ApiClient _api;

  @override
  Future<Sesion> login(String usuario, String password) async =>
      AuthMapper.sesionFromTokenJson(
        await _api.post(
          '/auth/login',
          body: AuthMapper.loginToJson(usuario, password),
          auth: false,
        ),
      );

  @override
  Future<Usuario> yo() async =>
      AuthMapper.usuarioFromJson(await _api.get('/auth/me'));
}

class ApiClienteRepository implements ClienteRepository {
  ApiClienteRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<Cliente>> listar() async {
    final data = asJsonList(await _api.get('/clientes'));
    return data.map(ClienteMapper.fromJson).toList();
  }

  @override
  Future<Cliente> obtener(int id) async =>
      ClienteMapper.fromJson(await _api.get('/clientes/$id'));

  @override
  Future<Cliente> crear(NuevoCliente cliente) async => ClienteMapper.fromJson(
        await _api.post('/clientes', body: ClienteMapper.toCreateJson(cliente)),
      );
}

class ApiProductoRepository implements ProductoRepository {
  ApiProductoRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<Producto>> listar() async => (await catalogo()).productos;

  @override
  Future<Catalogo> catalogo() async {
    final r = await _api.getConHeaders('/productos');
    return Catalogo(
      productos: asJsonList(r.cuerpo).map(ProductoMapper.fromJson).toList(),
      origenHeader: r.headers['x-catalogo-origen'],
    );
  }

  @override
  Future<Producto> obtener(int id) async =>
      ProductoMapper.fromJson(await _api.get('/productos/$id'));

  @override
  Future<Producto> crear(NuevoProducto producto) async =>
      ProductoMapper.fromJson(
        await _api.post(
          '/productos',
          body: ProductoMapper.toCreateJson(producto),
        ),
      );

  @override
  Future<Producto> ajustarStock(int productoId, AjusteStock ajuste) async =>
      ProductoMapper.fromJson(
        await _api.post(
          '/productos/$productoId/ajustar-stock',
          body: ProductoMapper.ajusteToJson(ajuste),
        ),
      );
}

class ApiFacturaRepository implements FacturaRepository {
  ApiFacturaRepository(this._api);

  final ApiClient _api;

  @override
  Future<Factura> crear(NuevaFactura factura) async => FacturaMapper.fromJson(
        await _api.post('/facturas', body: FacturaMapper.toCreateJson(factura)),
      );

  @override
  Future<Factura> obtener(int id) async =>
      FacturaMapper.fromJson(await _api.get('/facturas/$id'));

  @override
  Future<SunatInfo> enviarASunat(int id) async =>
      SunatMapper.fromJson(await _api.post('/facturas/$id/enviar-sunat'));

  @override
  Future<String> xmlFirmado(int id) => _api.getText('/facturas/$id/sunat/xml');

  @override
  Future<VentaAlmacen> registrarEnAlmacen(int id) async =>
      FacturaMapper.ventaAlmacenFromJson(
        await _api.post('/facturas/$id/registrar-almacen'),
      );
}

class ApiSunatRepository implements SunatRepository {
  ApiSunatRepository(this._api);

  final ApiClient _api;

  @override
  Future<ConfiguracionSunat> configuracion() async =>
      SunatMapper.configuracionFromJson(await _api.get('/sunat/configuracion'));

  @override
  Future<ConfiguracionSunat> actualizar(ConfiguracionSunatInput input) async =>
      SunatMapper.configuracionFromJson(
        await _api.put(
          '/sunat/configuracion',
          body: SunatMapper.configuracionToJson(input),
        ),
      );

  @override
  Future<CertificadoSunat> subirCertificado(
    Uint8List pfx,
    String? password,
  ) async =>
      SunatMapper.certificadoFromJson(
        await _api.put(
          '/sunat/configuracion/certificado',
          body: SunatMapper.certificadoToJson(pfx, password),
        ),
      );

  @override
  Future<void> borrarCertificado() async {
    await _api.delete('/sunat/configuracion/certificado');
  }
}

class ApiConexionRepository implements ConexionRepository {
  ApiConexionRepository(this._api);

  final ApiClient _api;

  @override
  Future<void> ping() async {
    await _api.get('/ping', auth: false);
  }

  @override
  Future<int> verificarAcceso() async =>
      asJsonList(await _api.get('/clientes')).length;
}
