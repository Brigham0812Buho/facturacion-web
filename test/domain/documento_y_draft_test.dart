import 'package:decimal/decimal.dart';
import 'package:facturacion_movil/domain/api_exception.dart';
import 'package:facturacion_movil/domain/documento.dart';
import 'package:facturacion_movil/domain/entities/api_settings.dart';
import 'package:facturacion_movil/domain/entities/cliente.dart';
import 'package:facturacion_movil/domain/entities/factura.dart';
import 'package:facturacion_movil/domain/entities/producto.dart';
import 'package:facturacion_movil/domain/factura_draft.dart';
import 'package:flutter_test/flutter_test.dart';

const clienteRuc = Cliente(
  id: 1,
  nombre: 'ACME SAC',
  tipoDocumento: 'RUC',
  numeroDocumento: '20100070970',
);
const clienteDni = Cliente(
  id: 2,
  nombre: 'Juan Pérez',
  tipoDocumento: 'DNI',
  numeroDocumento: '12345678',
);

Producto producto(int id, String precio, {int stock = 10, bool activo = true}) =>
    Producto(
      id: id,
      codigo: 'SKU$id',
      descripcion: 'Producto $id',
      precio: Decimal.parse(precio),
      stock: stock,
      activo: activo,
      gravadoIgv: true,
      iscRate: Decimal.zero,
      icbperUnit: Decimal.zero,
      icbperGravado: true,
    );

void main() {
  group('documentos', () {
    test('RUC válido e inválido (dígito verificador y prefijo)', () {
      expect(rucEsValido('20100070970'), isTrue);
      expect(rucEsValido('20100070971'), isFalse);
      expect(rucEsValido('30100070970'), isFalse);
      expect(rucEsValido('2010007097'), isFalse);
    });

    test('validarNumeroDocumento', () {
      expect(validarNumeroDocumento(TipoDocumento.dni, '12345678'), isNull);
      expect(validarNumeroDocumento(TipoDocumento.dni, '1234567'), isNotNull);
      expect(validarNumeroDocumento(TipoDocumento.dni, '1234567a'), isNotNull);
      expect(validarNumeroDocumento(TipoDocumento.ruc, '20100070970'), isNull);
      expect(validarNumeroDocumento(TipoDocumento.ruc, '12345678'), isNotNull);
      expect(validarNumeroDocumento(TipoDocumento.ruc, ''), isNotNull);
    });
  });

  group('AjusteStock.validar', () {
    test('delta distinto de 0 y motivo hasta 50 caracteres', () {
      expect(const AjusteStock(delta: 5).validar(), isNull);
      expect(const AjusteStock(delta: -2, motivo: 'MERMA').validar(), isNull);
      expect(const AjusteStock(delta: 0).validar(), isNotNull);
      expect(AjusteStock(delta: 1, motivo: 'x' * 51).validar(), isNotNull);
      expect(const AjusteStock(delta: 1, motivo: '  ').validar(), isNotNull);
    });
  });

  group('FacturaDraft', () {
    test('sugiere FACTURA para RUC y BOLETA para DNI', () {
      expect(
        const FacturaDraft().conCliente(clienteRuc).tipo,
        TipoComprobante.factura,
      );
      expect(
        const FacturaDraft().conCliente(clienteDni).tipo,
        TipoComprobante.boleta,
      );
    });

    test('no permite FACTURA para un cliente con DNI', () {
      final draft = const FacturaDraft()
          .conCliente(clienteDni)
          .conTipo(TipoComprobante.factura);
      expect(draft.tipo, TipoComprobante.boleta);
    });

    test('agregar suma cantidades del mismo producto y calcula total', () {
      final p1 = producto(1, '10.50');
      final p2 = producto(2, '0.10');
      final draft = const FacturaDraft()
          .conCliente(clienteRuc)
          .agregar(p1, 2)
          .agregar(p2, 3)
          .agregar(p1, 1);
      expect(draft.lineas, hasLength(2));
      expect(draft.lineas.first.cantidad, 3);
      // 3 × 10.50 + 3 × 0.10 = 31.80 exacto.
      expect(draft.totalReferencial, Decimal.parse('31.8'));
    });

    test('cantidad 0 quita la línea', () {
      final draft = const FacturaDraft()
          .agregar(producto(1, '1'), 1)
          .conCantidad(1, 0);
      expect(draft.lineas, isEmpty);
    });

    test('validar exige cliente e ítems', () {
      expect(const FacturaDraft().validar(), hasLength(2));
      final ok = const FacturaDraft()
          .conCliente(clienteDni)
          .agregar(producto(1, '5'), 1);
      expect(ok.validar(), isEmpty);
    });

    test('advierte stock insuficiente sin bloquear', () {
      final draft = const FacturaDraft()
          .conCliente(clienteRuc)
          .agregar(producto(1, '5', stock: 1), 3);
      expect(draft.validar(), isEmpty);
      expect(draft.advertencias(), hasLength(1));
    });

    test('toNuevaFactura arma el payload y omite notas vacías', () {
      final nueva = const FacturaDraft()
          .conCliente(clienteRuc)
          .agregar(producto(7, '5'), 4)
          .conNotas('   ')
          .toNuevaFactura();
      expect(nueva.clienteId, 1);
      expect(nueva.tipoComprobante, TipoComprobante.factura);
      expect(nueva.items.single.productoId, 7);
      expect(nueva.items.single.cantidad, 4);
      expect(nueva.notas, isNull);
    });
  });

  group('SunatEstado', () {
    test('fromCode tolera valores desconocidos y minúsculas', () {
      expect(SunatEstado.fromCode('aceptado'), SunatEstado.aceptado);
      expect(SunatEstado.fromCode('NUEVO_ESTADO'), SunatEstado.desconocido);
      expect(SunatEstado.fromCode(null), SunatEstado.desconocido);
    });

    test('solo PENDIENTE y ERROR permiten reenviar', () {
      final permiten =
          SunatEstado.values.where((e) => e.permiteReenvio).toSet();
      expect(permiten, {SunatEstado.pendiente, SunatEstado.error});
    });
  });

  group('ApiSettings', () {
    test('normaliza la URL base y valida el esquema', () {
      const s = ApiSettings(baseUrl: ' http://10.0.2.2:8000// ');
      expect(s.normalizedBaseUrl, 'http://10.0.2.2:8000');
      expect(validarBaseUrl('http://10.0.2.2:8000'), isNull);
      expect(validarBaseUrl('10.0.2.2:8000'), isNotNull);
      expect(validarBaseUrl(''), isNotNull);
    });
  });

  group('ApiException.userMessage', () {
    test('combina título legible y mensaje del servidor', () {
      const e = ApiException(
        code: 'INSUFFICIENT_STOCK',
        message: 'Stock insuficiente para: Arroz',
        statusCode: 409,
      );
      expect(e.userMessage, 'Stock insuficiente\nStock insuficiente para: Arroz');
    });

    test('código desconocido usa el título por status', () {
      const e = ApiException(code: 'X', message: '', statusCode: 503);
      expect(e.userMessage, 'Error del servidor');
    });
  });
}
