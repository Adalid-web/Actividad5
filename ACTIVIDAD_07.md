# Actividad 7 · Ecosistema híbrido offline-first

Programación Web I · AgroSmart AI · Fichas de productores

La ficha registra el nombre y la comunidad de un productor que se encuentra en campo. Flutter genera el UUID y guarda los cambios en SQLite. La actividad se abre en **Explorar demostración → ☰ → Sincronización → Actividad 7 · Fichas de productores**. Desde esa pantalla el laboratorio usa la API autenticada de Windows al pulsar **Sincronizar con Windows**.

| Nodo | Implementación |
|---|---|
| Windows | PostgreSQL y migración `004_fichas_productor_lww.sql`. |
| Web API | ASP.NET Core, DTO, repositorio Npgsql, lote transaccional, JWT y permisos por organización. |
| Emulador | Flutter y Drift. `StreamBuilder` muestra las filas activas de SQLite con su estado local. |

La marca `actualizadoMs` es un entero Epoch UTC y decide el ganador. Si coincide, prevalece la copia del servidor, incluidos los reintentos con el mismo UUID. Un cursor de servidor ordena la descarga de cambios confirmados. Así pueden descargarse dos registros del mismo milisegundo o un registro antiguo creado offline después de la última descarga. Los borrados lógicos conservan su UUID y marca de tiempo, y la consulta local excluye las fichas eliminadas. El flujo de fichas es independiente del catálogo general de AgroSmart.

## Ejecución en Windows

El laboratorio usa .NET 10 y PostgreSQL nativo. Para iniciar la API con una base de práctica, configura `ConnectionStrings__AgroSmart`, `Jwt__Clave`, `ADMIN_CORREO` y `ADMIN_CLAVE` según [la guía del backend](backend/README.md).

```powershell
$env:Laboratorio__Swagger = 'true'
$env:AllowedHosts = '127.0.0.1'
dotnet run --project backend/AgroSmart.Api -- --migrar
dotnet run --project backend/AgroSmart.Api -- --crear-admin
dotnet run --project backend/AgroSmart.Api -- --urls http://127.0.0.1:5087
```

El alta administrativa se hace una vez por cuenta. En otra terminal, conecta el emulador. La excepción de HTTP se limita a loopback y al APK debug.

```powershell
$adb = 'C:/Android/Sdk/platform-tools/adb.exe'
& $adb -s emulator-5554 reverse tcp:5087 tcp:5087
flutter run -d emulator-5554 --dart-define=AGRO_LAB_URL=http://127.0.0.1:5087
```

Para un servidor HTTPS, configura `AGRO_LAB_URL` y `AGRO_LAB_ORG` al compilar. El laboratorio preselecciona la organización sintética que crean las migraciones.

## Laboratorio del Caos

| Escenario | Acción comprobable |
|---|---|
| Supervivencia | Apaga la API. Crea dos fichas, edita una, cierra la app y vuelve a abrir. Las dos deben seguir como pendientes. |
| Convergencia | Arranca la API y sincroniza. Las fichas deben quedar sincronizadas y aparecer en la consulta SQL de Windows. |
| Idempotencia | Abre `http://127.0.0.1:5087/swagger/index.html`. Autoriza con el JWT que entrega `POST /api/acceso`. Envía dos veces el mismo lote a `POST /api/organizaciones/{organizacionId}/fichas-productor/push`. La respuesta conserva una sola copia por UUID. |
| LWW y baja lógica | Edita una ficha en el cliente y envía desde Windows la misma ficha con un `actualizadoMs` mayor. Sincroniza. Envía después otra marca mayor y `eliminado: true`. Tras descargar, la ficha se oculta y permanece en PostgreSQL con la bandera activa. |

La [prueba reproducible](backend/laboratorio_07.py) usa un clúster PostgreSQL temporal y consulta la tabla directamente. Requiere Python y `psycopg[binary]`. Indica las rutas de `PG_BIN`, `DOTNET_EXE` y `ADB_EXE`. Compila la API y el APK debug antes de ejecutarla.

```powershell
python backend/laboratorio_07.py --grabar
python backend/laboratorio_07.py --solo-swagger
```

El segundo comando usa Chrome local y Playwright. Requiere el lote generado por la primera ejecución. El laboratorio usa datos ficticios y no publica evidencias. Antes de entregar el PDF, completa integrantes, aporte individual y los enlaces públicos autorizados de GitHub y Drive.
