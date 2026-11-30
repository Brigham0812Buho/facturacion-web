import 'dart:typed_data';

import '../entities/api_settings.dart';
import '../entities/cliente.dart';
import '../entities/factura.dart';
import '../entities/producto.dart';
import '../entities/sesion.dart';
import '../entities/sunat_config.dart';

/// Contratos que la capa de presentación usa. Las implementaciones viven en
/// `lib/data/` (HTTP, almacenamiento seguro, preferencias).
/// Todas las operaciones remotas lanzan `ApiException` ante errores.

abstract interface class AuthRepository {
  /// `POST /auth/login`.
  Future<Sesion> login(String usuario, String password);

  /// `GET /auth/me`.
  Future<Usuario> yo();
}

abstract interface class ClienteRepository {
  Future<List<Cliente>> listar();
  Future<Cliente> obtener(int id);
  Future<Cliente> crear(NuevoCliente cliente);
}

abstract interface class ProductoRepository {
  Future<List<Producto>> listar();

  /// `GET /productos` con el origen del catálogo (header X-Catalogo-Origen).
  Future<Catalogo> catalogo();
  Future<Producto> obtener(int id);
  Future<Producto> crear(NuevoProducto producto);
  Future<Producto> ajustarStock(int productoId, AjusteStock ajuste);
}

abstract interface class FacturaRepository {
  Future<Factura> crear(NuevaFactura factura);
  Future<Factura> obtener(int id);

  /// `POST /facturas/{id}/enviar-sunat`. Devuelve el nuevo estado SUNAT.
  Future<SunatInfo> enviarASunat(int id);

  /// `GET /facturas/{id}/sunat/xml` (XML UBL firmado).
  Future<String> xmlFirmado(int id);

  /// `POST /facturas/{id}/registrar-almacen`: reintenta descontar el stock
  /// en Almacén (idempotente). Devuelve el nuevo estado.
  Future<VentaAlmacen> registrarEnAlmacen(int id);
}

abstract interface class SunatRepository {
  /// `GET /sunat/configuracion` (cualquier usuario).
  Future<ConfiguracionSunat> configuracion();

  /// `PUT /sunat/configuracion` (solo ADMIN).
  Future<ConfiguracionSunat> actualizar(ConfiguracionSunatInput input);

  /// `PUT /sunat/configuracion/certificado` (solo ADMIN).
  Future<CertificadoSunat> subirCertificado(Uint8List pfx, String? password);

  /// `DELETE /sunat/configuracion/certificado` (solo ADMIN).
  Future<void> borrarCertificado();
}

/// Prueba de conectividad para la pantalla de Configuración.
abstract interface class ConexionRepository {
  /// `GET /ping` (sin autenticación).
  Future<void> ping();

  /// `GET /clientes` (verifica el token). Devuelve cuántos hay.
  Future<int> verificarAcceso();
}

abstract interface class SettingsRepository {
  Future<ApiSettings> load();
  Future<void> save(ApiSettings settings);
}

abstract interface class SesionStorage {
  Future<Sesion?> load();
  Future<void> save(Sesion sesion);
  Future<void> clear();
}

/// Historial local de comprobantes emitidos desde esta app.
abstract interface class FacturaHistoryRepository {
  List<FacturaResumen> listar(String baseUrl);
  Future<void> agregar(String baseUrl, FacturaResumen resumen);

  /// Reemplaza la entrada con el mismo id sin cambiar su posición.
  Future<void> actualizar(String baseUrl, FacturaResumen resumen);
  Future<void> eliminar(String baseUrl, int facturaId);
}
