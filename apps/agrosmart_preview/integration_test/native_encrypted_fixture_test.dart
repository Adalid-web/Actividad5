import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/phase1/persistence_probe.dart';

void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Native v14 synthetic encrypted storage and closed snapshot',(tester)async{
    expect(PersistenceProbe.nativeQaAvailable,isTrue,reason:'Only the isolated non-Android model registry QA build');
    final result=await verifyNativeEncryptedFixture();
    expect(result['schema'],14);expect(result['cipherProbeChecks'],10);
    expect(result['integrity'],isTrue);expect(result['snapshot'],isTrue);
    expect(result['fts5'],isA<bool>()); // capability, not mandatory for BM25
    debugPrint('NATIVE_ENCRYPTED_FIXTURE_PASS schema=14');
  },skip:!PersistenceProbe.nativeQaAvailable);
}
