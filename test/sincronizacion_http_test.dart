import 'dart:convert';
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:agrosmart_ai_frontend/core/database/agro_persistence.dart';
import 'package:agrosmart_ai_frontend/core/database/sincronizacion_remota.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:sqlite3/open.dart';

void main() {
  final url = Platform.environment['AGRO_API_PRUEBA_URL'];
  final token = Platform.environment['AGRO_API_PRUEBA_TOKEN'];
  final organizacion = Platform.environment['AGRO_API_PRUEBA_ORG'];
  if (Platform.isWindows) {
    open.overrideFor(
        OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  }

  test('SQLite sincroniza con la API y PostgreSQL por HTTP', () async {
    final base = Uri.parse(url!);
    final prefijo = '/api/organizaciones/$organizacion';
    final cliente = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    addTearDown(() => cliente.close(force: true));

    Future<Object?> solicitar(String metodo, String ruta,
        [Object? cuerpo]) async {
      final peticion =
          await cliente.openUrl(metodo, base.resolve(prefijo + ruta));
      peticion.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (cuerpo != null) {
        peticion.headers.contentType = ContentType.json;
        peticion.write(jsonEncode(cuerpo));
      }
      final respuesta = await peticion.close();
      final contenido = await utf8.decoder.bind(respuesta).join();
      expect(respuesta.statusCode, inInclusiveRange(200, 299),
          reason: '$metodo $ruta: $contenido');
      return contenido.isEmpty ? null : jsonDecode(contenido);
    }

    final db = await createInMemoryTestDatabase();
    addTearDown(db.close);
    await db.customStatement(
      'INSERT INTO organizaciones(id,nombre,fecha_actualizacion) VALUES (?,?,?)',
      [organizacion, 'Organización de prueba', utcNowIso()],
    );
    final sincronizacion =
        SincronizacionRemota(db, organizacion!, newUuidV4(), solicitar);
    await sincronizacion.sincronizar();
    final unidades =
        await db.customSelect('SELECT id FROM unidades_medida').get();
    expect(unidades, isNotEmpty);

    final productor = await FarmDao(db).guardarProductor(
      organizationId: organizacion,
      nombreCompleto: 'Productora registrada sin conexión',
      comunidad: 'Tarija',
    );
    expect(await SyncDao(db).pending(organizacion), hasLength(1));
    final progreso = <(int, int, String)>[];
    await sincronizacion.sincronizar(onProgress: (hechos, total, fase) {
      progreso.add((hechos, total, fase));
    });
    expect(progreso, contains((1, 1, 'Enviando cambios')));
    expect(progreso.last, (1, 1, 'Descargando cambios'));
    expect(await SyncDao(db).pending(organizacion), isEmpty);
    final remoto = await solicitar('GET', '/productores/$productor')
        as Map<String, dynamic>;
    expect(remoto['datos']['nombreCompleto'],
        'Productora registrada sin conexión');

    await solicitar('PUT', '/productores/$productor', {
      'versionBase': remoto['version'],
      'datos': {
        'nombreCompleto': 'Nombre actualizado en API',
        'comunidad': 'Tarija',
        'telefono': null
      },
    });
    await sincronizacion.sincronizar();
    final fila = await db
        .customSelect(
          "SELECT nombre_completo,version FROM productores WHERE id='$productor'",
        )
        .getSingle();
    expect(fila.read<String>('nombre_completo'), 'Nombre actualizado en API');
    expect(fila.read<int>('version'), 2);
    await FarmDao(db).eliminarProductor(
      organizationId: organizacion,
      id: productor,
      expectedVersion: 2,
    );
    await sincronizacion.sincronizar();
    final eliminado = await db.customSelect(
      'SELECT eliminado FROM productores WHERE id=?',
      variables: [Variable(productor)],
    ).getSingle();
    expect(eliminado.read<int>('eliminado'), 1);
    expect(await SyncDao(db).pending(organizacion), isEmpty);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  },
      skip: url == null || token == null || organizacion == null,
      timeout: const Timeout(Duration(seconds: 60)));
}
