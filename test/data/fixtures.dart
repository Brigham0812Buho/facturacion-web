// Respuestas de ejemplo con la forma de los schemas Pydantic del backend
// (app/infrastructure/api/schemas.py). Los montos llegan como número JSON.

const clienteJson = '''
{
  "id": 1,
  "nombre": "ACME SAC",
  "tipo_documento": "RUC",
  "numero_documento": "20100070970",
  "direccion": "Av. Sol 123, Cusco",
  "telefono": null,
  "email": "ventas@acme.pe"
}
''';

const clienteDniJson = '''
{
  "id": 2,
  "nombre": "Juan Pérez",
  "tipo_documento": "DNI",
  "numero_documento": "12345678",
  "direccion": null,
  "telefono": null,
  "email": null
}
''';

const productoJson = '''
{
  "id": 4,
  "codigo": "BOL-001",
  "descripcion": "Bolsa plástica",
  "precio": 0.1,
  "stock": 25,
  "activo": 1,
  "gravado_igv": 0,
  "producto_igv_rate": 0.18,
  "isc_rate": 10.0,
  "icbper_unit": 0.5,
  "icbper_gravado": 1,
  "almacen_producto_ref": null
}
''';

const tokenJson = '''
{
  "access_token": "eyJ.abc.def",
  "token_type": "bearer",
  "expira_en": 28800,
  "usuario": {"id": 1, "usuario": "admin", "nombre": "Administrador", "rol": "ADMIN"}
}
''';

const configSunatJson = '''
{
  "modo": "beta",
  "envia_a_sunat": true,
  "endpoint": "https://e-beta.sunat.gob.pe/ol-ti-itcpfegem-beta/billService",
  "origen": "base_de_datos",
  "emisor": {
    "ruc": "20000000001",
    "razon_social": "EMPRESA DEMO SAC",
    "nombre_comercial": "DEMO",
    "direccion": "Av. Sol 123",
    "ubigeo": "080101",
    "cod_establecimiento": "0000"
  },
  "usuario_sol": "MODDATOS",
  "clave_sol_configurada": true,
  "certificado": {"configurado": false, "autofirmado": true, "sujeto": null, "vence": null},
  "suscripcion": {"activa": true, "plan": "DEMO", "mensaje": null},
  "advertencias": ["Certificado autofirmado: solo válido en beta"],
  "actualizado_en": "2026-11-30T14:00:00",
  "actualizado_por": "admin"
}
''';

const facturaJson = '''
{
  "id": 15,
  "cliente_id": 1,
  "fecha": "2026-11-30T15:04:05",
  "moneda": "PEN",
  "tipo_comprobante": "BOLETA",
  "serie": "B001",
  "numero": "00000001",
  "numero_completo": "B001-00000001",
  "estado": "EMITIDA",
  "subtotal": 100.0,
  "igv": 18.0,
  "isc": 0.0,
  "icbper": 0.5,
  "total": 118.5,
  "items": [
    {
      "producto_id": 4,
      "cantidad": 2,
      "precio_unitario": 50.0,
      "importe": 100.0,
      "igv": 18.0,
      "isc": 0.0,
      "icbper": 0.5
    }
  ],
  "notas": null
}
''';
