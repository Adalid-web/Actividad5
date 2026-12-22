import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:agrosmart_ai_frontend/core/database/agro_persistence.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
      OperatingSystem.windows,
      () => DynamicLibrary.open('winsqlite3.dll'),
    );
  }

  test('la auditoría no permite alterar ni reemplazar registros', () async {
    final db = await createInMemoryTestDatabase(seed: true);
    addTearDown(db.close);
    await InventoryDao(db).registrarMovimiento(
      organizationId: SyntheticSeedIds.organization,
      insumoId: SyntheticSeedIds.input,
      tipoMovimiento: 'entrada',
      cantidad: 5,
      usuarioId: SyntheticSeedIds.user,
    );
    await expectLater(
      db.customStatement("UPDATE eventos_auditoria SET tipo_evento='otro'"),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement('DELETE FROM eventos_auditoria'),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement(
        'INSERT OR REPLACE INTO eventos_auditoria SELECT * FROM eventos_auditoria',
      ),
      throwsA(anything),
    );
    expect(await db.customSelect('SELECT * FROM eventos_auditoria').get(),
        hasLength(1));
  });

  test('actividades no se vinculan a lotes de otra parcela', () async {
    final db = await createInMemoryTestDatabase(seed: true);
    addTearDown(db.close);
    final otraParcela = newUuidV4();
    await db.customStatement(
      'INSERT INTO parcelas (id, organizacion_id, productor_id, nombre, superficie_ha, fecha_actualizacion) VALUES (?,?,?,?,?,?)',
      [
        otraParcela,
        SyntheticSeedIds.organization,
        SyntheticSeedIds.producer,
        'Otra',
        1,
        utcNowIso()
      ],
    );
    await expectLater(
      db.customStatement(
        'UPDATE actividades_agricolas SET parcela_id = ? WHERE id = ?',
        [otraParcela, SyntheticSeedIds.activity],
      ),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement(
        'UPDATE lotes_cultivo SET parcela_id = ? WHERE id = ?',
        [otraParcela, SyntheticSeedIds.crop],
      ),
      throwsA(anything),
    );
  });

  test('una reversión no puede alterar la cantidad original', () async {
    final db = await createInMemoryTestDatabase(seed: true);
    addTearDown(db.close);
    final inventory = InventoryDao(db);
    final id = await inventory.registrarMovimiento(
      organizationId: SyntheticSeedIds.organization,
      insumoId: SyntheticSeedIds.input,
      tipoMovimiento: 'entrada',
      cantidad: 5,
      usuarioId: SyntheticSeedIds.user,
    );
    final reversal = await inventory.revertirMovimiento(
      organizationId: SyntheticSeedIds.organization,
      movimientoId: id,
      usuarioId: SyntheticSeedIds.user,
    );
    await expectLater(
      db.customStatement(
        'UPDATE movimientos_inventario SET cantidad=3 WHERE id=?',
        [reversal],
      ),
      throwsA(anything),
    );
    expect(
        await inventory.saldo(
            SyntheticSeedIds.organization, SyntheticSeedIds.input),
        0);
  });
}
