import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/phase1/encrypted_probe_database.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Encrypted identity migration, authentication and scoped reads', (tester) async {
    // Unique synthetic file; never touches the application identity file or keys.
    final dir = await Directory.systemTemp.createTemp('agro-auth-test-');
    final file = File('${dir.path}/auth.db');
    final key = randomProbeKey();
    const password = 'Example only password 123';
    LocalAuth? auth;
    try {
      final v1 = EncryptedProbeDatabase(file, key);
      try {
        await v1.customStatement("INSERT INTO organizations VALUES('11111111-1111-4111-8111-111111111111','Preserved','local','2026-12-04')");
      } finally { await v1.close(); }
      final db = IdentityDatabase(file, key);
      auth = LocalAuth(db);
      expect((await db.customSelect('PRAGMA user_version').getSingle()).data.values.single,5);
      expect((await db.customSelect("SELECT name FROM organizations WHERE name='Preserved'").getSingle()).read<String>('name'),'Preserved');
      await auth.register(username:'demo_a',displayName:'Example A',password:password,workspace:'Farm A');
      await auth.register(username:'demo_b',displayName:'Example B',password:password,workspace:'Farm B');
      await expectLater(auth.register(username:'DEMO_A',displayName:'Duplicate',password:password,workspace:'Duplicate'),throwsA(isA<AuthDenied>()));
      await expectLater(auth.login('demo_a','wrong password'),throwsA(isA<AuthDenied>()));
      expect(auth.session,isNull);
      await auth.login('demo_a',password);
      final a = (await auth.workspaces()).single;
      expect(a.name,'Farm A');
      expect(await auth.producerCount(a.id),0);
      auth.logout();
      await expectLater(auth.producerCount(a.id),throwsA(isA<AuthDenied>()));
      await auth.login('demo_b',password);
      expect((await auth.workspaces()).single.name,'Farm B');
      await expectLater(auth.producerCount(a.id),throwsA(isA<AuthDenied>()));
      auth.logout();
      for (var i=0;i<5;i++) {
        await expectLater(auth.login('demo_a','wrong password'),throwsA(isA<AuthDenied>()));
      }
      await expectLater(auth.login('demo_a',password),throwsA(isA<AuthDelayed>()));
      await auth.close(); auth = null;
      auth = LocalAuth(IdentityDatabase(file,key));
      await expectLater(auth.login('demo_a',password),throwsA(isA<AuthDelayed>()));
      // Force expiration only in the isolated fixture so no wall-clock wait is needed.
      await auth.close(); auth = null;
      final reopened = IdentityDatabase(file,key);
      auth = LocalAuth(reopened);
      await reopened.customStatement('UPDATE local_auth_guard SET blocked_until_ms=0');
      await reopened.customStatement('UPDATE local_account_guard SET blocked_until_ms=0');
      await auth.login('demo_a',password);
      expect((await auth.workspaces()).single.id,a.id);
      await reopened.customStatement("UPDATE organization_members SET status='revoked' WHERE organization_id=?",[a.id]);
      await expectLater(auth.producerCount(a.id),throwsA(isA<AuthDenied>()));
    } finally {
      if (auth != null) await auth.close();
      await dir.delete(recursive:true);
    }
  });
}
