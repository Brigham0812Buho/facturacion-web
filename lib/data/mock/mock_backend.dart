import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../domain/documento.dart';

/// Backend simulado en memoria para el modo "Demo (sin backend)".
///
/// Responde con el MISMO contrato JSON que facturacion-api (incluidos los
/// errores `{"detail": {"code", "message"}}`), así que la app usa su
/// ApiClient, mappers y pantallas de siempre: solo cambia el http.Client.
/// Los datos viven mientras la app esté abierta.
///
/// Usuarios: admin/admin123 (ADMIN) y vendedor/vendedor123 (VENDEDOR).
class MockBackend {
  MockBackend._();

  /// Backend con datos de demostración (clientes, productos, SUNAT simulación).
  factory MockBackend.demo() => MockBackend._().._sembrar();

  /// URL ficticia: el MockClient no sale a la red.
  static const baseUrl = 'http://demo.local';

  static const _usuarios = {
    'admin': (password: 'admin123', id: 1, nombre: 'Administrador', rol: 'ADMIN'),
    'vendedor': (password: 'vendedor123', id: 2, nombre: 'Vendedor', rol: 'VENDEDOR'),
  };
  static const _duracionToken = Duration(hours: 8);

  final _clientes = <int, Map<String, Object?>>{};
  final _productos = <int, _Producto>{};
  final _facturas = <int, Map<String, Object?>>{};
  final _correlativos = <String, int>{'F001': 0, 'B001': 0};
  late Map<String, Object?> _sunat;
  int _sigCliente = 1, _sigProducto = 1, _sigFactura = 1;

  /// Cliente HTTP que atiende las peticiones en memoria.
  http.Client cliente() => MockClient(manejar);

  // ------------------------------------------------------------ datos demo
  void _sembrar() {
    for (final c in [
      ('ACME SAC', 'RUC', '20100070970', 'Av. El Sol 123, Cusco'),
      ('Juan Pérez Quispe', 'DNI', '12345678', null),
      ('Comercial Andina SAC', 'RUC', '20131312955', 'Jr. Lima 456, Lima'),
    ]) {
      final id = _sigCliente++;
      _clientes[id] = {
        'id': id,
        'nombre': c.$1,
        'tipo_documento': c.$2,
        'numero_documento': c.$3,
        'direccion': c.$4,
        'telefono': null,
        'email': null,
      };
    }
    for (final p in [
      _Producto.nuevo('ARROZ-1KG', 'Arroz extra 1 kg', '4.50', 120),
      _Producto.nuevo('ACEITE-1L', 'Aceite vegetal 1 L', '9.90', 60),
      _Producto.nuevo('BOLSA', 'Bolsa plástica', '0.10', 500, icbperUnit: '0.50'),
      _Producto.nuevo('LIBRO-ESC', 'Libro escolar', '35.00', 15, gravado: false),
      _Producto.nuevo('GASEOSA-500', 'Gaseosa 500 ml', '2.50', 0, iscRate: '17'),
      _Producto.nuevo('DESCONT', 'Producto descontinuado', '1.00', 10, activo: false),
    ]) {
      p.id = _sigProducto++;
      p.almacenRef = p.codigo; // en la demo vienen "del Almacén"
      _productos[p.id] = p;
    }
    _sunat = {
      'modo': 'simulacion',
      'ruc': '20000000001',
      'razon_social': 'EMPRESA DEMO SAC',
      'nombre_comercial': 'DEMO',
      'direccion': 'Av. Demo 123',
      'ubigeo': '080101',
      'cod_establecimiento': '0000',
      'usuario_sol': null,
      'clave_sol': null,
      'certificado': null,
      'actualizado_en': null,
      'actualizado_por': null,
    };
  }

