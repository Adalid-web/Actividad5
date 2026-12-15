import 'package:drift/drift.dart';

import 'database.dart';
import 'database_ids.dart';
import 'database_values.dart';
import 'dto_mapper.dart';
import 'sync_dao.dart';

final class InventoryDao {
  InventoryDao(this.database) : _sync = SyncDao(database);

  final AgroDatabase database;
  final SyncDao _sync;

  Future<String> registrarMovimiento({
    required String organizationId,
    required String insumoId,
    required String tipoMovimiento,
    required double cantidad,
    required String usuarioId,
    String motivo = '',
  }) async {
    _validateQuantity(cantidad);
    if (!const {
      'entrada',
      'salida',
      'ajuste_positivo',
      'ajuste_negativo',
    }.contains(tipoMovimiento)) {
      throw ArgumentError.value(tipoMovimiento, 'tipoMovimiento');
    }
    final now = utcNowIso();
    return database.transaction(() async {
      final balance = await _balance(organizationId, insumoId);
      if (balance + _delta(tipoMovimiento, cantidad) < -1e-9) {
        throw StateError('Stock insuficiente para registrar el movimiento');
      }
      return _insertMovement(
        organizationId: organizationId,
        insumoId: insumoId,
        type: tipoMovimiento,
        quantity: cantidad,
        userId: usuarioId,
        reason: motivo,
        now: now,
      );
    });
  }

  Future<String> revertirMovimiento({
    required String organizationId,
    required String movimientoId,
    required String usuarioId,
    String motivo = 'Reversión local',
  }) async {
    final now = utcNowIso();
    return database.transaction(() async {
      final original = await database.customSelect(
        '''
        SELECT * FROM movimientos_inventario
        WHERE organizacion_id = ? AND id = ?
        ''',
        variables: [
          Variable<String>(organizationId),
          Variable<String>(movimientoId),
        ],
      ).getSingle();
      final originalType = original.read<String>('tipo_movimiento');
      if (originalType == 'reversion') {
        throw StateError('No se puede revertir una reversión');
      }
      final alreadyReversed = await database.customSelect(
        '''
        SELECT id FROM movimientos_inventario
        WHERE organizacion_id = ? AND movimiento_revertido_id = ?
        ''',
        variables: [
          Variable<String>(organizationId),
          Variable<String>(movimientoId),
        ],
      ).get();
      if (alreadyReversed.isNotEmpty) {
        throw StateError('El movimiento ya fue revertido');
      }
      final quantity = original.read<double>('cantidad');
      final delta = -_delta(originalType, quantity);
      final balance = await _balance(
        organizationId,
        original.read<String>('insumo_id'),
      );
      if (balance + delta < -1e-9) {
        throw StateError('La reversión dejaría el inventario en negativo');
      }
      return _insertMovement(
        organizationId: organizationId,
        insumoId: original.read<String>('insumo_id'),
        type: 'reversion',
        quantity: quantity,
        reversalId: movimientoId,
        userId: usuarioId,
        reason: motivo,
        now: now,
      );
    });
  }

  Future<double> saldo(String organizationId, String insumoId) =>
      _balance(organizationId, insumoId);

  Future<String> _insertMovement({
    required String organizationId,
    required String insumoId,
    required String type,
    required double quantity,
    required String userId,
    required String reason,
    required String now,
    String? reversalId,
  }) async {
    final id = newUuidV4();
    await database.customStatement(
      '''
      INSERT INTO movimientos_inventario (
        id, organizacion_id, insumo_id, tipo_movimiento, cantidad,
        movimiento_revertido_id, usuario_id, motivo,
        estado_sincronizacion, fecha_actualizacion, version
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pendiente', ?, 1)
      ''',
      [
        id,
        organizationId,
        insumoId,
        type,
        quantity,
        reversalId,
        userId,
        reason,
        now,
      ],
    );
    final row = await database.customSelect(
      'SELECT * FROM movimientos_inventario WHERE organizacion_id = ? AND id = ?',
      variables: [
        Variable<String>(organizationId),
        Variable<String>(id),
      ],
    ).getSingle();
    await _sync.enqueue(
      organizationId: organizationId,
      entity: 'movimientos_inventario',
      entityId: id,
      operation: 'crear',
      entityVersion: 1,
      payload: ApiDtoMapper.toApiDto('movimientos_inventario', row.data),
      updatedAt: now,
    );
    await appendLocalAudit(
      database,
      organizationId: organizationId,
      userId: userId,
      eventType: type == 'reversion'
          ? 'movimiento_revertido_local'
          : 'movimiento_inventario_local',
      entity: 'movimientos_inventario',
      entityId: id,
      details: {
        'entidadId': id,
        'insumoId': insumoId,
        'tipoMovimiento': type,
      },
      updatedAt: now,
    );
    return id;
  }

  Future<double> _balance(String organizationId, String insumoId) async {
    final rows = await database.customSelect(
      '''
      SELECT actual.tipo_movimiento, actual.cantidad,
             original.tipo_movimiento AS tipo_original,
             original.cantidad AS cantidad_original
      FROM movimientos_inventario AS actual
      LEFT JOIN movimientos_inventario AS original
        ON original.organizacion_id = actual.organizacion_id
       AND original.id = actual.movimiento_revertido_id
      WHERE actual.organizacion_id = ? AND actual.insumo_id = ?
      ''',
      variables: [
        Variable<String>(organizationId),
        Variable<String>(insumoId),
      ],
    ).get();
    var total = 0.0;
    for (final row in rows) {
      final type = row.read<String>('tipo_movimiento');
      if (type == 'reversion') {
        final originalType = row.readNullable<String>('tipo_original');
        final originalQuantity = row.readNullable<double>('cantidad_original');
        if (originalType == null || originalQuantity == null) {
          throw StateError('Movimiento de reversión sin origen');
        }
        total -= _delta(originalType, originalQuantity);
      } else {
        total += _delta(type, row.read<double>('cantidad'));
      }
    }
    return total;
  }

  static double _delta(String type, double quantity) => switch (type) {
        'entrada' || 'ajuste_positivo' => quantity,
        'salida' || 'ajuste_negativo' => -quantity,
        _ => throw ArgumentError.value(type, 'type'),
      };

  static void _validateQuantity(double quantity) {
    if (!quantity.isFinite || quantity <= 0) {
      throw ArgumentError.value(quantity, 'cantidad');
    }
  }
}

final class InventoryRepository {
  const InventoryRepository(this.dao);

  final InventoryDao dao;

  Future<String> registrarMovimiento({
    required String organizationId,
    required String insumoId,
    required String tipoMovimiento,
    required double cantidad,
    required String usuarioId,
    String motivo = '',
  }) =>
      dao.registrarMovimiento(
        organizationId: organizationId,
        insumoId: insumoId,
        tipoMovimiento: tipoMovimiento,
        cantidad: cantidad,
        usuarioId: usuarioId,
        motivo: motivo,
      );

  Future<String> revertirMovimiento({
    required String organizationId,
    required String movimientoId,
    required String usuarioId,
    String motivo = 'Reversión local',
  }) =>
      dao.revertirMovimiento(
        organizationId: organizationId,
        movimientoId: movimientoId,
        usuarioId: usuarioId,
        motivo: motivo,
      );
}
