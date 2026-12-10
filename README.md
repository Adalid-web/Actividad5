# Actividad 5 — AgroSmart QA

Entrega de demostración preparada desde una copia aislada de QA. No es una versión de producción.

## Alcance

- CRUD local de productores con datos sintéticos. El borrado se implementa como archivo lógico para conservar el historial.
- Active Recall con tres tarjetas. La respuesta se oculta hasta que se intenta recordar; las respuestas y autoevaluaciones no se guardan ni sincronizan.
- La aplicación se identifica como `com.agrosmart.activity5qa` y se ejecuta en modo debug.
- No se conectan cuentas reales, servicios remotos ni datos agrícolas reales.

## Capturas

Las imágenes de `evidence/` se tomaron del emulador Android QA con información sintética.

## Requisitos y comprobaciones

Probado con Flutter 3.50.2 y Dart 3.14.2:

```powershell
cd apps/agrosmart_preview
flutter pub get
flutter test --no-pub test/active_recall_test.dart
flutter analyze --no-pub lib/active_recall_page.dart lib/agriculture_panel.dart
flutter build apk --debug
```

La compilación debug y las pruebas focalizadas no constituyen una certificación de producción ni de otros dispositivos.
