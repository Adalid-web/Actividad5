import 'package:agrosmart_ai_frontend/core/backend/agro_backend.dart';
import 'package:agrosmart_ai_frontend/core/database/agro_persistence.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';
import 'dart:io';
import 'dart:ffi';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
        OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  }
  test('política de contraseña respeta máximo bcrypt en bytes', () {
    expect(FortalezaClave.valida('corta'), isFalse);
    expect(FortalezaClave.valida('Fuerte123!abcd'), isTrue);
    expect(FortalezaClave.valida('a' * 73), isFalse);
    expect(FortalezaClave.valida('á' * 50), isFalse);
    expect(FortalezaClave.puntuacion('Fuerte123!abcd'), 4);
  });

  test('cinco intentos bloquean durante quince minutos y éxito reinicia',
      () async {
    final db = await createInMemoryTestDatabase();
    addTearDown(db.close);
    var ahora = DateTime.utc(2026, 12, 1);
    final bloqueo = BloqueoLocal(db, reloj: () => ahora);
    await bloqueo.preparar();
    for (var i = 0; i < 4; i++) {
      await bloqueo.fallo('Cuenta');
      expect(await bloqueo.activo('cuenta'), isFalse);
    }
    await bloqueo.fallo('CUENTA');
    expect(await bloqueo.activo('cuenta'), isTrue);
    ahora = ahora.add(const Duration(minutes: 15));
    expect(await bloqueo.activo('cuenta'), isFalse);
    await bloqueo.fallo('cuenta', bloqueadoServidor: true);
    expect(await bloqueo.activo('cuenta'), isTrue);
    await bloqueo.reiniciar('cuenta');
    expect(await bloqueo.activo('cuenta'), isFalse);
  });
}
