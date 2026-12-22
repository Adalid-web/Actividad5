import 'package:material_ui/material_ui.dart';

import '../../core/data/datos_locales.dart';
import '../../core/theme/app_theme.dart';

/// Calendario de campo basado en fechas registradas, adaptado al esquema
/// canónico de AgroSmart. Los conteos pertenecen a la organización activa.
class PlanificacionCampo extends StatelessWidget {
  const PlanificacionCampo({required this.datos, super.key});

  final DatosLocales datos;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: datos.consultar(
        "SELECT titulo, fecha_programada, estado_actividad "
        "FROM actividades_agricolas WHERE organizacion_id=? AND eliminado=0 "
        "AND estado_actividad IN ('pendiente','en_progreso') "
        "ORDER BY fecha_programada",
      ),
      builder: (context, snapshot) {
        final ahora = DateTime.now();
        final hoy = DateTime(ahora.year, ahora.month, ahora.day);
        final fin = DateTime(hoy.year, hoy.month, hoy.day + 7);
        final registros = snapshot.data;
        final proximas = <String>[];
        var vencidas = 0;
        var paraHoy = 0;
        if (registros != null) {
          for (final fila in registros) {
            final fecha =
                DateTime.parse(fila.read<String>('fecha_programada')).toLocal();
            if (fecha.isBefore(hoy)) {
              vencidas++;
            } else if (fecha
                .isBefore(DateTime(hoy.year, hoy.month, hoy.day + 1))) {
              paraHoy++;
            } else if (fecha.isBefore(fin)) {
              proximas.add(fila.read<String>('titulo'));
            }
          }
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Planificación agrícola',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                if (snapshot.hasError)
                  const Text('No se pudo consultar el calendario.')
                else if (registros == null)
                  const LinearProgressIndicator()
                else ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.event_busy_outlined,
                        color: context.agro.red),
                    title: const Text('Actividades vencidas'),
                    trailing: Text('$vencidas'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading:
                        Icon(Icons.today_outlined, color: context.agro.forest),
                    title: const Text('Programadas para hoy'),
                    trailing: Text('$paraHoy'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.calendar_month_outlined,
                        color: context.agro.blue),
                    title: const Text('Próximos seis días'),
                    trailing: Text('${proximas.length}'),
                  ),
                  for (final titulo in proximas.take(3))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(titulo,
                          style: Theme.of(context).textTheme.bodyMedium),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
