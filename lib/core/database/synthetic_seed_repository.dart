import 'database.dart';
import 'database_ids.dart';


final class SyntheticSeedRepository {
  const SyntheticSeedRepository(this.database);

  final AgroDatabase database;

  Future<void> seedIfEmpty() async {
    const now = '2026-12-01T12:00:00.000Z';
    await database.transaction(() async {
      Future<void> insert(String table, List<String> columns, List<Object?> values) =>
          database.customStatement(
            'INSERT OR IGNORE INTO $table (${columns.join(', ')}) '
            'VALUES (${List.filled(columns.length, '?').join(', ')})',
            values,
          );

      Future<void> tenant(
        String table,
        String id,
        List<String> columns,
        List<Object?> values,
      ) =>
          insert(
            table,
            [
              'id',
              'organizacion_id',
              ...columns,
              'estado_sincronizacion',
              'fecha_actualizacion',
              'version',
            ],
            [
              id,
              SyntheticSeedIds.organization,
              ...values,
              'solo_local',
              now,
              1,
            ],
          );

      await insert(
        'organizaciones',
        [
          'id',
          'nombre',
          'estado_sincronizacion',
          'fecha_actualizacion',
          'version',
        ],
        [
          SyntheticSeedIds.organization,
          'Cooperativa de demostración',
          'solo_local',
          now,
          1,
        ],
      );
      await tenant('usuarios', SyntheticSeedIds.user,
          ['nombre_completo', 'correo', 'activo'],
          ['María Fernanda', 'demo@ejemplo.invalid', 1]);
      await tenant('miembros_organizacion', SyntheticSeedIds.member,
          ['usuario_id', 'activo'], [SyntheticSeedIds.user, 1]);

      await tenant('roles', SyntheticSeedIds.roleAdmin, ['nombre', 'descripcion'],
          ['Administradora', 'Rol sintético local']);
      await tenant('roles', SyntheticSeedIds.roleProducer,
          ['nombre', 'descripcion'], ['productor_demo', 'Rol sintético local']);
      await tenant('permisos', SyntheticSeedIds.permissionRead,
          ['clave', 'descripcion'], ['agricultura.leer', 'Lectura local']);
      await tenant('permisos', SyntheticSeedIds.permissionWrite,
          ['clave', 'descripcion'], ['agricultura.escribir', 'Escritura local']);
      await tenant('miembros_roles', SyntheticSeedIds.memberRole,
          ['miembro_id', 'rol_id'],
          [SyntheticSeedIds.member, SyntheticSeedIds.roleAdmin]);
      await tenant('roles_permisos', SyntheticSeedIds.rolePermissionRead,
          ['rol_id', 'permiso_id'],
          [SyntheticSeedIds.roleAdmin, SyntheticSeedIds.permissionRead]);
      await tenant('roles_permisos', SyntheticSeedIds.rolePermissionWrite,
          ['rol_id', 'permiso_id'],
          [SyntheticSeedIds.roleAdmin, SyntheticSeedIds.permissionWrite]);

      await tenant('unidades_medida', SyntheticSeedIds.unitKilogram,
          ['nombre', 'abreviatura'], ['Kilogramo', 'kg']);
      await tenant('unidades_medida', SyntheticSeedIds.unitLiter,
          ['nombre', 'abreviatura'], ['Litro', 'l']);
      await tenant('productores', SyntheticSeedIds.producer,
          ['nombre_completo', 'telefono', 'comunidad'],
          ['Productor Sintético', null, 'Comunidad de prueba']);
      await tenant('parcelas', SyntheticSeedIds.plot,
          ['productor_id', 'nombre', 'superficie_ha', 'ubicacion'],
          [
            SyntheticSeedIds.producer,
            'Parcela de demostración',
            1.25,
            'Ubicación ficticia',
          ]);
      await tenant('lotes_cultivo', SyntheticSeedIds.crop,
          [
            'parcela_id',
            'cultivo',
            'variedad',
            'fecha_siembra',
            'fecha_cosecha',
            'estado_cultivo',
          ],
          [
            SyntheticSeedIds.plot,
            'Maíz',
            'Variedad sintética',
            '2026-10-01T00:00:00.000Z',
            null,
            'activo',
          ]);
      await tenant('insumos_agricolas', SyntheticSeedIds.input,
          ['nombre', 'categoria', 'unidad_medida_id', 'stock_minimo'],
          ['Fertilizante de prueba', 'fertilizante', SyntheticSeedIds.unitKilogram, 2.0]);
      await tenant('actividades_agricolas', SyntheticSeedIds.activity,
          [
            'parcela_id',
            'lote_cultivo_id',
            'titulo',
            'descripcion',
            'fecha_programada',
            'estado_actividad',
          ],
          [
            SyntheticSeedIds.plot,
            SyntheticSeedIds.crop,
            'Riego de prueba',
            'Actividad sintética',
            now,
            'pendiente',
          ]);
      await tenant('insumos_actividad', SyntheticSeedIds.activityInput,
          ['actividad_id', 'insumo_id', 'cantidad'],
          [SyntheticSeedIds.activity, SyntheticSeedIds.input, 0.5]);
    });
  }
}
