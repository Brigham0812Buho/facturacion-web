import 'package:decimal/decimal.dart';
import 'package:facturacion_movil/core/money.dart';
import 'package:flutter_test/flutter_test.dart';

Decimal d(String s) => Decimal.parse(s);

void main() {
  group('parseDecimal', () {
    test('acepta int, double y String sin pasar por double al operar', () {
      expect(parseDecimal(10), d('10'));
      expect(parseDecimal(118.0), d('118'));
      expect(parseDecimal(0.18), d('0.18'));
      expect(parseDecimal('25.40'), d('25.4'));
    });

    test('0.1 + 0.2 es exactamente 0.3 con Decimal', () {
      expect(parseDecimal(0.1) + parseDecimal(0.2), d('0.3'));
    });

    test('null usa el fallback o lanza FormatException', () {
      expect(parseDecimal(null, fallback: Decimal.zero), Decimal.zero);
      expect(() => parseDecimal(null), throwsFormatException);
      expect(parseDecimalOrNull(null), isNull);
    });

    test('valor no numérico lanza FormatException', () {
      expect(() => parseDecimal('abc'), throwsFormatException);
      expect(() => parseDecimal(true), throwsFormatException);
    });
  });

  group('formatAmount / formatMoney', () {
    test('siempre 2 decimales', () {
      expect(formatAmount(d('0')), '0.00');
      expect(formatAmount(d('5')), '5.00');
      expect(formatAmount(d('5.5')), '5.50');
      expect(formatAmount(d('5.555')), '5.56');
    });

    test('separador de miles', () {
      expect(formatAmount(d('999.99')), '999.99');
      expect(formatAmount(d('1000')), '1,000.00');
      expect(formatAmount(d('1234567.891')), '1,234,567.89');
      expect(formatAmount(d('-1234.5')), '-1,234.50');
    });

    test('símbolo según moneda', () {
      expect(formatMoney(d('118')), 'S/ 118.00');
      expect(formatMoney(d('10'), moneda: 'USD'), r'US$ 10.00');
      expect(formatMoney(d('10'), moneda: 'EUR'), 'EUR 10.00');
    });

    test('tasa como porcentaje', () {
      expect(formatRateAsPercent(d('0.18')), '18.00 %');
    });
  });
}