  // ---------------------------------------------------------------- router
  Future<http.Response> manejar(http.Request r) async {
    try {
      final seg = r.url.pathSegments.where((s) => s.isNotEmpty).toList();
      final m = r.method;
      if (seg.length == 1 && seg[0] == 'ping' && m == 'GET') {
        return _ok({'msg': 'pong', 'modo': 'demo'});
      }
      if (seg.length == 2 && seg[0] == 'auth' && seg[1] == 'login' && m == 'POST') {
        return _login(_cuerpo(r));
      }

      final usuario = _autenticar(r);
      if (usuario == null) {
        return _error(401, 'UNAUTHORIZED', 'Falta iniciar sesión (header Authorization: Bearer <token>)');
      }
      if (seg.length == 2 && seg[0] == 'auth' && seg[1] == 'me' && m == 'GET') {
        return _ok(_usuarioJson(usuario));
      }

      switch (seg) {
        case ['clientes'] when m == 'GET':
          return _ok(_clientes.values.toList());
        case ['clientes'] when m == 'POST':
          return _crearCliente(_cuerpo(r));
        case ['clientes', final id] when m == 'GET':
          final cliente = _clientes[int.tryParse(id)];
          return cliente == null ? _error(404, null, 'Cliente no encontrado') : _ok(cliente);

        case ['productos'] when m == 'GET':
          // Como facturacion-api con ALMACEN_MODO=mock.
          return _ok(
            [for (final p in _productos.values) p.toJson()],
            200,
            {'x-catalogo-origen': 'almacen-mock'},
          );
        case ['productos'] when m == 'POST':
          return _crearProducto(_cuerpo(r));
        case ['productos', final id] when m == 'GET':
          final producto = _productos[int.tryParse(id)];
          return producto == null ? _error(404, null, 'Producto no encontrado') : _ok(producto.toJson());
        case ['productos', final id, 'ajustar-stock'] when m == 'POST':
          return _ajustarStock(int.tryParse(id), _cuerpo(r));

        case ['facturas'] when m == 'POST':
          return _crearFactura(_cuerpo(r));
        case ['facturas', final id] when m == 'GET':
          final factura = _facturas[int.tryParse(id)];
          return factura == null ? _error(404, null, 'Factura no encontrada') : _ok(factura);
        case ['facturas', final id, 'enviar-sunat'] when m == 'POST':
          return _enviarSunat(int.tryParse(id));
        case ['facturas', final id, 'sunat'] when m == 'GET':
          final conSunat = _facturas[int.tryParse(id)];
          return conSunat == null
              ? _error(404, 'INVOICE_NOT_FOUND', 'Factura no encontrada')
              : _ok(conSunat['sunat']);
        case ['facturas', final id, 'sunat', 'xml'] when m == 'GET':
          return _xml(int.tryParse(id));
        case ['facturas', final id, 'registrar-almacen'] when m == 'POST':
          final conAlmacen = _facturas[int.tryParse(id)];
          return conAlmacen == null ? _error(404, null, 'Factura no encontrada') : _ok(conAlmacen['almacen']);

        case ['sunat', 'configuracion'] when m == 'GET':
          return _ok(_configuracionJson());
        case ['sunat', 'configuracion'] when m == 'PUT':
          return _soloAdmin(usuario) ?? _actualizarSunat(usuario, _cuerpo(r));
        case ['sunat', 'configuracion', 'certificado'] when m == 'PUT':
          return _soloAdmin(usuario) ?? _subirCertificado(usuario, _cuerpo(r));
        case ['sunat', 'configuracion', 'certificado'] when m == 'DELETE':
          final prohibido = _soloAdmin(usuario);
          if (prohibido != null) return prohibido;
          _sunat['certificado'] = null;
          return http.Response('', 204);
      }
      return _error(404, null, 'Not Found');
    } on _ErrorApi catch (e) {
      return e.respuesta;
    } on FormatException {
      return _error(422, null, 'JSON inválido');
    }
  }

  // ---------------------------------------------------------------- auth
  http.Response _login(Map<String, Object?> body) {
    final usuario = '${body['usuario'] ?? ''}'.trim();
    final u = _usuarios[usuario];
    if (u == null || body['password'] != u.password) {
      return _error(401, 'INVALID_CREDENTIALS', 'Usuario o contraseña incorrectos');
    }
    return _ok({
      'access_token': 'demo.$usuario.${DateTime.now().millisecondsSinceEpoch}',
      'token_type': 'bearer',
      'expira_en': _duracionToken.inSeconds,
      'usuario': _usuarioJson(usuario),
    });
  }

