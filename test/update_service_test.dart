import 'dart:io';

import 'package:agrosmart_ai_frontend/core/update/update_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('verifica tamaño, SHA-256 y comparación de versiones', () async {
    final temporal = await Directory.systemTemp.createTemp('actualizacion_qa');
    addTearDown(() => temporal.delete(recursive: true));
    final archivo = File('${temporal.path}/app.apk');
    await archivo.writeAsBytes([1, 2, 3]);
    final version = VersionAgro.fromJson({
      'version_name': '1.2.0',
      'version_code': 2,
      'min_supported_code': 1,
      'apk_sha256': sha256.convert([1, 2, 3]).toString(),
      'apk_size': 3,
      'release_notes': 'QA',
      'mandatory': false,
      'url': 'https://example.com/apk'
    });
    expect(version.esNueva(1), isTrue);
    expect(version.esNueva(2), isFalse);
    expect(version.exigeActualizar(0), isTrue);
    expect(await UpdateService.verificar(archivo, version), isTrue);
    await archivo.writeAsBytes([1, 2, 4]);
    expect(await UpdateService.verificar(archivo, version), isFalse);
  });
}
