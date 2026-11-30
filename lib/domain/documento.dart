/// Reglas de documentos de identidad peruanos (iguales a las del backend en
/// `app/domain/services/cliente_service.py`).
enum TipoDocumento {
  ruc('RUC', 11),
  dni('DNI', 8);

  const TipoDocumento(this.code, this.longitud);

  /// Valor que viaja en la API.
  final String code;

  /// Cantidad exacta de dígitos.
  final int longitud;

  static TipoDocumento? fromCode(String? code) {
    for (final t in values) {
      if (t.code == code?.toUpperCase()) return t;
    }
    return null;
  }
}

const _prefijosRuc = ['10', '15', '16', '17', '20'];
const _pesosRuc = [5, 4, 3, 2, 7, 6, 5, 4, 3, 2];
final _soloDigitos = RegExp(r'^\d+$');

/// Prefijo válido y dígito verificador (módulo 11) correcto.
bool rucEsValido(String ruc) {
  if (ruc.length != 11 || !_soloDigitos.hasMatch(ruc)) return false;
  if (!_prefijosRuc.any(ruc.startsWith)) return false;
  var suma = 0;
  for (var i = 0; i < 10; i++) {
    suma += int.parse(ruc[i]) * _pesosRuc[i];
  }
  var verificador = 11 - (suma % 11);
  if (verificador == 10) verificador = 0;
  if (verificador == 11) verificador = 1;
  return verificador == int.parse(ruc[10]);
}

/// Devuelve un mensaje de error o null si el número es válido para el tipo.
String? validarNumeroDocumento(TipoDocumento tipo, String? numero) {
  final n = numero?.trim() ?? '';
  if (n.isEmpty) return 'Ingresa el número de documento';
  if (!_soloDigitos.hasMatch(n)) return 'Solo dígitos';
  if (n.length != tipo.longitud) {
    return 'El ${tipo.code} debe tener ${tipo.longitud} dígitos';
  }
  if (tipo == TipoDocumento.ruc && !rucEsValido(n)) {
    return 'RUC inválido (prefijo o dígito verificador)';
  }
  return null;
}