  String? _autenticar(http.Request r) {
    final auth = r.headers['Authorization'] ?? r.headers['authorization'] ?? '';
    final partes = auth.split(' ');
    if (partes.length != 2 || partes[0] != 'Bearer') return null;
    final token = partes[1].split('.');
    if (token.length != 3 || token[0] != 'demo') return null;
    return _usuarios.containsKey(token[1]) ? token[1] : null;
  }

  Map<String, Object?> _usuarioJson(String usuario) {
    final u = _usuarios[usuario]!;
    return {'id': u.id, 'usuario': usuario, 'nombre': u.nombre, 'rol': u.rol};
  }

  http.Response? _soloAdmin(String usuario) => _usuarios[usuario]!.rol == 'ADMIN'
      ? null
      : _error(403, 'FORBIDDEN', 'Solo un administrador puede hacer esto');

  // ---------------------------------------------------------------- clientes
  http.Response _crearCliente(Map<String, Object?> b) {
    final nombre = _texto(b, 'nombre', requerido: true, max: 150)!;
    final tipo = TipoDocumento.fromCode('${b['tipo_documento'] ?? 'RUC'}');
    if (tipo == null) throw _ErrorApi.validacion('tipo_documento', 'Debe ser RUC o DNI');
    final numero = _texto(b, 'numero_documento', requerido: true, max: 11)!;
    final error = validarNumeroDocumento(tipo, numero);
    if (error != null) throw _ErrorApi(400, 'INVALID_DOCUMENT', error);
    final duplicado = _clientes.values.any(
      (c) => c['tipo_documento'] == tipo.code && c['numero_documento'] == numero,
    );
    if (duplicado) {
      throw _ErrorApi(409, 'DUPLICATE_CUSTOMER', 'Ya existe un cliente con ${tipo.code} $numero');
    }
    final id = _sigCliente++;
    _clientes[id] = {
      'id': id,
      'nombre': nombre,
      'tipo_documento': tipo.code,
      'numero_documento': numero,
      'direccion': _texto(b, 'direccion', max: 300),
      'telefono': _texto(b, 'telefono', max: 50),
      'email': _texto(b, 'email', max: 150),
    };
    return _ok(_clientes[id], 201);
  }

  // ---------------------------------------------------------------- productos
  http.Response _crearProducto(Map<String, Object?> b) {
    final codigo = _texto(b, 'codigo', requerido: true, max: 50)!;
    if (_productos.values.any((p) => p.codigo.toLowerCase() == codigo.toLowerCase())) {
      throw _ErrorApi(409, 'DUPLICATE_PRODUCT', 'Ya existe un producto con código $codigo');
    }
    final precio = _decimal(b, 'precio', requerido: true)!;
    if (precio <= Decimal.zero) throw _ErrorApi.validacion('precio', 'Input should be greater than 0');
    final stock = _entero(b, 'stock') ?? 0;
    if (stock < 0) throw _ErrorApi.validacion('stock', 'Input should be greater than or equal to 0');
    final p = _Producto(
      codigo: codigo,
      descripcion: _texto(b, 'descripcion', requerido: true, max: 150)!,
      precio: precio,
      stock: stock,
      gravado: (_entero(b, 'gravado_igv') ?? 1) == 1,
      igvRate: _decimal(b, 'producto_igv_rate'),
      iscRate: _decimal(b, 'isc_rate') ?? Decimal.zero,
      icbperUnit: _decimal(b, 'icbper_unit') ?? Decimal.zero,
      icbperGravado: (_entero(b, 'icbper_gravado') ?? 1) == 1,
      almacenRef: _texto(b, 'almacen_producto_ref', max: 100),
    )..id = _sigProducto++;
    _productos[p.id] = p;
    return _ok(p.toJson(), 201);
  }

  http.Response _ajustarStock(int? id, Map<String, Object?> b) {
    final p = _productos[id];
    if (p == null) throw _ErrorApi(404, 'PRODUCT_NOT_FOUND', 'Producto $id no encontrado');
    final delta = _entero(b, 'delta', requerido: true)!;
    if (delta == 0) throw _ErrorApi.validacion('delta', 'Value error, delta no puede ser 0');
    final motivo = _texto(b, 'motivo', max: 50) ?? 'AJUSTE';
    if (motivo.isEmpty) throw _ErrorApi.validacion('motivo', 'String should have at least 1 character');
    if (p.stock + delta < 0) {
      throw _ErrorApi(409, 'INSUFFICIENT_STOCK', 'Stock insuficiente para: ${p.descripcion}');
    }
    p.stock += delta;
    return _ok(p.toJson());
  }

