# Facturación móvil (Flutter)

App Android/iOS que consume la API de facturación de
[`../facturacion-api`](../facturacion-api) (FastAPI + SQL Server + SUNAT).

## Qué hace

| Pantalla | Endpoints |
|---|---|
| **Login**: usuario y contraseña (token JWT); URL del servidor | `POST /auth/login`, `GET /ping` |
| **Configuración**: URL base, sesión, "Probar conexión", configuración SUNAT (modos explicados, advertencias, suscripción); solo ADMIN edita modo, emisor, clave SOL y certificado `.pfx`, VENDEDOR solo ve | `GET /ping`, `GET /clientes`, `GET`/`PUT /sunat/configuracion`, `PUT`/`DELETE /sunat/configuracion/certificado` |
| **Clientes**: lista con búsqueda, detalle y alta (DNI de 8 dígitos; RUC de 11 con dígito verificador, igual que el backend) | `GET/POST /clientes`, `GET /clientes/{id}` |
| **Productos**: lista con stock y aviso del origen del catálogo (Almacén o local), detalle, alta (con impuestos avanzados) y ajuste de stock (`delta` ≠ 0, `motivo` ≤ 50) | `GET/POST /productos`, `POST /productos/{id}/ajustar-stock` |
| **Nuevo comprobante**: cliente, productos y cantidades, FACTURA (solo RUC) o BOLETA (sugerida para DNI), total referencial y errores de negocio legibles | `POST /facturas` |
| **Detalle de comprobante**: cabecera, ítems, totales (subtotal, IGV, ISC, ICBPER, total), estado SUNAT, "Reenviar a SUNAT" y XML firmado | `GET /facturas/{id}`, `POST /facturas/{id}/enviar-sunat`, `GET /facturas/{id}/sunat/xml` |
| **Comprobantes**: historial local de lo emitido desde el dispositivo y "abrir por ID" | (ver limitación abajo) |

## Requisitos

- Flutter 3.24 o superior (Dart 3.5+), con Android Studio / SDK de Android
  o Xcode para iOS. Comprueba con `flutter doctor`.
- El backend corriendo localmente (ver el README de `facturacion-api`):
  `uvicorn app.main:app --reload --host 0.0.0.0 --port 8000`.
  `--host 0.0.0.0` hace falta para probar desde un teléfono físico; para el
  emulador basta el host por defecto.

## Primera vez

El repositorio trae `lib/`, `test/` y los manifests de red de Android para
debug/profile, pero no las carpetas nativas generadas. Créalas con el script,
que ejecuta `flutter create` (no sobrescribe archivos existentes), agrega el
permiso de INTERNET al manifest principal de Android, habilita HTTP local en
iOS (`NSAllowsLocalNetworking`) y corre `flutter pub get`:

```powershell
powershell -ExecutionPolicy Bypass -File tool\setup_platforms.ps1
```

## Modo Demo (sin backend)

En el login (y en Configuración) se elige **Servidor** o **Demo sin backend**.
En Demo la app no llama a ningún servidor: un backend simulado en memoria
(`lib/data/mock/mock_backend.dart`, un `MockClient` de `package:http`)
responde con el mismo contrato JSON y los mismos errores que facturacion-api.
Así se prueban todas las pantallas con el mismo `ApiClient`, mappers y
repositorios del modo real.

- Usuarios: `admin` / `admin123` (ADMIN) y `vendedor` / `vendedor123`.
- Datos de ejemplo:
  - 3 clientes (2 con RUC y 1 con DNI);
  - 6 productos "del Almacén", entre ellos uno sin stock, uno inactivo, uno
    con ICBPER, uno exonerado de IGV y uno con ISC.
- Calcula IGV, ISC e ICBPER, descuenta stock y numera F001 y B001.
- SUNAT arranca en modo simulación. Un ADMIN puede pasar a beta, y entonces
  "Reenviar a SUNAT" da ACEPTADO.
- La venta en almacén queda REGISTRADA.
- Todo se reinicia al cerrar la app. El historial local de Demo va aparte del
  de cualquier servidor.

## Correr la app apuntando al backend local

```powershell
flutter run
```

En la app inicia sesión (usuarios demo del backend: `admin` / `admin123`, o
`vendedor` / `vendedor123`). La URL del servidor se cambia desde la sección
**Servidor** del login o desde **Configuración**:

| Dónde corre la app | URL base |
|---|---|
| Emulador de Android | `http://10.0.2.2:8000` (valor por defecto) |
| Simulador de iOS | `http://localhost:8000` |
| Teléfono físico (misma red Wi-Fi) | `http://<IP-de-tu-PC>:8000` |

- HTTP sin TLS solo está permitido en builds debug/profile de Android
  (`android/app/src/{debug,profile}/AndroidManifest.xml`) y en la red local
  de iOS. Para release usa HTTPS.
- La URL y el token se guardan con `flutter_secure_storage`
  (Keychain / Keystore). El historial local usa `shared_preferences`.
- Si el token vence o el usuario se desactiva, la API responde 401 y la app
  vuelve al login.
- La app no usa `X-API-Key`: en el backend eso queda solo para
  integraciones servidor a servidor.

