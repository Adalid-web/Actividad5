import 'package:material_ui/material_ui.dart';

import '../../core/data/datos_locales.dart';
import '../../core/database/inventory_repository.dart';

/// Proyección descriptiva de consumo, inspirada en SupplyProjection del
/// checkpoint. Solo utiliza salidas registradas que no hayan sido revertidas.
class ProyeccionInsumos extends StatelessWidget {
  const ProyeccionInsumos({required this.datos, super.key});
  final DatosLocales datos;

  static double? proyectar(List<double> semanas) {
    final activas = semanas.where((valor) => valor > 0).length;
    if (semanas.length != 8 || activas < 4) return null;
    final ordenadas = [...semanas]..sort();
    return ordenadas[3] + ordenadas[4];
  }

  Future<List<String>> _consultar() async {
    final filas = await datos.consultar(
        "SELECT m.insumo_id, i.nombre, u.abreviatura, m.cantidad, "
        "m.fecha_actualizacion FROM movimientos_inventario m "
        "JOIN insumos_agricolas i ON i.id=m.insumo_id AND i.organizacion_id=m.organizacion_id "
        "JOIN unidades_medida u ON u.id=i.unidad_medida_id AND u.organizacion_id=i.organizacion_id "
        "WHERE m.organizacion_id=? AND m.tipo_movimiento='salida' AND i.eliminado=0 "
        "AND NOT EXISTS (SELECT 1 FROM movimientos_inventario r WHERE "
        "r.organizacion_id=m.organizacion_id AND r.movimiento_revertido_id=m.id)");
    final hoy = DateTime.now().toUtc();
    final semanas = <String, List<double>>{};
    final nombres = <String, String>{};
    final unidades = <String, String>{};
    for (final fila in filas) {
      final fecha = DateTime.parse(fila.read<String>('fecha_actualizacion'));
      final dias = hoy.difference(fecha).inDays;
      if (fecha.isAfter(hoy) || dias >= 56) continue;
      final id = fila.read<String>('insumo_id');
      final valores = semanas.putIfAbsent(id, () => List.filled(8, 0));
      valores[dias ~/ 7] += fila.read<double>('cantidad');
      nombres[id] = fila.read<String>('nombre');
      unidades[id] = fila.read<String>('abreviatura');
    }
    final resultados = <String>[];
    for (final entrada in semanas.entries) {
      final estimacion = proyectar(entrada.value);
      if (estimacion == null) continue;
      final saldo =
          await InventoryDao(datos.db).saldo(datos.idOrganizacion, entrada.key);
      resultados.add(
          '${nombres[entrada.key]}: ${estimacion.toStringAsFixed(1)} ${unidades[entrada.key]} en 14 días. '
          '${saldo < estimacion ? "Posible faltante." : "Saldo actual suficiente."}');
    }
    return resultados;
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: FutureBuilder<List<String>>(
          future: _consultar(),
          builder: (context, snapshot) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Proyección de consumo',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('Mediana de ocho semanas de consumo registrado.'),
              const SizedBox(height: 12),
              if (snapshot.hasError)
                const Text('No se pudo consultar el historial.')
              else if (!snapshot.hasData)
                const LinearProgressIndicator()
              else if (snapshot.data!.isEmpty)
                const Text(
                    'Se necesitan salidas registradas en al menos cuatro semanas.')
              else
                for (final resultado in snapshot.data!)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(resultado)),
            ],
          ),
        ),
      ),
    );
  }
}