  // ---------------------------------------------------------------- facturas
  http.Response _crearFactura(Map<String, Object?> b) {
    final clienteId = _entero(b, 'cliente_id', requerido: true)!;
    final tipo = '${b['tipo_comprobante'] ?? 'FACTURA'}'.toUpperCase();
    if (tipo != 'FACTURA' && tipo != 'BOLETA') {
      throw _ErrorApi.validacion('tipo_comprobante', "String should match pattern '^(FACTURA|BOLETA)\$'");
    }
    final items = b['items'];
    if (items is! List || items.isEmpty) throw _ErrorApi(400, 'EMPTY_ITEMS', 'La factura no tiene ítems');

    final cliente = _clientes[clienteId];
    if (cliente == null) throw _ErrorApi(404, 'CUSTOMER_NOT_FOUND', 'Cliente $clienteId no encontrado');
    if (tipo == 'FACTURA' && cliente['tipo_documento'] != 'RUC') {
      throw _ErrorApi(422, 'INVALID_CUSTOMER_DOC', 'Una FACTURA requiere un cliente con RUC; usa BOLETA');
    }

    // Mismo producto varias veces = una sola línea.
    final cantidades = <int, int>{};
    for (final it in items) {
      if (it is! Map) throw _ErrorApi.validacion('items', 'Ítem inválido');
      final pid = it['producto_id'], cant = it['cantidad'];
      if (pid is! int || cant is! int) throw _ErrorApi.validacion('items', 'producto_id y cantidad son enteros');
      if (cant <= 0) throw _ErrorApi(400, 'INVALID_QUANTITY', 'Cantidad inválida para el producto $pid');
      cantidades[pid] = (cantidades[pid] ?? 0) + cant;
    }
    // Validar todo antes de descontar (todo o nada, como el SP).
    for (final e in cantidades.entries) {
      final p = _productos[e.key];
      if (p == null) throw _ErrorApi(404, 'PRODUCT_NOT_FOUND', 'Producto ${e.key} no encontrado');
      if (!p.activo) throw _ErrorApi(409, 'PRODUCT_INACTIVE', 'El producto ${p.descripcion} está inactivo');
      if (p.stock < e.value) {
        throw _ErrorApi(409, 'INSUFFICIENT_STOCK', 'Stock insuficiente para: ${p.descripcion}');
      }
    }

    final lineas = <Map<String, Object?>>[];
    var subtotal = Decimal.zero, igv = Decimal.zero, isc = Decimal.zero, icbper = Decimal.zero;
    for (final e in cantidades.entries) {
      final p = _productos[e.key]!..stock -= e.value;
      final cant = Decimal.fromInt(e.value);
      final importe = (p.precio * cant).round(scale: 2);
      final lineaIsc = _r2(importe * p.iscRate, 100);
      final tasa = p.igvRate ?? Decimal.parse('0.18');
      final lineaIgv = p.gravado ? _r2((importe + lineaIsc) * tasa, 1) : Decimal.zero;
      final lineaIcbper = (p.icbperUnit * cant).round(scale: 2);
      subtotal += importe;
      igv += lineaIgv;
      isc += lineaIsc;
      icbper += lineaIcbper;
      lineas.add({
        'producto_id': p.id,
        'cantidad': e.value,
        'precio_unitario': _n(p.precio),
        'importe': _n(importe),
        'igv': _n(lineaIgv),
        'isc': _n(lineaIsc),
        'icbper': _n(lineaIcbper),
      });
    }

    final serie = tipo == 'FACTURA' ? 'F001' : 'B001';
    final numero = (_correlativos[serie]! + 1).toString().padLeft(8, '0');
    _correlativos[serie] = _correlativos[serie]! + 1;
    final ahora = _ahora();
    final id = _sigFactura++;
    final simulacion = _sunat['modo'] == 'simulacion';
    final factura = <String, Object?>{
      'id': id,
      'cliente_id': clienteId,
      'fecha': ahora,
      'moneda': 'PEN',
      'tipo_comprobante': tipo,
      'serie': serie,
      'numero': numero,
      'numero_completo': '$serie-$numero',
      'estado': 'EMITIDA',
      'subtotal': _n(subtotal),
      'igv': _n(igv),
      'isc': _n(isc),
      'icbper': _n(icbper),
      'total': _n(subtotal + igv + isc + icbper),
      'items': lineas,
      'notas': _texto(b, 'notas', max: 500),
      'sunat': <String, Object?>{
        'estado': simulacion ? 'SIMULADO' : 'ACEPTADO',
        'entorno': _sunat['modo'],
        'nombre_archivo': '${_sunat['ruc']}-${tipo == 'FACTURA' ? '01' : '03'}-$serie-$numero',
        'hash': base64Encode(utf8.encode('demo-$serie-$numero')),
        'codigo_respuesta': simulacion ? null : '0',
        'descripcion': simulacion
            ? 'XML generado y firmado (modo demo, no se envió)'
            : 'La ${tipo == 'FACTURA' ? 'Factura' : 'Boleta'} $serie-$numero ha sido aceptada (demo)',
        'observaciones': <String>[],
        'intentos': 1,
        'ultimo_envio': ahora,
        'tiene_xml': true,
        'tiene_cdr': !simulacion,
      },
      'almacen': <String, Object?>{
        'estado': 'REGISTRADA',
        'mensaje': 'Stock descontado en Almacén (demo, $serie-$numero)',
        'intentos': 1,
        'ultimo_intento': ahora,
      },
    };
    _facturas[id] = factura;
    return _ok(factura, 201);
  }

