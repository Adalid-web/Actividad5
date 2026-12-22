# Continuidad AgroSmart AI

Estado: release_ready=NO.

La raíz activa de Flutter es D:/PF/AgroSmart_AI_Frontend/AgroSmart_AI. El backend ASP.NET Core y las migraciones anteriores se conservan. El esquema Supabase se prepara mediante migraciones versionadas y su activación requiere autorización explícita. Las pruebas de cuentas reales, almacenamiento, distribución y firma se realizan después de desplegar las funciones y migraciones.

La verificación del checkpoint cubre archivos de fuentes incluidos en Git o incorporados al trabajo actual. Excluye resultados de compilación, configuración local, secretos y evidencias. La aplicación continúa guardando cambios agrícolas en SQLite.

El archivo adjunto Jarvis es una aplicación web con React, Node y un asistente basado en Claude Agent SDK. Se conserva como referencia externa. El prompt de esta entrega excluye agent-sdk-dev, y las funcionalidades agrícolas permanecen en Flutter y el backend de AgroSmart.


## Validación del candidato

- Flutter Analyze sin incidencias, 56 pruebas Flutter aprobadas. La prueba HTTP omitida en esa suite se ejecutó después con ASP.NET y PostgreSQL temporal y también aprobó (57 en total).
- PostgreSQL aislado: las tres migraciones Supabase aplican con dobles de Auth/Storage. RLS en todas las tablas públicas, catálogo e inventario idempotentes, pull y aislamiento entre cuentas.
- API ASP.NET Core: compilación .NET 10 sin advertencias ni errores; prueba HTTP de JWT, permisos, CRUD, conflictos, idempotencia, inventario y pull aprobada.
- 70 archivos Dart verificados. Diez combinaciones de tema y brillo verificadas con tres pares de colores de texto por combinación.
- El esquema activo de SQLite sigue siendo el del repositorio actual. El v14 cifrado del checkpoint histórico permanece sin certificación en estas pruebas. El nuevo acceso offline usa Argon2id con sal y vínculo en Keystore por hasta 24 horas para cuentas previamente autorizadas sin MFA. Falta validar manipulación y rollback en hardware.
- Supabase remoto consultado exclusivamente en lectura. El asesor de seguridad detectó permisos innecesarios para ejecutar una función RLS. La corrección condicional está en el SQL candidato. El asesor de rendimiento no devolvió incidencias antes del despliegue.
- Se requiere validación adicional con cuentas reales, correo, inscripción MFA, recuperación local con códigos de un solo uso, revocación remota, consola web con cookies y CSRF, gesto predictivo Android 13+ y una actualización APK firmada.
- La app Android actual no muestra URL del servidor ni claves en su configuración. Usa únicamente la configuración pública inyectada desde env/prod.json, excluida del manifiesto y Git.

- Samsung SM-J400M: compilación, instalación y lanzamiento satisfactorios con flutter run -d 4200a58fca9c657f --dart-define-from-file=env/prod.json. Se verificaron mostrar/ocultar contraseña, formularios de registro y recuperación (cancelados sin enviar datos), navegación Atrás desde Sincronización a Inicio y estilos Dorado/Bosque.
- Deno no estaba disponible localmente; las Edge Functions requieren pruebas en QA tras el despliegue autorizado.

## Activación que requiere autorización

1. Aplicar las tres migraciones de database/supabase/migrations/ preferentemente en una rama o entorno de QA.
2. Desplegar auth-login y app-update-check, configurar el secreto de limitación de tasa solo en Edge y permitir el redirect de recuperación en Auth. Ejecutar asesores nuevamente y probar cuentas reales y correo.
3. Aprobar la firma de producción y publicar un APK más reciente mediante tool/publish_release.ps1. El script bloquea la firma de debug.

El estado release_ready sigue en NO.


## Activación autorizada de Supabase

Se aplicaron las migraciones base, autorización, sincronización y clave de límites en una transacción registrada como agrosmart_backend_integral. Las migraciones de permisos de búsqueda y endurecimiento de auditoría quedaron registradas por separado. La base remota contiene 23 tablas públicas, todas con RLS. Auth-login y app-update-check están desplegadas y activas. Las pruebas HTTP de actualización (200) y acceso inexistente por correo/usuario (401) aprobaron.

El HMAC de limitación se calcula en PostgreSQL mediante una clave aleatoria privada y una función ejecutable solo por service_role. No se almacena una clave privilegiada en el cliente. El proveedor de correo, confirmación de cuenta y autenticación con cuentas reales requieren validación de usuario.

Se añadió la importación explícita e idempotente de productores nuevos desde la cuenta local a la organización seleccionada. El origen conserva su cambio pendiente hasta que el destino confirma la sincronización. La prueba de traslado y las 57 pruebas Flutter locales aprobaron; Flutter Analyze no mostró incidencias. Los otros tipos de registros locales aún necesitan un mapeo de referencias antes de transferirlos entre organizaciones.

Estado de producción: release_ready=NO. La firma y publicación de APK siguen pendientes.
