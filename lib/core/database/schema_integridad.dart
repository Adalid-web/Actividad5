/// Integridad de relaciones y auditoría local, adaptada del checkpoint VI.
const integridadStatements = <String>[
  '''
  CREATE INDEX idx_miembros_usuario_activo
    ON miembros_organizacion(usuario_id, activo, organizacion_id)
  ''',
  '''
  CREATE INDEX idx_actividades_organizacion_fecha
    ON actividades_agricolas(organizacion_id, eliminado, fecha_programada, id)
  ''',
  '''
  CREATE INDEX idx_actividades_lote
    ON actividades_agricolas(organizacion_id, lote_cultivo_id, parcela_id)
  ''',
  '''
  CREATE INDEX idx_auditoria_organizacion_fecha
    ON eventos_auditoria(organizacion_id, fecha_evento DESC, id)
  ''',
  '''
  CREATE TRIGGER trg_auditoria_no_actualizar
  BEFORE UPDATE ON eventos_auditoria
  BEGIN SELECT RAISE(ABORT, 'La auditoría es de solo inserción'); END
  ''',
  '''
  CREATE TRIGGER trg_auditoria_no_eliminar
  BEFORE DELETE ON eventos_auditoria
  BEGIN SELECT RAISE(ABORT, 'La auditoría es de solo inserción'); END
  ''',
  '''
  CREATE TRIGGER trg_auditoria_no_reemplazar
  BEFORE INSERT ON eventos_auditoria
  WHEN EXISTS (SELECT 1 FROM eventos_auditoria WHERE id = NEW.id)
  BEGIN SELECT RAISE(ABORT, 'La auditoría es de solo inserción'); END
  ''',
  '''
  CREATE TRIGGER trg_actividad_lote_insertar
  BEFORE INSERT ON actividades_agricolas
  WHEN NEW.lote_cultivo_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM lotes_cultivo WHERE id = NEW.lote_cultivo_id
      AND organizacion_id = NEW.organizacion_id AND parcela_id = NEW.parcela_id
  )
  BEGIN SELECT RAISE(ABORT, 'El lote no corresponde a la parcela'); END
  ''',
  '''
  CREATE TRIGGER trg_actividad_lote_actualizar
  BEFORE UPDATE OF lote_cultivo_id, parcela_id, organizacion_id ON actividades_agricolas
  WHEN NEW.lote_cultivo_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM lotes_cultivo WHERE id = NEW.lote_cultivo_id
      AND organizacion_id = NEW.organizacion_id AND parcela_id = NEW.parcela_id
  )
  BEGIN SELECT RAISE(ABORT, 'El lote no corresponde a la parcela'); END
  ''',
  '''
  CREATE TRIGGER trg_lote_parcela_actualizar
  BEFORE UPDATE OF parcela_id, organizacion_id, id ON lotes_cultivo
  WHEN EXISTS (
    SELECT 1 FROM actividades_agricolas a
      WHERE a.organizacion_id = OLD.organizacion_id AND a.lote_cultivo_id = OLD.id
        AND (a.parcela_id <> NEW.parcela_id OR a.organizacion_id <> NEW.organizacion_id
          OR a.lote_cultivo_id <> NEW.id)
  )
  BEGIN SELECT RAISE(ABORT, 'El lote tiene actividades en la parcela anterior'); END
  ''',
  '''
  CREATE TRIGGER trg_reversion_insertar
  BEFORE INSERT ON movimientos_inventario
  WHEN NEW.tipo_movimiento = 'reversion' AND NOT EXISTS (
    SELECT 1 FROM movimientos_inventario original
      WHERE original.organizacion_id = NEW.organizacion_id
        AND original.id = NEW.movimiento_revertido_id AND original.id <> NEW.id
        AND original.tipo_movimiento <> 'reversion'
        AND original.insumo_id = NEW.insumo_id AND original.cantidad = NEW.cantidad
  )
  BEGIN SELECT RAISE(ABORT, 'La reversión debe compensar el movimiento original'); END
  ''',
  '''
  CREATE TRIGGER trg_reversion_actualizar
  BEFORE UPDATE OF tipo_movimiento, movimiento_revertido_id, insumo_id, cantidad, organizacion_id, id
    ON movimientos_inventario
  WHEN NEW.tipo_movimiento = 'reversion' AND NOT EXISTS (
    SELECT 1 FROM movimientos_inventario original
      WHERE original.organizacion_id = NEW.organizacion_id
        AND original.id = NEW.movimiento_revertido_id AND original.id <> NEW.id
        AND original.tipo_movimiento <> 'reversion'
        AND original.insumo_id = NEW.insumo_id AND original.cantidad = NEW.cantidad
  )
  BEGIN SELECT RAISE(ABORT, 'La reversión debe compensar el movimiento original'); END
  ''',
];