  http.Response _enviarSunat(int? id) {
    final f = _facturas[id];
    if (f == null) throw _ErrorApi(404, 'INVOICE_NOT_FOUND', 'Factura $id no encontrada');
    final s = f['sunat']! as Map<String, Object?>;
    final estado = s['estado'];
    final simulacion = _sunat['modo'] == 'simulacion';
    final permitido = estado == 'PENDIENTE' || estado == 'ERROR' || (estado == 'SIMULADO' && !simulacion);
    if (!permitido) {
      throw _ErrorApi(409, 'ALREADY_SENT', 'El comprobante ya fue procesado (${s['estado']})');
    }
    s
      ..['estado'] = simulacion ? 'SIMULADO' : 'ACEPTADO'
      ..['entorno'] = _sunat['modo']
      ..['codigo_respuesta'] = simulacion ? null : '0'
      ..['descripcion'] = simulacion ? 'Generado en modo demo' : 'Aceptado (demo)'
      ..['intentos'] = (s['intentos']! as int) + 1
      ..['ultimo_envio'] = _ahora()
      ..['tiene_cdr'] = !simulacion;
    return _ok(s);
  }

  http.Response _xml(int? id) {
    final f = _facturas[id];
    if (f == null) throw _ErrorApi(404, 'FILE_NOT_FOUND', 'La factura no tiene XML');
    final xml = '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2">\n'
        '  <!-- Documento de DEMOSTRACIÓN: no tiene validez tributaria -->\n'
        '  <cbc:ID>${f['numero_completo']}</cbc:ID>\n'
        '  <cbc:IssueDate>${'${f['fecha']}'.substring(0, 10)}</cbc:IssueDate>\n'
        '  <cbc:DocumentCurrencyCode>PEN</cbc:DocumentCurrencyCode>\n'
        '  <cbc:PayableAmount currencyID="PEN">${f['total']}</cbc:PayableAmount>\n'
        '</Invoice>\n';
    return http.Response.bytes(utf8.encode(xml), 200, headers: {'content-type': 'application/xml'});
  }

