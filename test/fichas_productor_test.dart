import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:agrosmart_ai_frontend/core/database/database.dart';
import 'package:agrosmart_ai_frontend/features/sync/repositorio_fichas.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
        OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  }

  test('SQLite conserva pendientes y protege una edición durante el push',
      () async {
    final directorio = await Directory.systemTemp.createTemp('fichas-test-');
    addTearDown(() => directorio.delete(recursive: true));
    final archivo = File('${directorio.path}/fichas.sqlite');
    RepositorioFichasLocal abrir() => RepositorioFichasLocal(
        AgroDatabase(NativeDatabase(archivo,
            setup: (db) => db.execute('PRAGMA foreign_keys = ON'))));

    final primero = abrir();
    await primero.abrir();
    final guardada = primero.cambios.first;
    await primero.guardar('Rosa', 'Uriondo');
    final ficha = (await guardada).single;
    await primero.cerrar();

    final segundo = abrir();
    addTearDown(segundo.cerrar);
    final reabierta = segundo.cambios.first;
    await segundo.abrir();
    expect((await reabierta).single.pendiente, isTrue);

    await segundo.sincronizar((metodo, ruta, [datos]) async {
      if (metodo == 'GET') return <Object>[];
      final enviado = ((datos! as Map)['fichas'] as List).single;
      await segundo.guardar('Rosa editada', 'Uriondo', anterior: ficha);
      return [
        {'ficha': enviado, 'aplicada': true}
      ];
    });
    final resultado = await segundo.db
        .customSelect('SELECT id,nombre,pendiente FROM fichas_productor')
        .getSingle();
    expect(resultado.read<String>('id'), ficha.id);
    expect(resultado.read<String>('nombre'), 'Rosa editada');
    expect(resultado.read<int>('pendiente'), 1);
  });
}
