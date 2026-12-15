-- Los catálogos globales conservan su alcance. La pertenencia de usuarios
-- a varias organizaciones se representa mediante miembros_organizacion.
DO $$
DECLARE tabla text;
BEGIN
  FOREACH tabla IN ARRAY ARRAY['organizaciones','usuarios','credenciales_locales',
    'miembros_organizacion','roles','permisos','miembros_roles','roles_permisos',
    'unidades_medida','movimientos_inventario','eventos_auditoria','cola_sincronizacion',
    'conflictos_sincronizacion','puntos_control_sincronizacion']
  LOOP
    EXECUTE format('ALTER TABLE %I ADD COLUMN IF NOT EXISTS fecha_actualizacion timestamptz NOT NULL DEFAULT now(),
      ADD COLUMN IF NOT EXISTS estado_sincronizacion text NOT NULL DEFAULT ''sincronizado''
      CHECK (estado_sincronizacion IN (''pendiente'',''sincronizado'',''conflicto''))',tabla);
  END LOOP;
END $$;