  // ---------------------------------------------------------------- SUNAT
  Map<String, Object?> _configuracionJson() {
    final modo = _sunat['modo']! as String;
    final cert = _sunat['certificado'] as Map<String, Object?>?;
    return {
      'modo': modo,
      'envia_a_sunat': modo != 'simulacion',
      'endpoint': modo == 'simulacion' ? null : 'https://demo.local/$modo/billService',
      'origen': 'base_de_datos',
      'emisor': {
        for (final k in ['ruc', 'razon_social', 'nombre_comercial', 'direccion', 'ubigeo', 'cod_establecimiento'])
          k: _sunat[k] ?? '',
      },
      'usuario_sol': _sunat['usuario_sol'],
      'clave_sol_configurada': _sunat['clave_sol'] != null,
      'certificado': cert ?? {'configurado': false, 'autofirmado': true, 'sujeto': null, 'vence': null},
      'suscripcion': {'activa': true, 'plan': 'DEMO', 'mensaje': 'Modo demo sin backend'},
      'advertencias': [
        'Modo demo: nada se envía a SUNAT.',
        if (cert == null) 'Certificado autofirmado: válido solo para simulación y beta.',
      ],
      'actualizado_en': _sunat['actualizado_en'],
      'actualizado_por': _sunat['actualizado_por'],
    };
  }

  http.Response _actualizarSunat(String usuario, Map<String, Object?> b) {
    final modo = '${b['modo'] ?? ''}';
    if (!['simulacion', 'beta', 'produccion'].contains(modo)) {
      throw _ErrorApi.validacion('modo', "String should match pattern '^(simulacion|beta|produccion)\$'");
    }
    final ruc = _texto(b, 'ruc', requerido: true)!;
    if (!RegExp(r'^\d{11}$').hasMatch(ruc)) throw _ErrorApi.validacion('ruc', 'RUC de 11 dígitos');
    final ubigeo = _texto(b, 'ubigeo', requerido: true)!;
    if (!RegExp(r'^\d{6}$').hasMatch(ubigeo)) throw _ErrorApi.validacion('ubigeo', 'Ubigeo de 6 dígitos');
    final claveNueva = b.containsKey('clave_sol') && b['clave_sol'] != null ? '${b['clave_sol']}' : null;
    final clave = claveNueva == null ? _sunat['clave_sol'] : (claveNueva.isEmpty ? null : claveNueva);
    if (modo == 'produccion' && (clave == null || _sunat['certificado'] == null)) {
      throw _ErrorApi(
        422,
        'INVALID_SUNAT_CONFIG',
        'Producción exige clave SOL y un certificado .pfx cargado',
      );
    }
    _sunat
      ..['modo'] = modo
      ..['ruc'] = ruc
      ..['razon_social'] = _texto(b, 'razon_social', requerido: true, max: 200)
      ..['nombre_comercial'] = _texto(b, 'nombre_comercial', max: 200)
      ..['direccion'] = _texto(b, 'direccion', requerido: true, max: 300)
      ..['ubigeo'] = ubigeo
      ..['cod_establecimiento'] = _texto(b, 'cod_establecimiento') ?? '0000'
      ..['usuario_sol'] = _texto(b, 'usuario_sol', max: 50)
      ..['clave_sol'] = clave
      ..['actualizado_en'] = _ahora()
      ..['actualizado_por'] = usuario;
    return _ok(_configuracionJson());
  }

  http.Response _subirCertificado(String usuario, Map<String, Object?> b) {
    try {
      if (base64Decode('${b['archivo_base64'] ?? ''}').isEmpty) throw const FormatException();
    } on FormatException {
      throw _ErrorApi(422, 'INVALID_CERTIFICATE', 'archivo_base64 no es base64 válido');
    }
    final cert = <String, Object?>{
      'configurado': true,
      'autofirmado': false,
      'sujeto': 'CN=Certificado de demostración',
      'vence': DateTime.now().toUtc().add(const Duration(days: 365)).toIso8601String(),
    };
    _sunat
      ..['certificado'] = cert
      ..['actualizado_en'] = _ahora()
      ..['actualizado_por'] = usuario;
    return _ok(cert);
  }

  // ---------------------------------------------------------------- utilidades
  static String _ahora() => DateTime.now().toUtc().toIso8601String();

  /// a * b / divisor, redondeado a 2 decimales.
  static Decimal _r2(Decimal a, int divisor) =>
      (a / Decimal.fromInt(divisor)).toDecimal(scaleOnInfinitePrecision: 10).round(scale: 2);

  static num _n(Decimal d) => num.parse(d.toString());

  static Map<String, Object?> _cuerpo(http.Request r) {
    if (r.body.trim().isEmpty) return {};
    final datos = jsonDecode(r.body);
    if (datos is! Map) throw _ErrorApi.validacion('body', 'Se esperaba un objeto JSON');
    return datos.cast<String, Object?>();
  }

