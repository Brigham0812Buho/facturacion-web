import 'package:decimal/decimal.dart';

/// Utilidades para montos. La API serializa DECIMAL como número JSON, pero en
/// la app nunca se opera con `double`: todo pasa a [Decimal] al parsear.

/// Convierte un valor JSON (num, String o null) a [Decimal].
///
/// Lanza [FormatException] si el valor no es numérico.
Decimal parseDecimal(Object? value, {Decimal? fallback}) {
  if (value == null) {
    if (fallback != null) return fallback;
    throw const FormatException('Se esperaba un número y llegó null');
  }
  if (value is int) return Decimal.fromInt(value);
  if (value is num || value is String) {
    final parsed = Decimal.tryParse(value.toString().trim());
    if (parsed != null) return parsed;
  }
  throw FormatException('Valor numérico inválido: $value');
}

/// Igual que [parseDecimal] pero devuelve null si el valor es null.
Decimal? parseDecimalOrNull(Object? value) =>
    value == null ? null : parseDecimal(value);

/// Formatea con 2 decimales y separador de miles: `1234.5` → `1,234.50`.
String formatAmount(Decimal value) {
  final fixed = value.toStringAsFixed(2);
  final negative = fixed.startsWith('-');
  final unsigned = negative ? fixed.substring(1) : fixed;
  final dot = unsigned.indexOf('.');
  final intPart = unsigned.substring(0, dot);
  final decPart = unsigned.substring(dot + 1);

  final buffer = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    final remaining = intPart.length - i;
    buffer.write(intPart[i]);
    if (remaining > 1 && remaining % 3 == 1) buffer.write(',');
  }
  return '${negative ? '-' : ''}$buffer.$decPart';
}

/// Formatea un monto con el símbolo de la moneda (PEN → `S/`).
String formatMoney(Decimal value, {String moneda = 'PEN'}) {
  final symbol = switch (moneda.toUpperCase()) {
    'PEN' => 'S/',
    'USD' => r'US$',
    _ => moneda,
  };
  return '$symbol ${formatAmount(value)}';
}

/// Formatea una tasa (fracción) como porcentaje: 0.18 → `18.00 %`.
String formatRateAsPercent(Decimal fraction) =>
    '${(fraction * Decimal.fromInt(100)).toStringAsFixed(2)} %';
