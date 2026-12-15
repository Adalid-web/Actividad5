CREATE TABLE organizaciones (
    id uuid PRIMARY KEY,
    nombre text NOT NULL CHECK (length(trim(nombre)) BETWEEN 1 AND 160),
    creada_en timestamptz NOT NULL DEFAULT now(),
    cursor_sincronizacion bigint NOT NULL DEFAULT 0 CHECK (cursor_sincronizacion >= 0)
);

CREATE TABLE usuarios (
    id uuid PRIMARY KEY,
    nombre_completo text NOT NULL CHECK (length(trim(nombre_completo)) BETWEEN 1 AND 160),
    correo text NOT NULL UNIQUE,
    activo boolean NOT NULL DEFAULT true,
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    fecha_actualizacion timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE credenciales_locales (
    usuario_id uuid PRIMARY KEY REFERENCES usuarios(id) ON DELETE CASCADE,
    hash_contrasena bytea NOT NULL CHECK (octet_length(hash_contrasena) >= 32),
    sal bytea NOT NULL CHECK (octet_length(sal) >= 16),
    parametros_kdf jsonb NOT NULL CHECK (jsonb_typeof(parametros_kdf) = 'object')
);

CREATE TABLE miembros_organizacion (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    usuario_id uuid NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
    estado text NOT NULL DEFAULT 'activo' CHECK (estado IN ('activo','suspendido','revocado')),
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id),
    UNIQUE (organizacion_id, usuario_id),
    UNIQUE (organizacion_id, id, usuario_id)
);

CREATE TABLE roles (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    codigo text NOT NULL CHECK (codigo ~ '^[a-z][a-z0-9_.-]{1,63}$'),
    nombre text NOT NULL CHECK (length(trim(nombre)) BETWEEN 1 AND 100),
    descripcion text,
    PRIMARY KEY (organizacion_id, id),
    UNIQUE (organizacion_id, codigo)
);

CREATE TABLE permisos (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    codigo text NOT NULL CHECK (codigo ~ '^[a-z][a-z0-9_.-]{1,95}$'),
    nombre text NOT NULL CHECK (length(trim(nombre)) BETWEEN 1 AND 120),
    PRIMARY KEY (organizacion_id, id),
    UNIQUE (organizacion_id, codigo)
);

CREATE TABLE miembros_roles (
    organizacion_id uuid NOT NULL,
    miembro_id uuid NOT NULL,
    rol_id uuid NOT NULL,
    PRIMARY KEY (organizacion_id, miembro_id, rol_id),
    FOREIGN KEY (organizacion_id, miembro_id) REFERENCES miembros_organizacion(organizacion_id, id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, rol_id) REFERENCES roles(organizacion_id, id) ON DELETE RESTRICT
);

CREATE TABLE roles_permisos (
    organizacion_id uuid NOT NULL,
    rol_id uuid NOT NULL,
    permiso_id uuid NOT NULL,
    PRIMARY KEY (organizacion_id, rol_id, permiso_id),
    FOREIGN KEY (organizacion_id, rol_id) REFERENCES roles(organizacion_id, id) ON DELETE CASCADE,
    FOREIGN KEY (organizacion_id, permiso_id) REFERENCES permisos(organizacion_id, id) ON DELETE CASCADE
);

CREATE TABLE unidades_medida (
    id uuid PRIMARY KEY,
    nombre text NOT NULL UNIQUE CHECK (length(trim(nombre)) BETWEEN 1 AND 80),
    abreviatura text NOT NULL UNIQUE CHECK (length(trim(abreviatura)) BETWEEN 1 AND 16)
);

CREATE TABLE productores (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    nombre_completo text NOT NULL CHECK (length(trim(nombre_completo)) BETWEEN 1 AND 160),
    telefono text,
    comunidad text,
    estado_sincronizacion text NOT NULL DEFAULT 'pendiente' CHECK (estado_sincronizacion IN ('pendiente','sincronizado','conflicto')),
    fecha_actualizacion timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    eliminado boolean NOT NULL DEFAULT false,
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id)
);

CREATE TABLE parcelas (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    productor_id uuid NOT NULL,
    nombre text NOT NULL CHECK (length(trim(nombre)) BETWEEN 1 AND 120),
    superficie_ha numeric(14,4) NOT NULL CHECK (superficie_ha > 0),
    ubicacion text,
    estado_sincronizacion text NOT NULL DEFAULT 'pendiente' CHECK (estado_sincronizacion IN ('pendiente','sincronizado','conflicto')),
    fecha_actualizacion timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    eliminado boolean NOT NULL DEFAULT false,
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id),
    FOREIGN KEY (organizacion_id, productor_id) REFERENCES productores(organizacion_id, id) ON DELETE RESTRICT
);