  static String? _texto(Map<String, Object?> b, String k, {bool requerido = false, int? max}) {
    final v = b[k];
    final t = v == null ? null : '$v'.trim();
    if (t == null || t.isEmpty) {
      if (requerido) throw _ErrorApi.validacion(k, 'Field required');
      return null;
    }
    if (max != null && t.length > max) {
      throw _ErrorApi.validacion(k, 'String should have at most $max characters');
    }
    return t;
  }

  static int? _entero(Map<String, Object?> b, String k, {bool requerido = false}) {
    final v = b[k];
    if (v == null) {
      if (requerido) throw _ErrorApi.validacion(k, 'Field required');
      return null;
    }
    if (v is int) return v;
    final n = int.tryParse('$v');
    if (n == null) throw _ErrorApi.validacion(k, 'Input should be a valid integer');
    return n;
  }

  static Decimal? _decimal(Map<String, Object?> b, String k, {bool requerido = false}) {
    final v = b[k];
    if (v == null) {
      if (requerido) throw _ErrorApi.validacion(k, 'Field required');
      return null;
    }
    final d = Decimal.tryParse('$v');
    if (d == null) throw _ErrorApi.validacion(k, 'Input should be a valid decimal');
    return d;
  }

  static http.Response _ok(Object? json, [int status = 200, Map<String, String> extra = const {}]) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(json)),
        status,
        headers: {'content-type': 'application/json', ...extra},
      );

  /// code null = error estilo FastAPI con detail como texto (p. ej. 404).
  static http.Response _error(int status, String? code, String message) => _ok(
        {'detail': code == null ? message : {'code': code, 'message': message}},
        status,
      );
}

class _ErrorApi implements Exception {
  _ErrorApi(int status, String code, String message)
      : respuesta = MockBackend._error(status, code, message);

  /// Error de validación con el formato de FastAPI (detail como lista).
  _ErrorApi.validacion(String campo, String mensaje)
      : respuesta = MockBackend._ok({
          'detail': [
            {
              'type': 'value_error',
              'loc': ['body', campo],
              'msg': mensaje,
            },
          ],
        }, 422);

  final http.Response respuesta;
}

class _Producto {
  _Producto({
    required this.codigo,
    required this.descripcion,
    required this.precio,
    required this.stock,
    this.activo = true,
    this.gravado = true,
    this.igvRate,
    Decimal? iscRate,
    Decimal? icbperUnit,
    this.icbperGravado = true,
    this.almacenRef,
  })  : iscRate = iscRate ?? Decimal.zero,
        icbperUnit = icbperUnit ?? Decimal.zero;

  factory _Producto.nuevo(
    String codigo,
    String descripcion,
    String precio,
    int stock, {
    bool gravado = true,
    bool activo = true,
    String? iscRate,
    String? icbperUnit,
  }) =>
      _Producto(
        codigo: codigo,
        descripcion: descripcion,
        precio: Decimal.parse(precio),
        stock: stock,
        gravado: gravado,
        activo: activo,
        iscRate: iscRate == null ? null : Decimal.parse(iscRate),
        icbperUnit: icbperUnit == null ? null : Decimal.parse(icbperUnit),
      );

  int id = 0;
  final String codigo;
  final String descripcion;
  final Decimal precio;
  int stock;
  final bool activo;
  final bool gravado;
  final Decimal? igvRate;
  final Decimal iscRate;
  final Decimal icbperUnit;
  final bool icbperGravado;
  String? almacenRef;

  Map<String, Object?> toJson() => {
        'id': id,
        'codigo': codigo,
        'descripcion': descripcion,
        'precio': MockBackend._n(precio),
        'stock': stock,
        'activo': activo ? 1 : 0,
        'gravado_igv': gravado ? 1 : 0,
        'producto_igv_rate': igvRate == null ? null : MockBackend._n(igvRate!),
        'isc_rate': MockBackend._n(iscRate),
        'icbper_unit': MockBackend._n(icbperUnit),
        'icbper_gravado': icbperGravado ? 1 : 0,
        'almacen_producto_ref': almacenRef,
        'origen': almacenRef == null ? 'local' : 'almacen',
      };
}
