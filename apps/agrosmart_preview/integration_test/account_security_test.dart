import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';

const _old = 'Synthetic old password 123!';
const _new = 'Synthetic new password 456!';
const _other = 'Synthetic other password 789!';

Future<void> _fixture(Future<void> Function(LocalAuth, IdentityDatabase) body) async {
  final dir = await Directory.systemTemp.createTemp('agro-account-qa-');
  final db = IdentityDatabase(File('${dir.path}/identity.db'), randomProbeKey());
  final auth = LocalAuth(db);
  try {
    await auth.register(username: 'qa_change_a', displayName: 'QA A', password: _old, workspace: 'Farm A');
    await auth.register(username: 'qa_change_b', displayName: 'QA B', password: _other, workspace: 'Farm B');
    await body(auth, db);
  } finally {
    await auth.close();
    await dir.delete(recursive: true);
  }
}

Future<int> _eventCount(IdentityDatabase db) async => (await db.customSelect(
    "SELECT count(*) AS n FROM audit_events WHERE event_code='local.account.password_changed'").getSingle()).read<int>('n');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Change password: fresh verification, audit, logout and account isolation', (tester) async {
    await _fixture((auth, db) async {
      await auth.login('qa_change_a', _old);
      final farm = (await auth.workspaces()).single;
      await auth.changePassword(_old, _new);
      expect(auth.session, isNull);
      expect(await _eventCount(db), 1);
      await expectLater(auth.login('qa_change_a', _old), throwsA(isA<AuthDenied>()));
      await auth.login('qa_change_a', _new);
      expect((await auth.workspaces()).single.id, farm.id);
      expect((await auth.workspaceAccess(farm.id)).events!.any((event) => event.code == 'local.account.password_changed'), isTrue);
      auth.logout();
      await auth.login('qa_change_b', _other);
      expect((await auth.workspaces()).single.name, 'Farm B');
      expect((await auth.workspaceAccess((await auth.workspaces()).single.id)).events!.any((event) => event.code == 'local.account.password_changed'), isFalse);
    });
  });
  testWidgets('Change password: no session, incorrect current password and invalid replacement denied', (tester) async {
    await _fixture((auth, db) async {
      await expectLater(auth.changePassword(_old, _new), throwsA(isA<AuthDenied>()));
      await auth.login('qa_change_a', _old);
      await expectLater(auth.changePassword('Incorrect password', _new), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      expect((await db.customSelect('SELECT failures FROM local_auth_guard WHERE id=1').getSingle()).read<int>('failures'), 1);
      await auth.login('qa_change_a', _old);
      await expectLater(auth.changePassword(_old, 'short'), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      await auth.login('qa_change_a', _old);
      await expectLater(auth.changePassword(_old, _old), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      expect(await _eventCount(db), 0);
      await auth.login('qa_change_a', _old);
    });
  });
  testWidgets('Change password: logout cancels in-flight verification', (tester) async {
    await _fixture((auth, db) async {
      await auth.login('qa_change_a', _old);
      final pending = auth.changePassword(_old, _new);
      final rejected = expectLater(pending, throwsA(isA<AuthDenied>()));
      auth.logout();
      await rejected;
      expect(auth.session, isNull);
      expect(await _eventCount(db), 0);
      await auth.login('qa_change_a', _old);
    });
  });
  testWidgets('Change password: transactional rollback when audit write fails', (tester) async {
    await _fixture((auth, db) async {
      await auth.login('qa_change_a', _old);
      await db.customStatement("CREATE TRIGGER qa_reject_change BEFORE INSERT ON audit_events WHEN NEW.event_code='local.account.password_changed' BEGIN SELECT RAISE(ABORT,'QA rollback'); END");
      await expectLater(auth.changePassword(_old, _new), throwsA(anything));
      expect(auth.session, isNull);
      expect(await _eventCount(db), 0);
      await auth.login('qa_change_a', _old);
      auth.logout();
      await expectLater(auth.login('qa_change_a', _new), throwsA(isA<AuthDenied>()));
    });
  });
  testWidgets('Change password: disabled account and rate-limited account denied', (tester) async {
    await _fixture((auth, db) async {
      await auth.login('qa_change_a', _old);
      final id = auth.session!.userId;
      await db.customStatement('UPDATE users SET disabled=1 WHERE id=?', [id]);
      await expectLater(auth.changePassword(_old, _new), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      await db.customStatement('UPDATE users SET disabled=0 WHERE id=?', [id]);
      await auth.login('qa_change_a', _old);
      await db.customStatement('UPDATE local_account_guard SET failures=5,blocked_until_ms=? WHERE user_id=?',
          [DateTime.now().millisecondsSinceEpoch + 600000, id]);
      await expectLater(auth.changePassword(_old, _new), throwsA(isA<AuthDelayed>()));
      expect(auth.session, isNull);
      expect(await _eventCount(db), 0);
    });
  });
}
