# Actividad 8 en AgroSmart AI

Acceso: menú lateral > Sincronización > Actividad 8 · Inspector de campo. Las evidencias originales están en evidence/actividad_08/.

# AgroCampo Inspector (`agrotech_inspector`)

Aplicación móvil en **Flutter** desarrollada bajo arquitectura **MVI (Model–View–Intent)** para el registro de hallazgos agroindustriales en campo (viñedos, huertos frutícolas y lotes de cultivo en Tarija) mediante fotografía real con cámara nativa, nota de voz técnica y gestión segura de permisos en Android.

---

## Características principales

- **Arquitectura MVI estricta**:
  - **Model** (`lib/features/inspector/mvi/inspector_state.dart`): estado único e inmutable `InspectorState` con semáforo de permisos (`EstadoPermiso`), estado de grabación/reproducción, rutas locales de fotografía y audio, contexto AgroTech y mensajes de error.
  - **Intent** (`lib/features/inspector/mvi/inspector_intent.dart`): acciones selladas con `sealed class InspectorIntent` de Dart 3.
  - **Controller / Store** (`lib/features/inspector/mvi/inspector_controller.dart`): `ValueNotifier<InspectorState>` que procesa todos los intents en `dispatch(...)` y coordina los plugins nativos.
  - **View pasiva** (`lib/features/inspector/ui/inspector_screen.dart`): `InspectorScreen` escucha el estado con `ValueListenableBuilder<InspectorState>`, re-verifica permisos al volver de Ajustes con `AppLifecycleListener` y únicamente emite intents.
- **Gestión segura de permisos Android**: verificación previa y solicitud en tiempo de ejecución de `CAMERA` y `RECORD_AUDIO`, manejo de rechazo temporal sin cierres inesperados y botón de redirección a Ajustes del teléfono (`openAppSettings()`) ante denegación permanente.
- **Evidencia fotográfica real**: captura desde la cámara nativa con `image_picker` y vista previa inmediata en pantalla (`Image.file`).
- **Nota de voz técnica**: grabación en formato `.m4a` (`AudioEncoder.aacLc`) dentro del directorio privado de la aplicación (`path_provider`) usando `record`, con indicador visual activo y reproducción en pantalla mediante `just_audio`.

---

## Paquetes libres utilizados (`pub.dev`)

| Necesidad técnica | Paquete | Uso en la aplicación |
| :--- | :--- | :--- |
| Permisos en Android | `permission_handler` | Consultar/solicitar `CAMERA` y `RECORD_AUDIO` y abrir Ajustes del sistema. |
| Acceso a Cámara | `image_picker` | Capturar fotografía real desde la cámara nativa del dispositivo. |
| Acceso a Micrófono | `record` | Grabar notas de voz locales en formato `.m4a`. |
| Reproducción de Audio | `just_audio` | Reproducir y detener la nota de voz grabada. |
| Rutas locales privadas | `path_provider` | Obtener el directorio privado seguro de la app para guardar audios. |

---

## Configuración de Android

- **Manifiesto** (`android/app/src/main/AndroidManifest.xml`):
  - `<uses-permission android:name="android.permission.CAMERA" />`
  - `<uses-permission android:name="android.permission.RECORD_AUDIO" />`
- **Gradle** (`android/app/build.gradle.kts`):
  - `minSdk = 24` y `compileSdk = 37`.

---

## Estructura del proyecto

```text
lib/features/inspector/
├── mvi/
│   ├── inspector_state.dart      # Model: estado inmutable MVI y EstadoPermiso
│   ├── inspector_intent.dart     # Intents: acciones selladas del usuario
│   └── inspector_controller.dart # Controller: transiciones de estado y hardware
└── ui/
    └── inspector_screen.dart     # View pasiva declarativa en Material 3
test/
└── actividad_08_test.dart              # Pruebas unitarias MVI y de interfaz
evidence/actividad_08/evidencias2/                      # Capturas verificadas en dispositivo físico SM J400M
```

---

## Ejecución y pruebas

1. Instalar dependencias:
   ```bash
   flutter pub get
   ```
2. Verificar dispositivos vinculados (por ejemplo, teléfono Android físico con Depuración USB activa):
   ```bash
   flutter devices
   ```
3. Ejecutar la aplicación:
   ```bash
   flutter run
   ```
4. Ejecutar análisis estático y pruebas:
   ```bash
   flutter analyze
   flutter test
   ```

## Verificación de AgroSmart en Android 14

En el emulador AgroSmart_QA_API34 se abrió la demostración y se navegó desde [Sincronización](evidence/actividad_08/android14/sync.png) hasta el [inspector](evidence/actividad_08/android14/inspector.png). Las capturas de evidencias y evidencias2 corresponden a la aplicación original.

| Comprobación | Resultado |
|---|---|
| Flutter analyze | APROBADO |
| Flutter test | APROBADO, 15 pruebas locales y una HTTP ejecutada por separado |
| API .NET 10 y PostgreSQL temporal | APROBADO, migraciones concurrentes, JWT, permisos, CRUD, inventario, conflictos y reintentos |
| IA | APROBADO para el contrato HTTP local con texto e imagen. Proveedor externo NO EJECUTADO |
| APK y AAB de depuración | APROBADO. La APK contiene ARM de 32 y 64 bits y x86_64 |
| Cámara y micrófono físicos en la app integrada | NO EJECUTADO |
| Publicación y firma de producción | NO EJECUTADO |

Android registró 10 452 ms de arranque en frío durante una ejecución de depuración en el emulador. Esta medición incluye la carga de desarrollo. La fluidez en dispositivo físico queda pendiente de medición.

### Arquitectura y datos

~~~mermaid
flowchart LR
  UI[Flutter] --> D[Drift y SQLite]
  D --> C[Cola de cambios]
  C --> API[API ASP.NET Core]
  API --> P[(PostgreSQL)]
  API --> IA[Proveedor de IA]
  UI --> I[Inspector MVI]
  I --> A[Cámara y audio locales]
~~~

~~~mermaid
erDiagram
  ORGANIZACIONES ||--o{ PRODUCTORES : agrupa
  PRODUCTORES ||--o{ PARCELAS : gestiona
  PARCELAS ||--o{ LOTES_CULTIVO : contiene
  LOTES_CULTIVO ||--o{ ACTIVIDADES_AGRICOLAS : registra
  INSUMOS_AGRICOLAS ||--o{ MOVIMIENTOS_INVENTARIO : acumula
~~~

La API guarda las credenciales del proveedor en el servidor. La app muestra errores controlados y avisa del envío de imágenes. La prueba de permisos se limita a las rutas cubiertas por backend/prueba_api.py. Los datos de demostración son sintéticos y la configuración de firma actual es de desarrollo.

Para reconstruir la APK de prueba, ejecuta `flutter build apk --debug --target-platform android-arm,android-arm64,android-x64`. Para generar el paquete usa `flutter build appbundle --debug`.
