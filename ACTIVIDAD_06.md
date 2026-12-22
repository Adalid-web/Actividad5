# Actividad 6 · Control de errores y concurrencia en AgroSmart AI

**Asignatura** Aplicaciones Móviles I (SIS-0180)  
**Integrantes** Completar antes de entregar.  
**Rama o commits en GitHub** Agregar el enlace que corresponda a la entrega del equipo.

## Diagnóstico y controles

| Riesgo | Punto del proyecto | Control y verificación |
|---|---|---|
| Espera sin respuesta | Cliente HTTP y pantalla de sincronización | La prueba de red fuerza un timeout, explica el fallo y permite repetir la operación. El cliente HTTP real conserva su propio límite de espera. |
| Datos inválidos dentro de un lote | Validación previa al envío | El isolate separa pesos no positivos y sigue procesando las demás filas. |
| Trabajo intensivo en el hilo de interfaz | Generación y validación masiva | `Isolate.run` calcula el lote y sus estadísticas fuera del isolate de Flutter. |
| Interfaz desactualizada | Visualización del avance por bloques | La pantalla consume un Stream. Cada emisión actualiza el contador y la barra con la cantidad recibida. |
| Actualización de una vista cerrada | Salida durante el procesamiento o la espera de red | `dispose` cancela la suscripción y los callbacks comprueban `mounted`. |

## Evidencias

Ruta en Android: **Explorar demostración → ☰ → Sincronización → Actividad 6 · Prueba de lotes**.

1. Pulsa **Simular procesamiento masivo de lotes**. Mientras sube el contador, pulsa dos veces **Probar respuesta de la pantalla** y toma la captura con la barra a mitad de recorrido, el contador y los toques. Un vídeo corto muestra mejor el movimiento.
2. Al terminar, captura el resultado con **4.950 de 4.950 válidos procesados** y **50 registros inválidos aislados**. El texto de la app puede mostrar los números sin separador de miles.
3. Pulsa **Simular timeout de red**. Captura el aviso **Tiempo de espera agotado** con el botón **Reintentar**. Pulsa ese botón y captura **Reintento completado**.
4. Inicia otro lote y vuelve atrás antes de que termine. Captura la consola de Flutter con **vista cerrada, suscripción cancelada**. Espera a que pase el tiempo de prueba para comprobar que no aparece `setState() called after dispose()`.
5. Con la app iniciada desde `flutter run`, abre el enlace de DevTools que imprime la terminal. Selecciona **Performance**, inicia la grabación, procesa el lote y detén la grabación. Captura **Flutter frames chart** con el intervalo del lote visible. Registra los tiempos que observaste en tu emulador o dispositivo. A 60 Hz, cada cuadro tiene un presupuesto de aproximadamente 16,7 ms.

### Medición en modo profile

Para medir la versión con la animación optimizada, ejecuta desde la carpeta raíz:

```powershell
flutter build apk --profile --dart-define=MEDIR_LOTE=true
$adb = 'C:/Android/Sdk/platform-tools/adb.exe'
& $adb -s emulator-5554 install -r build/app/outputs/apk/profile/app-profile.apk
& $adb -s emulator-5554 shell am start -n com.example.agrosmart_ai_frontend/.MainActivity
```

Abre la actividad, ejecuta el lote y espera dos segundos después de finalizar. En PowerShell, consulta el resumen de cuadros.

```powershell
& $adb -s emulator-5554 logcat -d -s flutter:I | Select-String 'Actividad 6 rendimiento'
```

El resumen calcula la cadencia desde el primer bloque de progreso hasta el fin de la animación. Cuenta por separado los cuadros cuyo trabajo de UI superó 16,67 ms, los cuadros cuyo raster superó 16,67 ms y los intervalos superiores a 25 ms. Conviene identificar el backend gráfico mediante `adb shell dumpsys SurfaceFlinger`. Un emulador con SwiftShader renderiza por software y sus resultados describen esa configuración.

### Resultados observados en Android 34

Las pruebas usaron un APK profile y una resolución de 720 × 1280. Estos son los resultados de dos lotes por configuración con Impeller.

| Configuración | Cuadros registrados por lote | Cuadros sobre 16,67 ms en UI o raster |
|---|---:|---:|
| AgroSmart QA con SwiftShader | 147 y 139 | 135 y 126 |
| AVD temporal con Intel HD Graphics 630 | 162 y 139 | 99 y 93 |

Ambas configuraciones completaron los lotes y conservaron el conteo de 50 registros inválidos. Ninguna acreditó 60 FPS sostenidos. Para documentar el objetivo en un dispositivo físico, repite la medición en modo profile y registra el modelo y la frecuencia de pantalla.

El 15 de diciembre se repitió la prueba con GPU Intel, el mismo APK profile y resolución de 720 × 1280. Esta medición distingue el coste de UI del de raster.

| Backend de Flutter | FPS por lote | Cuadros lentos de UI | Cuadros lentos de raster | Intervalos superiores a 25 ms |
|---|---|---|---|---|
| Impeller OpenGL ES | 48,1 y 38,7 | 0 y 1 | 76 y 83 | 45 y 71 |
| Skia | 47,1 y 50,5 | 1 y 1 | 84 y 57 | 46 y 34 |

El raster excedió el presupuesto con mayor frecuencia que la UI en los cuatro lotes. La comparación usó la opción de arranque de Android para desactivar Impeller durante dos corridas.

Dos corridas adicionales en el emulador principal `emulator-5554`, en modo profile con Impeller y SwiftShader, registraron **39,3 FPS** y **40,6 FPS**. En ambas hubo un cuadro de UI sobre 16,67 ms. El raster superó ese umbral en 178 de 189 cuadros y en 172 de 195, respectivamente.

## Análisis crítico

La validación de pesos, la separación de filas inválidas y la acumulación de kilos se ejecutan en un isolate. Una función CPU-intensiva que corre en el hilo principal puede retrasar la atención de eventos aunque el método que la llama sea `async`. Que un lote pequeño se vea fluido en un equipo rápido no demuestra que el mismo recorrido conserve la latencia en un teléfono de entrada. El gráfico de cuadros permite comparar los intervalos que exceden el presupuesto de renderizado en el dispositivo evaluado. Los 240 ms entre emisiones corresponden a la latencia deliberada del escenario de práctica, por lo que el intervalo visible completo no representa el tiempo de CPU.

El timeout prueba que se puede volver a un estado interactivo después de una espera agotada. El resultado del reintento indica éxito en el escenario controlado. Harían falta pruebas del servicio real con mala señal para medir su tasa de recuperación. Separar los pesos inválidos conserva el resto de la carga, aunque en producción se necesitaría guardar un motivo y un identificador de fila para corregir los registros. Al abandonar la pantalla durante el proceso se cancela la escucha. El cálculo aislado o una espera que ya arrancó pueden terminar, pero sus resultados dejan de actualizar la vista.

En dispositivos económicos, el coste de copiar datos entre isolates y la memoria del lote crecen con su volumen. Si aumenta el tamaño, conviene medir memoria, usar paginación y mantener transacciones acotadas si los bloques se persisten. También conviene probar pérdida de señal y reanudación mientras la aplicación cambia de estado. Los bloques de la actividad circulan en un Stream de práctica y no se escriben en SQLite ni se envían a PostgreSQL, para que la carga sintética quede fuera de los datos operativos.

**Completar con la gráfica real** Anotar el dispositivo, modo de ejecución, duración observada y cuadros lentos. Exportar con la carátula y las capturas como `ControlErrores_Flutter_NombreEquipo.pdf`. La consigna solicita que cada integrante entregue el PDF en Moodle.
