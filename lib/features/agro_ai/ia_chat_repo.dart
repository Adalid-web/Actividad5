import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/data/datos_locales.dart';
import 'nexus_agro_engine.dart';

class MensajeIa {
  const MensajeIa({
    required this.id,
    required this.rol, // usuario | asistente
    required this.contenido,
    required this.especialista,
    required this.modo,
    required this.origen,
    required this.fechaUtc,
    this.latenciaMs = 0,
    this.actividades = const [],
    this.imagenRuta,
  });

  final String id;
  final String rol;
  final String contenido;
  final String especialista;
  final String modo;
  final String origen;
  final String fechaUtc;
  final int latenciaMs;
  final List<ActividadAgente> actividades;
  final String? imagenRuta;

  bool get esUsuario => rol == 'usuario';
}

/// Persistencia local del historial de conversaciones de AgroSmart IA
/// aislada por `organizacion_id`, inspirada en `app.py` / SQLite de Nexus AI 4.0.
class IaChatRepo {
  IaChatRepo(this.datos);
  final DatosLocales datos;

  Future<void> _asegurarTabla() => datos.db.customStatement('''
    CREATE TABLE IF NOT EXISTS ia_mensajes (
      id TEXT PRIMARY KEY,
      organizacion_id TEXT NOT NULL,
      rol TEXT NOT NULL,
      contenido TEXT NOT NULL,
      especialista TEXT NOT NULL,
      modo TEXT NOT NULL,
      origen TEXT NOT NULL,
      fecha_utc TEXT NOT NULL,
      latencia_ms INTEGER NOT NULL DEFAULT 0,
      actividades_json TEXT,
      imagen_ruta TEXT
    )
  ''');

  Future<List<MensajeIa>> listar({int limite = 60}) async {
    await _asegurarTabla();
    final filas = await datos.db.customSelect(
      'SELECT * FROM ia_mensajes WHERE organizacion_id = ? '
      'ORDER BY fecha_utc DESC LIMIT ?',
      variables: [
        Variable<String>(datos.idOrganizacion),
        Variable<int>(limite),
      ],
    ).get();
    final lista = <MensajeIa>[];
    for (final f in filas.reversed) {
      final rawAct = f.readNullable<String>('actividades_json');
      final acts = <ActividadAgente>[];
      if (rawAct != null && rawAct.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawAct) as List<dynamic>;
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              acts.add(ActividadAgente(
                nombre: item['nombre']?.toString() ?? '',
                estado: item['estado']?.toString() ?? 'completado',
                tarea: item['tarea']?.toString() ?? '',
                ms: (item['ms'] as num?)?.toInt() ?? 0,
                resumen: item['resumen']?.toString() ?? '',
              ));
            }
          }
        } catch (_) {
          // Si una traza antigua no se puede decodificar, el mensaje sigue visible.
        }
      }
      lista.add(MensajeIa(
        id: f.read<String>('id'),
        rol: f.read<String>('rol'),
        contenido: f.read<String>('contenido'),
        especialista: f.read<String>('especialista'),
        modo: f.read<String>('modo'),
        origen: f.read<String>('origen'),
        fechaUtc: f.read<String>('fecha_utc'),
        latenciaMs: f.read<int>('latencia_ms'),
        actividades: acts,
        imagenRuta: f.readNullable<String>('imagen_ruta'),
      ));
    }
    return lista;
  }

  Future<void> guardar(MensajeIa mensaje) async {
    await _asegurarTabla();
    final actsJson = mensaje.actividades.isEmpty
        ? null
        : jsonEncode([
            for (final a in mensaje.actividades)
              {
                'nombre': a.nombre,
                'estado': a.estado,
                'tarea': a.tarea,
                'ms': a.ms,
                'resumen': a.resumen,
              },
          ]);
    await datos.db.customStatement(
      'INSERT OR REPLACE INTO ia_mensajes('
      'id, organizacion_id, rol, contenido, especialista, modo, origen, '
      'fecha_utc, latencia_ms, actividades_json, imagen_ruta'
      ') VALUES (?,?,?,?,?,?,?,?,?,?,?)',
      [
        mensaje.id,
        datos.idOrganizacion,
        mensaje.rol,
        mensaje.contenido,
        mensaje.especialista,
        mensaje.modo,
        mensaje.origen,
        mensaje.fechaUtc,
        mensaje.latenciaMs,
        actsJson,
        mensaje.imagenRuta,
      ],
    );
  }

  Future<void> limpiar() async {
    await _asegurarTabla();
    await datos.db.customStatement(
      'DELETE FROM ia_mensajes WHERE organizacion_id = ?',
      [datos.idOrganizacion],
    );
  }
}
