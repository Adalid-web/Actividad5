import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/database/agro_persistence.dart';

class InspeccionRepo {
  InspeccionRepo(this.db, {this.directorioEvidencias});

  final AgroDatabase db;
  final Directory? directorioEvidencias;

  Future<void> _preparar() => db.customStatement('''
    CREATE TABLE IF NOT EXISTS inspeccion_evidencias (
      organizacion_id TEXT NOT NULL,
      actividad_id TEXT NOT NULL,
      foto TEXT,
      audio TEXT,
      PRIMARY KEY (organizacion_id, actividad_id),
      FOREIGN KEY (organizacion_id, actividad_id)
        REFERENCES actividades_agricolas(organizacion_id, id) ON DELETE CASCADE
    )
  ''');

  Future<String> guardar({
    required String organizacionId,
    required String usuarioId,
    required String parcelaId,
    required String tipo,
    required String observacion,
    String? foto,
    String? audio,
  }) async {
    if (tipo.trim().isEmpty || observacion.trim().isEmpty) {
      throw const FormatException('Indica el hallazgo y la observación.');
    }
    final id = newUuidV4();
    Directory? carpeta;
    String? fotoGuardada;
    String? audioGuardado;
    try {
      if (foto != null || audio != null) {
        final raiz =
            directorioEvidencias ?? await getApplicationSupportDirectory();
        carpeta = Directory('${raiz.path}/inspecciones/$id');
        await carpeta.create(recursive: true);
        if (foto != null) {
          fotoGuardada =
              (await File(foto).copy('${carpeta.path}/foto.jpg')).path;
        }
        if (audio != null) {
          audioGuardado =
              (await File(audio).copy('${carpeta.path}/audio.m4a')).path;
        }
      }
      return await db.transaction(() async {
        await _preparar();
        final parcelas = await db.customSelect(
          'SELECT id FROM parcelas WHERE organizacion_id=? AND id=? AND eliminado=0',
          variables: [Variable(organizacionId), Variable(parcelaId)],
        ).get();
        if (parcelas.isEmpty) {
          throw StateError('La parcela ya no está disponible.');
        }
        await FarmDao(db).guardarActividad(
          id: id,
          organizationId: organizacionId,
          usuarioId: usuarioId,
          parcelaId: parcelaId,
          titulo: 'Inspección: $tipo',
          descripcion: observacion.trim(),
          fechaProgramadaUtc: utcNowIso(),
          estadoActividad: 'completada',
        );
        await db.customStatement(
          'INSERT INTO inspeccion_evidencias VALUES (?,?,?,?)',
          [organizacionId, id, fotoGuardada, audioGuardado],
        );
        return id;
      });
    } catch (_) {
      if (carpeta != null) {
        for (final ruta in [fotoGuardada, audioGuardado]) {
          if (ruta != null && await File(ruta).exists()) {
            await File(ruta).delete();
          }
        }
        if (await carpeta.exists() && await carpeta.list().isEmpty) {
          await carpeta.delete();
        }
      }
      rethrow;
    }
  }

  Future<List<QueryRow>> listar(String organizacionId) async {
    await _preparar();
    return db.customSelect('''
      SELECT a.titulo, a.descripcion, a.fecha_programada, e.foto, e.audio, p.nombre AS parcela
      FROM inspeccion_evidencias e
      JOIN actividades_agricolas a ON a.organizacion_id=e.organizacion_id AND a.id=e.actividad_id
      JOIN parcelas p ON p.organizacion_id=a.organizacion_id AND p.id=a.parcela_id
      WHERE e.organizacion_id=? AND a.eliminado=0
      ORDER BY a.fecha_programada DESC
    ''', variables: [Variable(organizacionId)]).get();
  }
}