CREATE TABLE lotes_cultivo (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    parcela_id uuid NOT NULL,
    cultivo text NOT NULL CHECK (length(trim(cultivo)) BETWEEN 1 AND 100),
    variedad text,
    fecha_siembra date NOT NULL,
    fecha_cosecha date,
    estado_cultivo text NOT NULL CHECK (estado_cultivo IN ('planificado','activo','cosechado','archivado')),
    estado_sincronizacion text NOT NULL DEFAULT 'pendiente' CHECK (estado_sincronizacion IN ('pendiente','sincronizado','conflicto')),
    fecha_actualizacion timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    eliminado boolean NOT NULL DEFAULT false,
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id),
    UNIQUE (organizacion_id, id, parcela_id),
    FOREIGN KEY (organizacion_id, parcela_id) REFERENCES parcelas(organizacion_id, id) ON DELETE RESTRICT,
    CHECK (fecha_cosecha IS NULL OR fecha_cosecha >= fecha_siembra)
);

CREATE TABLE insumos_agricolas (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    nombre text NOT NULL CHECK (length(trim(nombre)) BETWEEN 1 AND 140),
    categoria text NOT NULL CHECK (length(trim(categoria)) BETWEEN 1 AND 100),
    unidad_medida_id uuid NOT NULL REFERENCES unidades_medida(id) ON DELETE RESTRICT,
    stock_minimo numeric(16,3) NOT NULL DEFAULT 0 CHECK (stock_minimo >= 0),
    stock_actual numeric(16,3) NOT NULL DEFAULT 0 CHECK (stock_actual >= 0),
    estado_sincronizacion text NOT NULL DEFAULT 'pendiente' CHECK (estado_sincronizacion IN ('pendiente','sincronizado','conflicto')),
    fecha_actualizacion timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    eliminado boolean NOT NULL DEFAULT false,
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id)
);

CREATE TABLE actividades_agricolas (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    parcela_id uuid NOT NULL,
    lote_cultivo_id uuid,
    titulo text NOT NULL CHECK (length(trim(titulo)) BETWEEN 1 AND 160),
    descripcion text,
    fecha_programada timestamptz NOT NULL,
    estado_actividad text NOT NULL CHECK (estado_actividad IN ('pendiente','en_progreso','completada','cancelada')),
    estado_sincronizacion text NOT NULL DEFAULT 'pendiente' CHECK (estado_sincronizacion IN ('pendiente','sincronizado','conflicto')),
    fecha_actualizacion timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    eliminado boolean NOT NULL DEFAULT false,
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id),
    FOREIGN KEY (organizacion_id, parcela_id) REFERENCES parcelas(organizacion_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (organizacion_id, lote_cultivo_id, parcela_id) REFERENCES lotes_cultivo(organizacion_id, id, parcela_id) ON DELETE RESTRICT
);

CREATE TABLE insumos_actividad (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    actividad_id uuid NOT NULL,
    insumo_id uuid NOT NULL,
    cantidad numeric(16,3) NOT NULL CHECK (cantidad > 0),
    estado_sincronizacion text NOT NULL DEFAULT 'pendiente' CHECK (estado_sincronizacion IN ('pendiente','sincronizado','conflicto')),
    fecha_actualizacion timestamptz NOT NULL DEFAULT now(),
    version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    eliminado boolean NOT NULL DEFAULT false,
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id),
    UNIQUE (organizacion_id, actividad_id, insumo_id),
    FOREIGN KEY (organizacion_id, actividad_id) REFERENCES actividades_agricolas(organizacion_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (organizacion_id, insumo_id) REFERENCES insumos_agricolas(organizacion_id, id) ON DELETE RESTRICT
);

CREATE TABLE movimientos_inventario (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    insumo_id uuid NOT NULL,
    tipo_movimiento text NOT NULL CHECK (tipo_movimiento IN ('entrada','salida','ajuste_positivo','ajuste_negativo','reversion_entrada','reversion_salida')),
    cantidad numeric(16,3) NOT NULL CHECK (cantidad > 0),
    movimiento_revertido_id uuid,
    usuario_id uuid NOT NULL,
    motivo text,
    fecha_evento timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id),
    FOREIGN KEY (organizacion_id, insumo_id) REFERENCES insumos_agricolas(organizacion_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (organizacion_id, usuario_id) REFERENCES miembros_organizacion(organizacion_id, usuario_id) ON DELETE RESTRICT,
    FOREIGN KEY (organizacion_id, movimiento_revertido_id) REFERENCES movimientos_inventario(organizacion_id, id) ON DELETE RESTRICT,
    CHECK ((tipo_movimiento IN ('reversion_entrada','reversion_salida')) = (movimiento_revertido_id IS NOT NULL))
);
CREATE UNIQUE INDEX ux_movimiento_una_reversion
    ON movimientos_inventario(organizacion_id, movimiento_revertido_id)
    WHERE movimiento_revertido_id IS NOT NULL;