## Verificar

```powershell
flutter analyze
```

```powershell
flutter test
```

Los tests no necesitan el backend: usan `MockClient` de `package:http`.

- `test/core/money_test.dart`: parseo y formato de montos con `Decimal`.
- `test/data/json_mappers_test.dart`: JSON ⇄ entidades (cliente, producto,
  factura, bloque `sunat`, configuración SUNAT, sesión) y los tres formatos
  de error de la API.
- `test/data/api_client_test.dart`: cliente HTTP (URL, Bearer,
  JSON UTF-8, 401 → cierre de sesión, red caída, timeout, 204) y repositorios.
- `test/domain/documento_y_draft_test.dart`: DNI/RUC, ajuste de stock,
  borrador de factura (FACTURA solo con RUC, totales) y estados SUNAT.
- `test/widget_test.dart`: arranque sin sesión, con sesión y con sesión vencida, y login + catálogo en modo Demo.
- `test/data/mock_backend_test.dart`: modo Demo de punta a punta (login,
  datos de ejemplo, cálculo de la factura, errores de negocio, SUNAT y almacén).

## Arquitectura

```
lib/
  core/money.dart            Decimal: parseo desde JSON y formato a 2 decimales
  domain/                    Sin Flutter ni HTTP
    entities/                Cliente, Producto, Factura, SunatInfo, Sesion, ConfiguracionSunat…
    repositories/            Interfaces (contratos)
    documento.dart           Reglas DNI/RUC (módulo 11, como el backend)
    factura_draft.dart       Borrador inmutable de comprobante
    api_exception.dart       Error normalizado + textos legibles por código
  data/
    api/api_client.dart      package:http + auth + JSON + errores
    api/error_parser.dart    {detail:{code,message}} | {detail:"…"} | {detail:[…]}
    mappers/json_mappers.dart
    repositories/            Implementaciones HTTP
    local/                   flutter_secure_storage + shared_preferences
  presentation/              Riverpod (providers) + pantallas Material 3
```

- Estado con **flutter_riverpod 2** (`Provider`, `Notifier`, `FutureProvider`).
  Al cambiar la URL o la sesión se reconstruyen el cliente HTTP, los
  repositorios y todos los datos que dependen de ellos.
- **Montos**: la API manda los `DECIMAL` como números JSON; la app los
  convierte de inmediato a `Decimal` (paquete `decimal`) y siempre muestra 2
  decimales. Al enviar (precio, tasas) los manda como texto para no perder
  precisión; Pydantic los acepta.
- Los modelos toleran campos nuevos (se ignoran o quedan en `extra`) y estados
  SUNAT desconocidos (`SunatEstado.desconocido`).

## Catálogo desde el Almacén

Si facturacion-api tiene `ALMACEN_URL` configurada (servicio
[`../almacen-api`](../almacen-api)), `GET /productos` devuelve los productos
del Almacén ya enlazados con un `id` local, y cada uno trae
`origen: "almacen" | "local"`. La app muestra de dónde viene el catálogo en
Productos y al elegir productos para facturar. Los productos inactivos no
aparecen en el selector, porque facturarlos daría `PRODUCT_INACTIVE`. Si el
Almacén no responde, el backend usa su tabla local y la app lo avisa.

Si facturacion-api usa el almacén simulado (`ALMACEN_MODO=mock`, o
`ALMACEN_RESPALDO=mock` cuando el real no responde), responde con el header
`X-Catalogo-Origen: almacen-mock` y la app muestra "Catálogo del Almacén
simulado". En el caso de respaldo, las ventas quedan PENDIENTE para el
Almacén real y se reintentan desde el detalle del comprobante.

Cada comprobante trae `almacen: {estado, mensaje, intentos, ultimo_intento}`
en `POST /facturas`, `GET /facturas/{id}` y `POST /facturas/{id}/registrar-almacen`.
El estado es `REGISTRADA`, `PENDIENTE`, `RECHAZADA` o `NO_APLICA`, y
`ultimo_intento` viene en UTC. El detalle muestra el estado, el mensaje, los
intentos y la fecha del último intento. Si quedó `PENDIENTE` aparece
**Reintentar registro en almacén** (el reintento es idempotente).
Los comprobantes emitidos antes de que el backend guardara este dato llegan
con `almacen: null`; para esos la app usa lo que guardó en su historial local,
si lo tiene.

## Limitaciones conocidas

- **La API no tiene `GET /facturas` (listado).** La pestaña Comprobantes
  muestra solo lo emitido desde este dispositivo (guardado localmente por URL
  de servidor) y permite abrir cualquier comprobante por su ID interno. Cuando
  el backend agregue un listado (idealmente paginado y filtrable por fecha y
  cliente), basta con un `FacturaRepository.listar()` y cambiar esa pestaña.
- La descarga del CDR (`GET /facturas/{id}/sunat/cdr`, un `.zip`) no está en
  la app; el XML firmado sí se puede ver y copiar.
- Los impuestos los calcula el servidor (`sp_CrearFactura`); antes de emitir
  la app solo muestra precio × cantidad como referencia.
