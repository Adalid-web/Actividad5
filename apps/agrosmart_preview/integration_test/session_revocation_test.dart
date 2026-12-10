import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/passwords.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';

const _user = 'qa_session_revocation';
const _old = 'Synthetic old password 123!';
const _new = 'Synthetic new password 456!';
const _third = 'Synthetic third password 789!';

Future<void> _fixture(Future<void> Function(LocalAuth, IdentityDatabase, String, String) body) async {
  final dir = await Directory.systemTemp.createTemp('agro-session-revocation-');
  final db = IdentityDatabase(File('${dir.path}/identity.db'), randomProbeKey());
  final auth = LocalAuth(db);
  try {
    await auth.register(username: _user, displayName: 'QA user', password: _old, workspace: 'QA farm');
    await auth.login(_user, _old);
    final user = auth.session!.userId;
    final farm = (await auth.workspaces()).single.id;
    await body(auth, db, user, farm);
  } finally {
    await auth.close();
    await dir.delete(recursive: true);
  }
}

Future<void> _rotate(IdentityDatabase db, String user) async {
  final verifier = await Passwords.hash(_new);
  await db.customStatement('UPDATE local_credentials SET password_verifier=? WHERE user_id=?', [verifier, user]);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Credential rotation revokes workspace list and cannot revive observed stale session', (tester) async {
    await _fixture((auth, db, user, farm) async {
      final original = (await db.customSelect('SELECT password_verifier FROM local_credentials').getSingle()).read<String>('password_verifier');
      await _rotate(db, user);
      await expectLater(auth.workspaces(), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      await db.customStatement('UPDATE local_credentials SET password_verifier=? WHERE user_id=?', [original, user]);
      await expectLater(auth.workspaceAccess(farm), throwsA(isA<AuthDenied>()));
      expect(auth.recordUserActivity(), isFalse);
      await auth.login(_user, _old);
      expect((await auth.workspaces()).single.id, farm);
    });
  });
  testWidgets('Credential rotation rejects direct protected read and fresh login succeeds', (tester) async {
    await _fixture((auth, db, user, farm) async {
      await _rotate(db, user);
      await expectLater(auth.workspaceAccess(farm), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      await auth.login(_user, _new);
      expect((await auth.workspaceAccess(farm)).name, 'QA farm');
    });
  });
  testWidgets('Disabled account and removed credential invalidate the session', (tester) async {
    await _fixture((auth, db, user, farm) async {
      await db.customStatement('UPDATE users SET disabled=1 WHERE id=?', [user]);
      await expectLater(auth.workspaces(), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      await db.customStatement('UPDATE users SET disabled=0 WHERE id=?', [user]);
      await auth.login(_user, _old);
      await db.customStatement('DELETE FROM local_credentials WHERE user_id=?', [user]);
      await expectLater(auth.workspaceAccess(farm), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
    });
  });
  testWidgets('Sensitive operations reject stale sessions even with the new password', (tester) async {
    await _fixture((auth, db, user, farm) async {
      await _rotate(db, user);
      await expectLater(auth.changePassword(_new, _third), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      await auth.login(_user, _new);
      await db.customStatement('UPDATE local_credentials SET password_verifier=? WHERE user_id=?', [await Passwords.hash(_third), user]);
      await expectLater(auth.closeForCheckpoint(_third), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      expect((await db.customSelect("SELECT count(*) AS n FROM audit_events WHERE event_code IN ('local.account.password_changed','local.identity.checkpoint_requested')").getSingle()).read<int>('n'), 0);
      await auth.login(_user, _third);
      expect((await auth.workspaces()).single.id, farm);
    });
  });
  testWidgets('Foreground poll revokes a rotated credential without a protected read', (tester) async {
    await _fixture((auth, db, user, farm) async {
      await auth.revalidateVisibleSession();
      expect(auth.session, isNotNull);
      await _rotate(db, user);
      await auth.revalidateVisibleSession();
      expect(auth.session, isNull);
      expect(auth.recordUserActivity(), isFalse);
    });
  });
  testWidgets('Foreground poll revokes a disabled account', (tester) async {
    await _fixture((auth, db, user, farm) async {
      await db.customStatement('UPDATE users SET disabled=1 WHERE id=?', [user]);
      await auth.revalidateVisibleSession();
      expect(auth.session, isNull);
    });
  });
  testWidgets('A foreground poll cannot revive logout or interrupt a new login', (tester) async {
    await _fixture((auth, db, user, farm) async {
      final pending = auth.revalidateVisibleSession();
      auth.logout();
      final login = auth.login(_user, _old);
      await pending;
      await login;
      expect(auth.session!.userId, user);
      expect((await auth.workspaces()).single.id, farm);
    });
  });
  testWidgets('Unrelated account rotation does not revoke the current account', (tester) async {
    await _fixture((auth, db, user, farm) async {
      auth.logout();
      await auth.register(username: 'qa_other_revocation', displayName: 'Other QA', password: _old, workspace: 'Other farm');
      await auth.login(_user, _old);
      final other = (await db.customSelect("SELECT id FROM users WHERE login_name='qa_other_revocation'").getSingle()).read<String>('id');
      expect(other, isNot(user));
      await _rotate(db, other);
      await auth.revalidateVisibleSession();
      expect((await auth.workspaceAccess(farm)).name, 'QA farm');
      expect(auth.session!.userId, user);
    });
  });
}
