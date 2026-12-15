# AgroSmart AI · API REST

Requiere .NET 10 y una base PostgreSQL vacía para desarrollo. Las migraciones de este proyecto incluyen datos sintéticos. Se probaron con PostgreSQL 16.6. Desde la carpeta que contiene `pubspec.yaml`, configure `ConnectionStrings__AgroSmart` con una cadena Npgsql y `Jwt__Clave` con un secreto aleatorio de al menos 32 caracteres. Use variables de entorno o un gestor de secretos. No incluya claves en el repositorio.

```powershell
$env:ConnectionStrings__AgroSmart = Read-Host 'Cadena Npgsql de desarrollo'
$env:Jwt__Clave = [Guid]::NewGuid().ToString('N') + [Guid]::NewGuid().ToString('N')
dotnet run --project backend/AgroSmart.Api -- --migrar
$env:ADMIN_CORREO = Read-Host 'Correo de administrador'
$env:ADMIN_CLAVE = [System.Net.NetworkCredential]::new('',(Read-Host 'Contraseña (12 a 256 caracteres)' -AsSecureString)).Password
dotnet run --project backend/AgroSmart.Api -- --crear-admin
Remove-Item Env:ADMIN_CLAVE
dotnet run --project backend/AgroSmart.Api -- --urls http://localhost:5080
```

Ejecute el alta administrativa una sola vez por correo. El seed asigna al rol administrador los permisos de la organización `00000000-0000-4000-8000-000000000001`. El comando de alta crea una cuenta y la vincula a ese rol. El hash se deriva con PBKDF2-SHA256 y una sal aleatoria. La clave JWT debe permanecer estable entre reinicios para mantener válidos los tokens existentes. Use TLS fuera de localhost.

## Uso

- El contrato OpenAPI se genera en [openapi/v1.json](http://localhost:5080/openapi/v1.json).
- Envíe `POST /api/acceso` con `correo` y `contrasena`. Pase el token durante los siguientes 30 minutos en `Authorization: Bearer <token>`.
- Las demás rutas usan el prefijo `/api/organizaciones/{organizacionId}`. Cada solicitud comprueba la membresía activa y los permisos actuales.
- CRUD mediante GET, POST, PUT y DELETE sobre `productores`, `parcelas`, `lotes_cultivo`, `insumos_agricolas`, `actividades_agricolas` e `insumos_actividad`. Una creación recibe `id` y `datos`. PUT recibe `versionBase` y todos los campos de `datos`, incluidos los opcionales con valor null. DELETE recibe `?versionBase=1` y realiza una baja lógica. Consulte los campos en [CatalogoRecursos.cs](AgroSmart.Api/Infraestructura/CatalogoRecursos.cs).
- GET y POST en `roles`, GET en `permisos` y PUT en `roles/{id}/permisos` o `miembros/{id}/roles` con las listas `permisoIds` o `rolIds`. Consulta de unidades en `unidades_medida` y bitácora en `eventos_auditoria`.
- POST en `movimientos_inventario` recibe `insumoId`, `tipoMovimiento` (entrada, salida, ajuste_positivo o ajuste_negativo), `cantidad` positiva y `motivo` opcional. POST en `movimientos_inventario/{id}/revertir` recibe un objeto con motivo opcional. La compensación se aplica una sola vez. GET devuelve los 100 movimientos más recientes.
- GET en `ia/recomendaciones?cultivo=vid` e `ia/alertas-inventario`. POST en `ia/diagnostico-imagen` recibe `cultivo`, `categoriaSintomas` y `parcelaId` opcional. La simulación usa metadatos, sin cargar imágenes ni ejecutar un modelo.

## Sesión conectada e inferencia

`POST /api/acceso` devuelve el token, su vencimiento, el usuario y las organizaciones activas con sus roles. `GET /api/organizaciones/{id}/sincronizacion/inicial` entrega el catálogo y su cursor en una única instantánea PostgreSQL. Requiere los mismos permisos que pull.

Configure `Ia__Clave` con una clave del proveedor y `Ia__Modelo` con un modelo de Responses habilitado para texto e imagen. `Ia__Url` permite cambiar el destino y por defecto apunta a `https://api.openai.com/v1/responses`. Configure estas variables en el servidor. La ruta autenticada `POST /api/organizaciones/{id}/ia/analizar` acepta multipart con el campo `consulta` y un archivo opcional `imagen` en JPEG o PNG de hasta 5 MiB. La consulta y la imagen se transmiten al proveedor. Las rutas de IA simulada siguen disponibles para demostración.

## Sincronización

Ejemplo de POST en `sincronizacion/push` con un máximo de 50 operaciones por solicitud.

```json
{
  "clienteId": "89ad80be-9116-44bc-bfea-f07575109229",
  "operaciones": [{
    "idOperacion": "5d35a900-f4bd-415d-bbdc-e7c91f78bf08",
    "entidad": "productores",
    "entidadId": "7980c27b-700a-4f92-930c-7986ce51a1a1",
    "tipoOperacion": "crear",
    "versionBase": 0,
    "payload": {"nombreCompleto":"Rosa", "telefono":null, "comunidad":"Tarija"}
  }]
}
```

Los nombres de entidad en el JSON son camelCase, por ejemplo `lotesCultivo`. Cada operación tiene su propia transacción. Reintente con el mismo identificador y contenido después de un fallo de transporte. Reutilizarlo con otro contenido devuelve 409. Una versión obsoleta crea un recibo de conflicto con ambas versiones. Para aplicar una corrección, envíe una operación nueva con la versión vigente. Los movimientos se crean con `movimientosInventario` y se compensan mediante otra creación de tipo `reversion` con `movimientoRevertidoId`.

GET en `sincronizacion/pull?clienteId={uuid}&cursor=0&limite=50` devuelve hasta 100 cambios ordenados. Conserve el último cursor después de procesar cada página. La descarga completa exige permisos de lectura sobre todos los recursos agrícolas e inventario. El cliente conectado obtiene el seed inicial mediante la instantánea. La simulación Flutter funciona independientemente del servidor, con identificadores de demostración propios.

## Prueba de integración

Configure `PG_BIN` con la carpeta que contiene initdb, pg_ctl y postgres. Si dotnet no está en PATH, configure `DOTNET_EXE` con su ruta. Ejecute `python backend/prueba_api.py`. La prueba crea un clúster temporal en loopback, aplica las migraciones dos veces, crea credenciales efímeras y prueba la API por HTTP. Al terminar detiene ambos procesos y limpia exclusivamente el directorio temporal de la prueba.

Para incluir el intercambio SQLite–API–PostgreSQL en la misma ejecución, resuelva primero las dependencias con `flutter pub get` y establezca `AGRO_PROBAR_FLUTTER=1` en el entorno. El caso usa SQLite en memoria, registra un productor sin conexión y verifica su subida y una actualización posterior descargada desde la API. Las pruebas de IA usan un servidor HTTP local que implementa el contrato del proveedor, sin consumir créditos.
