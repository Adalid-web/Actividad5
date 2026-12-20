import 'dart:ffi';
import 'dart:io';

import 'package:agrosmart_ai_frontend/core/data/datos_locales.dart';
import 'package:agrosmart_ai_frontend/core/database/agro_persistence.dart';
import 'package:agrosmart_ai_frontend/features/inspector/inspeccion_repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
        OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  }

  test('inspección crea actividad, encola observación y persiste evidencia',
      () async {
    final db = await createInMemoryTestDatabase(seed: true);
    addTearDown(db.close);
    final temp = await Directory.systemTemp.createTemp('agro-inspeccion');
    addTearDown(() async {
      for (final item in await temp.list(recursive: true).toList()) {
        if (item is File) await item.delete();
      }
      await for (final item in temp.list()) {
        if (item is Directory) {
          await for (final sub in item.list()) {
            if (sub is Directory) await sub.delete();
          }
          await item.delete();
        }
      }
      await temp.delete();
    });
    final local = DatosLocales(db);
    await local.cargar();
    final parcela = local.opciones[2]!.keys.first;
    final foto = File('${temp.path}/entrada.jpg');
    await foto.writeAsBytes([1, 2, 3]);
    final repo = InspeccionRepo(db, directorioEvidencias: temp);
    final id = await repo.guardar(
      organizacionId: local.idOrganizacion,
      usuarioId: local.idUsuario,
      parcelaId: parcela,
      tipo: 'Riego / Suelo',
      observacion: 'Se requiere revisar suelo',
      foto: foto.path,
    );
    await foto.delete();
    final registros = await repo.listar(local.idOrganizacion);
    expect(registros.single.read<String>('descripcion'),
        'Se requiere revisar suelo');
    final ruta = registros.single.read<String>('foto');
    expect(await File(ruta).readAsBytes(), [1, 2, 3]);
    final cola = await SyncDao(db).pending(local.idOrganizacion);
    expect(
        cola.any((fila) =>
            fila['entidad_id'] == id &&
            fila['entidad'] == 'actividades_agricolas'),
        isTrue);
    expect(await repo.listar('organizacion-inexistente'), isEmpty);
  });
}
