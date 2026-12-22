import 'dart:async';

import 'package:drift/drift.dart';

import '../../core/database/database.dart';
import '../../core/database/database_ids.dart';

typedef EnviarFichas = Future<Object?> Function(String metodo, String ruta,
    [Object? cuerpo]);

class FichaProductor {
  const FichaProductor(
      this.id, this.nombre, this.comunidad, this.actualizadoMs, this.eliminado,
      {this.pendiente = false});

  factory FichaProductor.remota(Map<String, dynamic> json) => FichaProductor(
        json['id'] as String,
        json['nombre'] as String,
        json['comunidad'] as String,
        json['actualizadoMs'] as int,
        json['eliminado'] as bool,
      );

  final String id;
  final String nombre;
  final String comunidad;
  final int actualizadoMs;
  final bool eliminado;
  final bool pendiente;

  Map<String, Object> toJson() => {
        'id': id,
        'nombre': nombre,
        'comunidad': comunidad,
        'actualizadoMs': actualizadoMs,
        'eliminado': eliminado,
      };
}

class RepositorioFichasLocal {
  RepositorioFichasLocal(this.db);
  final AgroDatabase db;
  final _cambios = StreamController<List<FichaProductor>>.broadcast();

  Stream<List<FichaProductor>> get cambios => _cambios.stream;

  Future<void> abrir() async {
    await db.transaction(() async {
      await db.customStatement('''
        CREATE TABLE IF NOT EXISTS fichas_productor (
          id TEXT PRIMARY KEY NOT NULL, nombre TEXT NOT NULL, comunidad TEXT NOT NULL,
          actualizado_ms INTEGER NOT NULL CHECK(actualizado_ms > 0),
          eliminado INTEGER NOT NULL CHECK(eliminado IN (0,1)),
          pendiente INTEGER NOT NULL CHECK(pendiente IN (0,1))
        )
      ''');
      await db.customStatement(
          'CREATE TABLE IF NOT EXISTS cursor_fichas (clave INTEGER PRIMARY KEY CHECK(clave=1), valor INTEGER NOT NULL)');
    });
    await _publicar();
  }

  Future<List<FichaProductor>> _leer(String filtro) async {
    final filas = await db
        .customSelect(
            'SELECT * FROM fichas_productor WHERE $filtro ORDER BY actualizado_ms DESC,id')
        .get();
    return filas
        .map((f) => FichaProductor(
              f.read('id'),
              f.read('nombre'),
              f.read('comunidad'),
              f.read('actualizado_ms'),
              f.read<int>('eliminado') == 1,
              pendiente: f.read<int>('pendiente') == 1,
            ))
        .toList();
  }

  Future<void> _publicar() async {
    final filas = await _leer('eliminado=0');
    if (!_cambios.isClosed) _cambios.add(filas);
  }

  Future<void> guardar(String nombre, String comunidad,
      {FichaProductor? anterior, bool eliminar = false}) async {
    final ahora = DateTime.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      final id = anterior?.id ?? newUuidV4();
      final vigente = await _buscar(id);
      if (vigente?.read<int>('eliminado') == 1) {
        throw StateError('Esta ficha ya fue dada de baja.');
      }
      final version = vigente?.read<int>('actualizado_ms') ?? 0;
      await _escribir(FichaProductor(id, nombre.trim(), comunidad.trim(),
          ahora > version ? ahora : version + 1, eliminar,
          pendiente: true));
    });
    await _publicar();
  }

  Future<QueryRow?> _buscar(String id) => db.customSelect(
        'SELECT * FROM fichas_productor WHERE id=?',
        variables: [Variable(id)],
      ).getSingleOrNull();

  Future<void> _escribir(FichaProductor f) => db.customStatement('''
    INSERT INTO fichas_productor VALUES(?,?,?,?,?,?)
    ON CONFLICT(id) DO UPDATE SET nombre=excluded.nombre, comunidad=excluded.comunidad,
      actualizado_ms=excluded.actualizado_ms, eliminado=excluded.eliminado,
      pendiente=excluded.pendiente
    ''', [
        f.id,
        f.nombre,
        f.comunidad,
        f.actualizadoMs,
        f.eliminado ? 1 : 0,
        f.pendiente ? 1 : 0
      ]);

  Future<void> _fusionar(FichaProductor remota) async {
    final local = await _buscar(remota.id);
    if (local == null ||
        remota.actualizadoMs >= local.read<int>('actualizado_ms')) {
      await _escribir(remota);
    }
  }

  Future<int> sincronizar(EnviarFichas enviar) async {
    final pendientes = await _leer('pendiente=1');
    for (var i = 0; i < pendientes.length; i += 100) {
      final grupo = pendientes.skip(i).take(100).toList();
      final recibos = await enviar('POST', '/push', {
        'fichas': grupo.map((f) => f.toJson()).toList(),
      }) as List<dynamic>;
      final fichas = recibos
          .map((r) => FichaProductor.remota(
              (r as Map<String, dynamic>)['ficha'] as Map<String, dynamic>))
          .toList();
      if (fichas.length != grupo.length ||
          !fichas.every((r) => grupo.any((f) => f.id == r.id))) {
        throw const FormatException('Recibos de sincronización incompletos.');
      }
      await db.transaction(() async {
        for (final ficha in fichas) {
          await _fusionar(ficha);
        }
      });
      await _publicar();
    }
    var cursor = (await db
                .customSelect('SELECT valor FROM cursor_fichas WHERE clave=1')
                .getSingleOrNull())
            ?.read<int>('valor') ??
        0;
    while (true) {
      final pagina =
          await enviar('GET', '/pull?cursor=$cursor') as List<dynamic>;
      if (pagina.isEmpty) break;
      await db.transaction(() async {
        for (final cambio in pagina.cast<Map<String, dynamic>>()) {
          final siguiente = cambio['cursor'] as int;
          if (siguiente <= cursor) {
            throw const FormatException('Cursor fuera de orden.');
          }
          await _fusionar(
              FichaProductor.remota(cambio['ficha'] as Map<String, dynamic>));
          cursor = siguiente;
        }
        await db.customStatement(
            'INSERT OR REPLACE INTO cursor_fichas VALUES(1,?)', [cursor]);
      });
      await _publicar();
    }
    return pendientes.length;
  }

  Future<void> cerrar() async {
    await _cambios.close();
    await db.close();
  }
}
