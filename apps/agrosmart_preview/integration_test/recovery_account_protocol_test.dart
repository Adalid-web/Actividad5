import 'dart:io';

import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/recovery_account_protocol.dart';
import 'package:agrosmart_preview/auth/recovery_code.dart';
import 'package:agrosmart_preview/auth/recovery_consumption.dart';
import 'package:agrosmart_preview/phase1/encrypted_probe_database.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

const oldPassword = 'Synthetic recovery old 123!';
const newPassword = 'Synthetic recovery new 456!';
const otherPassword = 'Synthetic recovery other 789!';

// Separate encrypted file, never the active identity. This implementation
// deliberately does not claim rollback resistance and is compiled for QA only.
class _Registry implements RecoveryRegistry {
  final sqlite.Database db;
  _Registry(this.db);

  @override
  Future<RecoveryEnrollment?> read(String accountId) async {
    final rows = db.select('SELECT * FROM registry WHERE account_id=?', [accountId]);
    if (rows.isEmpty) return null;
    final r = rows.single;
    return RecoveryEnrollment(RecoveryBinding(accountId: accountId,
      credentialRevision: r['revision'] as String,
      enrollmentId: r['enrollment'] as String,
      verifier: r['verifier'] as String), r['tag'] as String, r['issued_at_ms'] as int);
  }

  @override
  Future<bool> replace(RecoveryEnrollment? previous, RecoveryEnrollment next) async {
    final b = next.binding;
    if (previous == null) {
      db.execute('INSERT INTO registry VALUES(?,?,?,?,?,?,0) ON CONFLICT(account_id) DO NOTHING',
        [b.accountId, b.credentialRevision, b.enrollmentId, b.verifier, next.credentialTag, next.issuedAtMs]);
    } else {
      db.execute('UPDATE registry SET revision=?,enrollment=?,verifier=?,tag=?,issued_at_ms=?,spent=0 WHERE account_id=? AND enrollment=?',
        [b.credentialRevision, b.enrollmentId, b.verifier, next.credentialTag, next.issuedAtMs,
         b.accountId, previous.binding.enrollmentId]);
    }
    return db.select('SELECT changes() AS n').single['n'] == 1;
  }

  @override
  Future<bool> consume(RecoveryBinding expected) async {
    db.execute('UPDATE registry SET spent=1 WHERE account_id=? AND revision=? AND enrollment=? AND verifier=? AND spent=0',
      [expected.accountId, expected.credentialRevision, expected.enrollmentId, expected.verifier]);
    return db.select('SELECT changes() AS n').single['n'] == 1;
  }
}

class _Fixture {
  final IdentityDatabase db;
  final LocalAuth auth;
  final _Registry registry;
  final RecoveryAccountProtocol protocol;
  _Fixture(this.db, this.auth, this.registry) :
    protocol = RecoveryAccountProtocol.forTesting(db, auth, registry);

  Future<RecoveryCodeIssue> enroll() async {
    await auth.login('qa_recover_a', oldPassword);
    final issue = await protocol.enroll(oldPassword);
    auth.logout();
    return issue;
  }

  Future<int> auditCount() async => (await db.customSelect(
    "SELECT count(*) AS n FROM audit_events WHERE event_code='local.account.password_recovered'",
  ).getSingle()).read<int>('n');
}