CREATE TABLE eventos_auditoria (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id uuid NOT NULL,
    usuario_id uuid NOT NULL,
    tipo_evento text NOT NULL CHECK (length(trim(tipo_evento)) BETWEEN 1 AND 100),
    entidad text NOT NULL CHECK (length(trim(entidad)) BETWEEN 1 AND 80),
    entidad_id uuid,
    detalles_json jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(detalles_json) = 'object'),
    fecha_evento timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id),
    FOREIGN KEY (organizacion_id, usuario_id) REFERENCES miembros_organizacion(organizacion_id, usuario_id) ON DELETE RESTRICT
);
CREATE INDEX ix_eventos_auditoria_org_fecha ON eventos_auditoria(organizacion_id, fecha_evento DESC, id);

CREATE TABLE cola_sincronizacion (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    id_operacion uuid NOT NULL,
    usuario_id uuid NOT NULL,
    cliente_id uuid,
    entidad text NOT NULL CHECK (length(trim(entidad)) BETWEEN 1 AND 80),
    entidad_id uuid NOT NULL,
    tipo_operacion text NOT NULL CHECK (tipo_operacion IN ('crear','actualizar','eliminar')),
    payload_json jsonb NOT NULL CHECK (jsonb_typeof(payload_json) = 'object'),
    hash_solicitud bytea NOT NULL CHECK (octet_length(hash_solicitud) = 32),
    estado text NOT NULL CHECK (estado IN ('aplicada','conflicto')),
    intentos integer NOT NULL DEFAULT 1 CHECK (intentos > 0),
    cursor bigint NOT NULL CHECK (cursor > 0),
    version_resultado bigint,
    resultado_json jsonb NOT NULL CHECK (jsonb_typeof(resultado_json) = 'object'),
    fecha_evento timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id_operacion),
    UNIQUE (organizacion_id, cursor),
    FOREIGN KEY (organizacion_id, usuario_id) REFERENCES miembros_organizacion(organizacion_id, usuario_id) ON DELETE RESTRICT
);
CREATE INDEX ix_cola_sincronizacion_pull ON cola_sincronizacion(organizacion_id, cursor);

CREATE TABLE conflictos_sincronizacion (
    organizacion_id uuid NOT NULL,
    id_operacion uuid NOT NULL,
    entidad text NOT NULL,
    entidad_id uuid NOT NULL,
    version_local bigint NOT NULL,
    version_servidor bigint NOT NULL,
    estado_resolucion text NOT NULL DEFAULT 'pendiente' CHECK (estado_resolucion IN ('pendiente','resuelto_local','resuelto_servidor')),
    payload_local_json jsonb NOT NULL CHECK (jsonb_typeof(payload_local_json) = 'object'),
    payload_servidor_json jsonb NOT NULL CHECK (jsonb_typeof(payload_servidor_json) = 'object'),
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, id_operacion),
    FOREIGN KEY (organizacion_id, id_operacion) REFERENCES cola_sincronizacion(organizacion_id, id_operacion) ON DELETE RESTRICT
);

CREATE TABLE puntos_control_sincronizacion (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id) ON DELETE RESTRICT,
    cliente_id uuid NOT NULL,
    cursor bigint NOT NULL DEFAULT 0 CHECK (cursor >= 0),
    fecha_actualizacion timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacion_id, cliente_id)
);

CREATE INDEX ix_productores_org_pagina ON productores(organizacion_id, id) WHERE NOT eliminado;
CREATE INDEX ix_parcelas_org_productor ON parcelas(organizacion_id, productor_id, id) WHERE NOT eliminado;
CREATE INDEX ix_lotes_org_parcela ON lotes_cultivo(organizacion_id, parcela_id, id) WHERE NOT eliminado;
CREATE INDEX ix_actividades_org_fecha ON actividades_agricolas(organizacion_id, fecha_programada, id) WHERE NOT eliminado;
CREATE INDEX ix_insumos_org_nombre ON insumos_agricolas(organizacion_id, nombre) WHERE NOT eliminado;

CREATE FUNCTION impedir_mutacion_auditoria() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'eventos_auditoria es de solo inserción';
END;
$$;
CREATE TRIGGER trg_eventos_auditoria_sin_update
    BEFORE UPDATE OR DELETE ON eventos_auditoria
    FOR EACH ROW EXECUTE FUNCTION impedir_mutacion_auditoria();
