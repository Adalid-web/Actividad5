import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/passwords.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';

const _user = 'qa_login_consistency';
const _old = 'Synthetic old password 123!';
const _replacement = 'Synthetic replacement password 456!';

Future<void> _fixture(Future<void> Function(LocalAuth, IdentityDatabase) body) async {
  final dir = await Directory.systemTemp.createTemp('agro-login-consistency-');
  final db = IdentityDatabase(File('${dir.path}/identity.db'), randomProbeKey());
  final auth = LocalAuth(db);
  try {
    await auth.register(username: _user, displayName: 'Synthetic QA',
        password: _old, workspace: 'Synthetic farm');
    await body(auth, db);
  } finally {
    await auth.close();
    await dir.delete(recursive: true);
  }
}

Future<int> _failures(IdentityDatabase db) async => (await db.customSelect(
    'SELECT failures FROM local_auth_guard WHERE id=1').getSingle()).read<int>('failures');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Login rejects verifier replaced during attempt reservation', (tester) async {
    await _fixture((auth, db) async {
      final replacement = await Passwords.hash(_replacement);
      // Synthetic-only trigger deterministically rotates the credential after
      // login reads the old verifier, before Argon2id completes.
      await db.customStatement('CREATE TABLE qa_replacement(verifier TEXT NOT NULL) STRICT');
      await db.customStatement('INSERT INTO qa_replacement VALUES(?)', [replacement]);
      await db.customStatement("""CREATE TRIGGER qa_rotate AFTER UPDATE OF failures ON local_account_guard
        WHEN NEW.failures > OLD.failures BEGIN
        UPDATE local_credentials SET password_verifier=(SELECT verifier FROM qa_replacement)
        WHERE user_id=NEW.user_id; END""");
      await expectLater(auth.login(_user, _old), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      expect(await _failures(db), 1);
      await db.customStatement('DROP TRIGGER qa_rotate');
      await expectLater(auth.login(_user, _old), throwsA(isA<AuthDenied>()));
      await auth.login(_user, _replacement);
      expect((await auth.workspaces()).single.name, 'Synthetic farm');
      expect(await _failures(db), 0);
    });
  });
  testWidgets('Login rolls back guard reset when account becomes disabled at decision', (tester) async {
    await _fixture((auth, db) async {
      // A deterministic fault inside the final write transaction. It must
      // abort the authorization decision and roll back the guard resets.
      await db.customStatement("""CREATE TRIGGER qa_disable AFTER UPDATE OF failures ON local_auth_guard
        WHEN NEW.failures=0 AND OLD.failures>0 BEGIN
        UPDATE users SET disabled=1 WHERE login_name='qa_login_consistency'; END""");
      await expectLater(auth.login(_user, _old), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      expect(await _failures(db), 1);
      expect((await db.customSelect('SELECT failures FROM local_account_guard').getSingle()).read<int>('failures'), 1);
      expect((await db.customSelect('SELECT disabled FROM users').getSingle()).read<int>('disabled'), 0);
      await db.customStatement('DROP TRIGGER qa_disable');
      await auth.login(_user, _old);
      expect(auth.session, isNotNull);
      expect(await _failures(db), 0);
    });
  });
}
