const syncStates = <String>{
  'pendiente',
  'sincronizado',
  'conflicto',
  'solo_local',
};

String _uuidCheck(String column) =>
    "CHECK (length($column) = 36 AND substr($column, 9, 1) = '-' "
    "AND substr($column, 14, 1) = '-' AND substr($column, 19, 1) = '-' "
    "AND substr($column, 24, 1) = '-' AND "
    "lower(replace($column, '-', '')) NOT GLOB '*[^0-9a-f]*')";

const _syncColumns = '''
  estado_sincronizacion TEXT NOT NULL DEFAULT 'pendiente'
    CHECK (estado_sincronizacion IN
      ('pendiente', 'sincronizado', 'conflicto', 'solo_local')),
  fecha_actualizacion TEXT NOT NULL
    CHECK (substr(fecha_actualizacion, -1) = 'Z'
      AND julianday(fecha_actualizacion) IS NOT NULL),
  version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1)
''';

/// Hand-authored v1 DDL. These names are the requested local Spanish schema.
final schemaStatements = <String>[
  '''
  CREATE TABLE organizaciones (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    nombre TEXT NOT NULL CHECK (length(trim(nombre)) > 0),
    estado_sincronizacion TEXT NOT NULL DEFAULT 'pendiente'
      CHECK (estado_sincronizacion IN
        ('pendiente', 'sincronizado', 'conflicto', 'solo_local')),
    fecha_actualizacion TEXT NOT NULL
      CHECK (substr(fecha_actualizacion, -1) = 'Z'
        AND julianday(fecha_actualizacion) IS NOT NULL),
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1)
  )
  ''',
  '''
  CREATE TABLE usuarios (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    nombre_completo TEXT NOT NULL CHECK (length(trim(nombre_completo)) > 0),
    correo TEXT NOT NULL CHECK (length(trim(correo)) > 0),
    activo INTEGER NOT NULL DEFAULT 1 CHECK (activo IN (0, 1)),
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    UNIQUE (organizacion_id, correo),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE credenciales_locales (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    usuario_id TEXT NOT NULL,
    sal TEXT NOT NULL CHECK (length(sal) >= 16),
    hash_credencial TEXT NOT NULL CHECK (length(hash_credencial) >= 32),
    algoritmo TEXT NOT NULL CHECK (length(trim(algoritmo)) > 0),
    estado_sincronizacion TEXT NOT NULL DEFAULT 'solo_local'
      CHECK (estado_sincronizacion = 'solo_local'),
    fecha_actualizacion TEXT NOT NULL
      CHECK (substr(fecha_actualizacion, -1) = 'Z'
        AND julianday(fecha_actualizacion) IS NOT NULL),
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    UNIQUE (organizacion_id, usuario_id),
    FOREIGN KEY (organizacion_id, usuario_id)
      REFERENCES usuarios(organizacion_id, id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE miembros_organizacion (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    usuario_id TEXT NOT NULL,
    activo INTEGER NOT NULL DEFAULT 1 CHECK (activo IN (0, 1)),
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    UNIQUE (organizacion_id, usuario_id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, usuario_id)
      REFERENCES usuarios(organizacion_id, id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE roles (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    nombre TEXT NOT NULL CHECK (length(trim(nombre)) > 0),
    descripcion TEXT NOT NULL DEFAULT '',
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    UNIQUE (organizacion_id, nombre),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE permisos (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    clave TEXT NOT NULL CHECK (length(trim(clave)) > 0),
    descripcion TEXT NOT NULL DEFAULT '',
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    UNIQUE (organizacion_id, clave),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE miembros_roles (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    miembro_id TEXT NOT NULL,
    rol_id TEXT NOT NULL,
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    UNIQUE (organizacion_id, miembro_id, rol_id),
    FOREIGN KEY (organizacion_id, miembro_id)
      REFERENCES miembros_organizacion(organizacion_id, id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, rol_id)
      REFERENCES roles(organizacion_id, id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE roles_permisos (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    rol_id TEXT NOT NULL,
    permiso_id TEXT NOT NULL,
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    UNIQUE (organizacion_id, rol_id, permiso_id),
    FOREIGN KEY (organizacion_id, rol_id)
      REFERENCES roles(organizacion_id, id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, permiso_id)
      REFERENCES permisos(organizacion_id, id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE productores (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    nombre_completo TEXT NOT NULL CHECK (length(trim(nombre_completo)) > 0),
    telefono TEXT,
    comunidad TEXT NOT NULL DEFAULT '',
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE parcelas (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    productor_id TEXT NOT NULL,
    nombre TEXT NOT NULL CHECK (length(trim(nombre)) > 0),
    superficie_ha REAL NOT NULL CHECK (superficie_ha > 0),
    ubicacion TEXT NOT NULL DEFAULT '',
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, productor_id)
      REFERENCES productores(organizacion_id, id) ON DELETE RESTRICT
  )
  ''',
  '''
  CREATE TABLE lotes_cultivo (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    parcela_id TEXT NOT NULL,
    cultivo TEXT NOT NULL CHECK (length(trim(cultivo)) > 0),
    variedad TEXT NOT NULL DEFAULT '',
    fecha_siembra TEXT NOT NULL
      CHECK (substr(fecha_siembra, -1) = 'Z'
        AND julianday(fecha_siembra) IS NOT NULL),
    fecha_cosecha TEXT CHECK (
      fecha_cosecha IS NULL OR
      (substr(fecha_cosecha, -1) = 'Z'
        AND julianday(fecha_cosecha) IS NOT NULL)
    ),
    estado_cultivo TEXT NOT NULL DEFAULT 'planificado'
      CHECK (estado_cultivo IN
        ('planificado', 'activo', 'cosechado', 'archivado')),
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, parcela_id)
      REFERENCES parcelas(organizacion_id, id) ON DELETE RESTRICT,
    CHECK (fecha_cosecha IS NULL OR fecha_cosecha >= fecha_siembra)
  )
  ''',
  '''
  CREATE TABLE unidades_medida (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    nombre TEXT NOT NULL CHECK (length(trim(nombre)) > 0),
    abreviatura TEXT NOT NULL CHECK (length(trim(abreviatura)) > 0),
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    UNIQUE (organizacion_id, abreviatura),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE insumos_agricolas (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    nombre TEXT NOT NULL CHECK (length(trim(nombre)) > 0),
    categoria TEXT NOT NULL CHECK (length(trim(categoria)) > 0),
    unidad_medida_id TEXT NOT NULL,
    stock_minimo REAL NOT NULL DEFAULT 0 CHECK (stock_minimo >= 0),
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, unidad_medida_id)
      REFERENCES unidades_medida(organizacion_id, id) ON DELETE RESTRICT
  )
  ''',
  '''
  CREATE TABLE actividades_agricolas (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    parcela_id TEXT NOT NULL,
    lote_cultivo_id TEXT,
    titulo TEXT NOT NULL CHECK (length(trim(titulo)) > 0),
    descripcion TEXT NOT NULL DEFAULT '',
    fecha_programada TEXT NOT NULL
      CHECK (substr(fecha_programada, -1) = 'Z'
        AND julianday(fecha_programada) IS NOT NULL),
    estado_actividad TEXT NOT NULL DEFAULT 'pendiente'
      CHECK (estado_actividad IN
        ('pendiente', 'en_progreso', 'completada', 'cancelada')),
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, parcela_id)
      REFERENCES parcelas(organizacion_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (organizacion_id, lote_cultivo_id)
      REFERENCES lotes_cultivo(organizacion_id, id) ON DELETE RESTRICT
  )
  ''',
  '''
  CREATE TABLE insumos_actividad (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    actividad_id TEXT NOT NULL,
    insumo_id TEXT NOT NULL,
    cantidad REAL NOT NULL CHECK (cantidad > 0),
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    UNIQUE (organizacion_id, actividad_id, insumo_id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, actividad_id)
      REFERENCES actividades_agricolas(organizacion_id, id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, insumo_id)
      REFERENCES insumos_agricolas(organizacion_id, id) ON DELETE RESTRICT
  )
  ''',
  '''
  CREATE TABLE movimientos_inventario (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    insumo_id TEXT NOT NULL,
    tipo_movimiento TEXT NOT NULL
      CHECK (tipo_movimiento IN
        ('entrada', 'salida', 'ajuste_positivo', 'ajuste_negativo', 'reversion')),
    cantidad REAL NOT NULL CHECK (cantidad > 0),
    movimiento_revertido_id TEXT,
    usuario_id TEXT NOT NULL,
    motivo TEXT NOT NULL DEFAULT '',
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    UNIQUE (organizacion_id, movimiento_revertido_id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, insumo_id)
      REFERENCES insumos_agricolas(organizacion_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (organizacion_id, usuario_id)
      REFERENCES usuarios(organizacion_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (organizacion_id, movimiento_revertido_id)
      REFERENCES movimientos_inventario(organizacion_id, id) ON DELETE RESTRICT,
    CHECK (tipo_movimiento = 'reversion' OR movimiento_revertido_id IS NULL),
    CHECK (tipo_movimiento <> 'reversion' OR movimiento_revertido_id IS NOT NULL)
  )
  ''',
  '''
  CREATE TABLE eventos_auditoria (
    id TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id')},
    organizacion_id TEXT NOT NULL,
    usuario_id TEXT,
    tipo_evento TEXT NOT NULL CHECK (length(trim(tipo_evento)) > 0),
    entidad TEXT NOT NULL CHECK (length(trim(entidad)) > 0),
    entidad_id TEXT NOT NULL ${_uuidCheck('entidad_id')},
    detalles_json TEXT NOT NULL CHECK (
      json_valid(detalles_json) AND json_type(detalles_json) = 'object'
    ),
    fecha_evento TEXT NOT NULL
      CHECK (substr(fecha_evento, -1) = 'Z'
        AND julianday(fecha_evento) IS NOT NULL),
    $_syncColumns,
    UNIQUE (organizacion_id, id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, usuario_id)
      REFERENCES usuarios(organizacion_id, id) ON DELETE RESTRICT
  )
  ''',
  '''
  CREATE TABLE cola_sincronizacion (
    id_operacion TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id_operacion')},
    organizacion_id TEXT NOT NULL,
    entidad TEXT NOT NULL CHECK (entidad IN
      ('productores', 'parcelas', 'lotes_cultivo', 'insumos_agricolas',
       'actividades_agricolas', 'insumos_actividad', 'movimientos_inventario')),
    entidad_id TEXT NOT NULL ${_uuidCheck('entidad_id')},
    tipo_operacion TEXT NOT NULL
      CHECK (tipo_operacion IN ('crear', 'actualizar', 'eliminar')),
    payload_json TEXT NOT NULL CHECK (
      json_valid(payload_json) AND json_type(payload_json) = 'object'
    ),
    hash_solicitud TEXT NOT NULL
      CHECK (length(hash_solicitud) = 64
        AND hash_solicitud NOT GLOB '*[^0-9a-f]*'),
    estado TEXT NOT NULL DEFAULT 'pendiente'
      CHECK (estado IN ('pendiente', 'sincronizado', 'conflicto', 'solo_local')),
    intentos INTEGER NOT NULL DEFAULT 0 CHECK (intentos >= 0),
    version_entidad INTEGER NOT NULL CHECK (version_entidad >= 1),
    fecha_actualizacion TEXT NOT NULL
      CHECK (substr(fecha_actualizacion, -1) = 'Z'
        AND julianday(fecha_actualizacion) IS NOT NULL),
    version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),
    UNIQUE (organizacion_id, id_operacion),
    UNIQUE (organizacion_id, entidad, entidad_id, version_entidad),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE conflictos_sincronizacion (
    id_operacion TEXT PRIMARY KEY NOT NULL ${_uuidCheck('id_operacion')},
    organizacion_id TEXT NOT NULL,
    entidad TEXT NOT NULL,
    entidad_id TEXT NOT NULL ${_uuidCheck('entidad_id')},
    version_local INTEGER NOT NULL CHECK (version_local >= 1),
    version_servidor INTEGER NOT NULL CHECK (version_servidor >= 0),
    estado_resolucion TEXT NOT NULL DEFAULT 'pendiente'
      CHECK (estado_resolucion IN
        ('pendiente', 'resuelto_local', 'resuelto_servidor')),
    payload_local_json TEXT NOT NULL CHECK (
      json_valid(payload_local_json) AND json_type(payload_local_json) = 'object'
    ),
    payload_servidor_json TEXT NOT NULL CHECK (
      json_valid(payload_servidor_json)
      AND json_type(payload_servidor_json) = 'object'
    ),
    $_syncColumns,
    UNIQUE (organizacion_id, id_operacion),
    FOREIGN KEY (organizacion_id, id_operacion)
      REFERENCES cola_sincronizacion(organizacion_id, id_operacion)
      ON DELETE CASCADE
  )
  ''',
  '''
  CREATE TABLE puntos_control_sincronizacion (
    organizacion_id TEXT NOT NULL,
    cliente_id TEXT NOT NULL ${_uuidCheck('cliente_id')},
    cursor TEXT NOT NULL,
    $_syncColumns,
    PRIMARY KEY (organizacion_id, cliente_id),
    FOREIGN KEY (organizacion_id) REFERENCES organizaciones(id) ON DELETE CASCADE
  )
  ''',
  '''
  CREATE INDEX idx_productores_organizacion_nombre
    ON productores(organizacion_id, nombre_completo)
  ''',
  '''
  CREATE INDEX idx_parcelas_productor
    ON parcelas(organizacion_id, productor_id)
  ''',
  '''
  CREATE INDEX idx_lotes_parcela
    ON lotes_cultivo(organizacion_id, parcela_id)
  ''',
  '''
  CREATE INDEX idx_movimientos_insumo
    ON movimientos_inventario(organizacion_id, insumo_id)
  ''',
  '''
  CREATE INDEX idx_cola_estado_fecha
    ON cola_sincronizacion(organizacion_id, estado, fecha_actualizacion)
  ''',
];

const expectedTableNames = <String>{
  'organizaciones',
  'usuarios',
  'credenciales_locales',
  'miembros_organizacion',
  'roles',
  'permisos',
  'miembros_roles',
  'roles_permisos',
  'productores',
  'parcelas',
  'lotes_cultivo',
  'insumos_agricolas',
  'actividades_agricolas',
  'insumos_actividad',
  'movimientos_inventario',
  'unidades_medida',
  'eventos_auditoria',
  'cola_sincronizacion',
  'conflictos_sincronizacion',
  'puntos_control_sincronizacion',
};