Future<void> _fixture(Future<void> Function(_Fixture) body) async {
  final dir = await Directory.systemTemp.createTemp('agro-recovery-account-qa-');
  final db = IdentityDatabase(File('${dir.path}/identity.db'), randomProbeKey());
  final auth = LocalAuth(db);
  final raw = sqlite.sqlite3.open('${dir.path}/anchor.db');
  try {
    configureCipher(raw, randomProbeKey());
    raw.execute('PRAGMA journal_mode=DELETE');
    raw.execute('PRAGMA synchronous=FULL');
    raw.execute('CREATE TABLE registry(account_id TEXT PRIMARY KEY,revision TEXT NOT NULL,enrollment TEXT UNIQUE NOT NULL,verifier TEXT NOT NULL,tag TEXT NOT NULL,issued_at_ms INTEGER NOT NULL,spent INTEGER NOT NULL CHECK(spent IN(0,1))) STRICT');
    await auth.register(username: 'qa_recover_a', displayName: 'QA A', password: oldPassword, workspace: 'Farm A');
    await auth.register(username: 'qa_recover_b', displayName: 'QA B', password: otherPassword, workspace: 'Farm B');
    await body(_Fixture(db, auth, _Registry(raw)));
  } finally {
    raw.close();
    await auth.close();
    await dir.delete(recursive: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Recovery enrollment, reset, no auto-login, audit and isolation', (tester) async {
    await _fixture((f) async {
      final issued = await f.enroll();
      await f.protocol.reset('qa_recover_a', issued.code, newPassword);
      expect(f.auth.session, isNull);
      expect(await f.auditCount(), 1);
      await expectLater(f.auth.login('qa_recover_a', oldPassword), throwsA(isA<AuthDenied>()));
      await f.auth.login('qa_recover_a', newPassword);
      expect((await f.auth.workspaces()).single.name, 'Farm A');
      f.auth.logout();
      await f.auth.login('qa_recover_b', otherPassword);
      expect((await f.auth.workspaces()).single.name, 'Farm B');
      expect((await f.auth.workspaceAccess((await f.auth.workspaces()).single.id)).events!
        .any((event) => event.code == 'local.account.password_recovered'), isFalse);
    });
  });
  testWidgets('Enrollment requires active session and correct current password', (tester) async {
    await _fixture((f) async {
      await expectLater(f.protocol.enroll(oldPassword), throwsA(isA<AuthDenied>()));
      await f.auth.login('qa_recover_a', oldPassword);
      await expectLater(f.protocol.enroll(otherPassword), throwsA(isA<AuthDenied>()));
      expect(f.registry.db.select('SELECT count(*) AS n FROM registry').single['n'], 0);
    });
  });
  testWidgets('Rotation invalidates old code; wrong account and short password denied', (tester) async {
    await _fixture((f) async {
      final old = await f.enroll();
      final current = await f.enroll();
      await expectLater(f.protocol.reset('qa_recover_a', old.code, newPassword), throwsA(isA<AuthDenied>()));
      await expectLater(f.protocol.reset('qa_recover_b', current.code, newPassword), throwsA(isA<AuthDenied>()));
      await expectLater(f.protocol.reset('qa_recover_a', current.code, 'short'), throwsA(isA<AuthDenied>()));
      expect(f.registry.db.select('SELECT spent FROM registry').single['spent'], 0);
      await f.protocol.reset('qa_recover_a', current.code, newPassword);
      expect(await f.auditCount(), 1);
    });
  });
  testWidgets('Password changed after enrollment invalidates the code', (tester) async {
    await _fixture((f) async {
      final issued = await f.enroll();
      await f.auth.login('qa_recover_a', oldPassword);
      await f.auth.changePassword(oldPassword, newPassword);
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, otherPassword), throwsA(isA<AuthDenied>()));
      expect(await f.auditCount(), 0);
      expect(f.registry.db.select('SELECT spent FROM registry').single['spent'], 0);
    });
  });
  testWidgets('Audit failure rolls back password but never consumption', (tester) async {
    await _fixture((f) async {
      final issued = await f.enroll();
      await f.db.customStatement("CREATE TRIGGER qa_recovery_fail BEFORE INSERT ON audit_events WHEN NEW.event_code='local.account.password_recovered' BEGIN SELECT RAISE(ABORT,'QA'); END");
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, newPassword), throwsA(anything));
      expect(f.registry.db.select('SELECT spent FROM registry').single['spent'], 1);
      expect(await f.auditCount(), 0);
      await f.auth.login('qa_recover_a', oldPassword);
      f.auth.logout();
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, newPassword), throwsA(isA<AuthDenied>()));
    });
  });
  testWidgets('Disabled account and persistent rate limit deny reset', (tester) async {
    await _fixture((f) async {
      final issued = await f.enroll();
      await f.db.customStatement("UPDATE users SET disabled=1 WHERE login_name='qa_recover_a'");
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, newPassword), throwsA(isA<AuthDenied>()));
      await f.db.customStatement("UPDATE users SET disabled=0 WHERE login_name='qa_recover_a'");
      await f.db.customStatement('UPDATE local_auth_guard SET failures=5,blocked_until_ms=? WHERE id=1',
        [DateTime.now().millisecondsSinceEpoch + 60000]);
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, newPassword), throwsA(isA<AuthDelayed>()));
      expect(f.registry.db.select('SELECT spent FROM registry').single['spent'], 0);
    });
  });
  testWidgets('Expired or future-dated enrollment denied before consumption', (tester) async {
    await _fixture((f) async {
      final issued = await f.enroll();
      final now = DateTime.now().millisecondsSinceEpoch;
      f.registry.db.execute('UPDATE registry SET issued_at_ms=?', [now - const Duration(days: 31).inMilliseconds]);
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, newPassword), throwsA(isA<AuthDenied>()));
      f.registry.db.execute('UPDATE registry SET issued_at_ms=?', [now + 60000]);
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, newPassword), throwsA(isA<AuthDenied>()));
      expect(f.registry.db.select('SELECT spent FROM registry').single['spent'], 0);
    });
  });
  testWidgets('Restoring only old identity credential cannot revive consumed code', (tester) async {
    await _fixture((f) async {
      final issued = await f.enroll();
      final old = (await f.db.customSelect("SELECT password_verifier FROM local_credentials c JOIN users u ON u.id=c.user_id WHERE u.login_name='qa_recover_a'").getSingle()).read<String>('password_verifier');
      await f.protocol.reset('qa_recover_a', issued.code, newPassword);
      // Synthetic rollback of a credential row, not a device rollback claim.
      await f.db.customStatement("UPDATE local_credentials SET password_verifier=? WHERE user_id=(SELECT id FROM users WHERE login_name='qa_recover_a')", [old]);
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, otherPassword), throwsA(isA<AuthDenied>()));
      expect(await f.auditCount(), 1);
    });
  });
  testWidgets('Issuance and revocation audited without storing code', (tester) async {
    await _fixture((f) async {
      final issued = await f.enroll();
      await f.auth.login('qa_recover_a', oldPassword);
      await f.protocol.revoke(oldPassword);
      f.auth.logout();
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, newPassword), throwsA(isA<AuthDenied>()));
      final rows = await f.db.customSelect("SELECT event_code FROM audit_events WHERE event_code IN ('local.account.recovery_code_issued','local.account.recovery_code_revoked') ORDER BY event_code").get();
      expect(rows.map((row) => row.read<String>('event_code')).toList(),
        ['local.account.recovery_code_issued', 'local.account.recovery_code_revoked']);
      expect(f.registry.db.select('SELECT spent FROM registry').single['spent'], 1);
      expect(f.registry.db.select('SELECT verifier FROM registry').single['verifier'], isNot(issued.code));
    });
  });
  testWidgets('Revocation requires current password and only affects own account', (tester) async {
    await _fixture((f) async {
      final issued = await f.enroll();
      await expectLater(f.protocol.revoke(oldPassword), throwsA(isA<AuthDenied>()));
      await f.auth.login('qa_recover_b', otherPassword);
      await expectLater(f.protocol.revoke(otherPassword), throwsA(isA<AuthDenied>()));
      f.auth.logout();
      await f.auth.login('qa_recover_a', oldPassword);
      await expectLater(f.protocol.revoke(otherPassword), throwsA(isA<AuthDenied>()));
      expect(f.registry.db.select('SELECT spent FROM registry').single['spent'], 0);
      f.auth.logout();
      await f.protocol.reset('qa_recover_a', issued.code, newPassword);
      expect(await f.auditCount(), 1);
    });
  });
  testWidgets('Failed issuance audit never discloses a usable code', (tester) async {
    await _fixture((f) async {
      await f.auth.login('qa_recover_a', oldPassword);
      await f.db.customStatement("CREATE TRIGGER qa_issue_fail BEFORE INSERT ON audit_events WHEN NEW.event_code='local.account.recovery_code_issued' BEGIN SELECT RAISE(ABORT,'QA'); END");
      await expectLater(f.protocol.enroll(oldPassword), throwsA(anything));
      expect(f.registry.db.select('SELECT spent FROM registry').single['spent'], 1);
    });
  });
  testWidgets('Failed revocation audit cannot reactivate the code', (tester) async {
    await _fixture((f) async {
      final issued = await f.enroll();
      await f.auth.login('qa_recover_a', oldPassword);
      await f.db.customStatement("CREATE TRIGGER qa_revoke_fail BEFORE INSERT ON audit_events WHEN NEW.event_code='local.account.recovery_code_revoked' BEGIN SELECT RAISE(ABORT,'QA'); END");
      await expectLater(f.protocol.revoke(oldPassword), throwsA(anything));
      f.auth.logout();
      expect(f.registry.db.select('SELECT spent FROM registry').single['spent'], 1);
      await expectLater(f.protocol.reset('qa_recover_a', issued.code, newPassword), throwsA(isA<AuthDenied>()));
    });
  });
}
