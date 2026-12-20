# AgroSmart AI · Flutter y API REST

Maqueta funcional de una aplicación móvil **offline-first** para gestión agrícola en Tarija, Bolivia. Incluye interfaz adaptable, datos ficticios, navegación y estados visuales de conexión/sincronización.

La app usa SQLite con Drift y admite una sesión conectada a la API ASP.NET Core 10 con JWT y PostgreSQL. El botón **Explorar demostración** abre los datos sintéticos en una base separada.

Para conectar Flutter, compile con `flutter run --dart-define=AGRO_API_URL=https://agro.example.com` y use las credenciales del servidor. La URL debe apuntar al origen HTTPS de la API. Flutter solicita la organización si la cuenta pertenece a varias. La primera sesión descarga un catálogo inicial. Mientras la sesión esté abierta se puede registrar trabajo sin conexión y enviar la cola después desde **Sincronización**. Reiniciar la app o cerrar sesión requiere autenticarse otra vez. La sesión remota conserva el token solo en memoria. El perfil muestra los roles del servidor y los conflictos se registran localmente para su revisión. Consulte los requisitos de permisos y configuración en la [guía del backend](backend/README.md).

## Qué descargar

Para reproducir el entorno de Windows usa [Flutter](https://docs.flutter.dev/install) 3.50.2 con Dart incluido, [Android Studio](https://developer.android.com/studio/install) con SDK 37 y JDK 17. Reserva 16 GB de RAM para el IDE con emulador. Para el servidor local usa [.NET SDK 10](https://dotnet.microsoft.com/download/dotnet/10.0), [PostgreSQL 16](https://www.postgresql.org/download/) y [Python 3](https://www.python.org/downloads/) para las pruebas.

## Probar el inspector en Android

Pulsa **Explorar demostración**, abre el menú lateral y elige **Sincronización → Actividad 8 · Inspector de campo**. Solicita permisos, selecciona el hallazgo y escribe una observación. Toma una foto y confirma la vista previa. Pulsa **Grabar Nota de Voz**, detén la grabación y pulsa **Reproducir Nota**. El formulario pertenece a la sesión de la pantalla. Sus archivos multimedia son locales y quedan fuera de la cola remota. Consulta la [guía del inspector](ACTIVIDAD_08.md).

## Prueba integral aislada

Con Flutter, Python y dotnet en PATH, configura `PG_BIN` con el directorio de binarios PostgreSQL y `AGRO_PROBAR_FLUTTER=1`. Ejecuta `python backend/prueba_api.py` desde la raíz. El script crea una base temporal, ejecuta migraciones, levanta la API, usa credenciales efímeras y prueba el adaptador de IA con un servidor local. La configuración para una sesión real se detalla en [backend/README.md](backend/README.md).

## Requisitos

- Flutter 3.47.0 o posterior con Dart 3.13.0 o posterior, según los requisitos de `material_ui` 1.14.0.
- Android Studio o VS Code con la extensión Flutter para ejecutar en emulador/dispositivo.

## Preparar y ejecutar

Desde la carpeta raíz del proyecto:

```bash
flutter pub get
flutter run
```

En VS Code, abre como carpeta la que contiene `pubspec.yaml` (no la carpeta contenedora del paquete).

Este paquete contiene el código Flutter (`lib/`), pruebas y configuración Dart. Si necesitas generar o regenerar los proyectos nativos para Android/iOS/Web/Windows en tu máquina, ejecuta:

```bash
flutter create --platforms=android,ios,web,windows .
flutter pub get
```

Luego elige el dispositivo desde VS Code o usa `flutter devices` y `flutter run -d <device-id>`.

## Acceso de demostración

El botón **Explorar demostración** entra con una cuenta ficticia. Si se configura `AGRO_API_URL`, **Ingresar al sistema** usa las credenciales reales del servidor.

## Módulos incluidos

| Módulo | Interfaz y comportamiento de demostración |
|---|---|
| Login | Formulario, validación básica y acceso de demostración |
| Inicio | Indicadores, actividad semanal, actividad reciente y accesos rápidos |
| Productores | Búsqueda, filtros, tarjetas y alta persistente |
| Parcelas | Superficie, productor, ubicación y estado |
| Lotes | Cultivo, ciclo, superficie y etapa |
| Insumos | Catálogo, categoría y stock referencial |
| Actividades | Labores, fecha, responsable y estado |
| Inventario | Existencias, unidades, mínimos y alerta visual |
| Usuarios y roles | Perfiles y permisos descriptivos de ejemplo |
| Perfil | Usuario, organización, roles, pendientes y cierre de sesión |
| AgroSmart IA | Consultas de texto e imagen con proveedor remoto, alertas locales y modo demostración |
| Sincronización | Contadores, cola persistente y sincronización HTTP en el modo conectado |

## Estados visuales

- **Offline:** pausa manual de la sincronización. La demostración inicia en este modo.
- **Pendiente:** dato local que visualmente espera sincronizarse.
- **Sincronizado:** dato marcado como actualizado.
- **Solo en dispositivo:** elemento local de ejemplo.
- En la barra superior puedes alternar entre Offline y Online. En el módulo Sincronización, activa Online y pulsa **Simular sincronización** para marcar la cola de ejemplo como completada.

En demostración, el botón actualiza la cola de ejemplo. En una sesión conectada, el botón intercambia cambios con la API.

## Persistencia local

`lib/core/database/agro_persistence.dart` expone `openLocalDatabaseWithSeed()` para
abrir la base local e insertar datos sintéticos idempotentes. La capa contiene
tablas SQLite con nombres españoles, repositorios/DAOs para cambios agrícolas,
movimientos de inventario y outbox, puntos de control, conflictos y DTOs
explícitos. La aplicación abre la base antes de mostrar el inicio de sesión. `credenciales_locales` no se rellena en el seed y los
DTO no exportan credenciales, auditoría sensible ni tokens.

Para pruebas aisladas se usa `createInMemoryTestDatabase()`; crea una base
SQLite en memoria y no invoca path_provider ni accede al archivo de la app. La versión local es v2. La migración agrega bajas lógicas a los catálogos. Cada cuenta y organización usa un archivo SQLite separado del modo demostración.

## Estructura

```text
lib/
├── app.dart
├── main.dart
├── core/
│   ├── data/mock_data.dart
│   ├── models/agro_models.dart
│   ├── theme/app_theme.dart
│   └── widgets/
│       ├── app_status_chip.dart
│       ├── empty_state.dart
│       ├── metric_card.dart
│       └── section_heading.dart
└── features/
    ├── auth/login_screen.dart
    ├── catalog/catalog_screen.dart
    ├── dashboard/dashboard_screen.dart
    ├── shell/app_shell.dart
    └── sync/sync_screen.dart

test/widget_test.dart
```

## Actividad 6

La prueba de lotes se abre desde **Sincronización → Actividad 6 · Prueba de lotes**. La [guía de entrega](ACTIVIDAD_06.md) incluye el diagnóstico, el análisis y la ruta para tomar las capturas.

## Pruebas

```bash
flutter analyze
flutter test
```

Las pruebas widget cubren el acceso de demostración y la navegación al inventario. Las pruebas nuevas de persistencia usan SQLite en memoria; ninguna necesita abrir la base local de la aplicación. Antes de ejecutar las comprobaciones por primera vez, resuelve dependencias con `flutter pub get` desde la carpeta que contiene `pubspec.yaml`.

## Personalización

- Colores y tema: `lib/core/theme/app_theme.dart`.
- Registros de ejemplo: `lib/core/data/mock_data.dart`.
- Pantallas y navegación: `lib/features/`.
- Componentes reutilizables: `lib/core/widgets/`.

## Advertencia de seguridad

El archivo SQLite local no está cifrado. El modo demostración usa datos ficticios. Los nombres, correos, volúmenes, ubicaciones y movimientos incluidos son ficticios.

### Distribución académica — Actividad 09

La aplicación independiente utiliza `bo.edu.upds.agrosmartia` y la firma de producción local. Coloca `android/key.properties` y el keystore en `android/app/`; estos archivos están excluidos de Git. En PowerShell:

```powershell
$env:AGRO_DISTRIBUCION_ACADEMICA='true'
flutter build apk --release --dart-define-from-file=env/prod.json --dart-define=AGRO_ACADEMIC=true --dart-define=AGRO_APP_VERSION=1.0.0 --build-name=1.0.0 --build-number=1
```

La distribución académica tiene un identificador y firma propios. Su actualizador queda deshabilitado porque el canal público sigue destinado al paquete anteriormente distribuido.
