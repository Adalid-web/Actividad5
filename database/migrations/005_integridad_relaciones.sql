-- Integridad de inventario e índices de consulta, adaptados del checkpoint VI.
CREATE INDEX ix_miembros_usuario_activo
    ON miembros_organizacion(usuario_id, estado, organizacion_id);
CREATE INDEX ix_movimientos_org_insumo_fecha
    ON movimientos_inventario(organizacion_id, insumo_id, fecha_evento DESC, id);
CREATE OR REPLACE FUNCTION validar_reversion_inventario() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.movimiento_revertido_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM movimientos_inventario original
        WHERE original.organizacion_id = NEW.organizacion_id
            AND original.id = NEW.movimiento_revertido_id AND original.id <> NEW.id
            AND original.movimiento_revertido_id IS NULL
            AND original.insumo_id = NEW.insumo_id AND original.cantidad = NEW.cantidad
            AND ((original.tipo_movimiento IN ('entrada','ajuste_positivo')
                    AND NEW.tipo_movimiento = 'reversion_entrada')
                OR (original.tipo_movimiento IN ('salida','ajuste_negativo')
                    AND NEW.tipo_movimiento = 'reversion_salida'))
    ) THEN
        RAISE EXCEPTION 'La reversión debe compensar el movimiento original';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_reversion_inventario_validar
    BEFORE INSERT OR UPDATE ON movimientos_inventario
    FOR EACH ROW EXECUTE FUNCTION validar_reversion_inventario();
