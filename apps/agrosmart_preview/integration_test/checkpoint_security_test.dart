import 'dart:io';

import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/identity_snapshots.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _password = 'Synthetic checkpoint password 123!';
const _other = 'Synthetic checkpoint other 456!';
const _event = 'local.identity.checkpoint_requested';

Future<void> _seed(LocalAuth auth) async {
  await auth.register(username: 'qa_checkpoint_a', displayName: 'QA A',
      password: _password, workspace: 'Farm A');
  await auth.register(username: 'qa_checkpoint_b', displayName: 'QA B',
      password: _other, workspace: 'Farm B');
}

Future<int> _events(IdentityDatabase db) async => (await db.customSelect(
    "SELECT count(*) AS n FROM audit_events WHERE event_code='local.identity.checkpoint_requested'").getSingle()).read<int>('n');

Future<void> _fixture(Future<void> Function(LocalAuth, IdentityDatabase) body) async {
  final dir = await Directory.systemTemp.createTemp('agro-checkpoint-auth-');
  final db = IdentityDatabase(File('${dir.path}/identity.db'), randomProbeKey());
  final auth = LocalAuth(db);
  try {
    await _seed(auth);
    await body(auth, db);
  } finally {
    await auth.close();
    await dir.delete(recursive: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Checkpoint: current password authorizes an isolated encrypted copy', (tester) async {
    final dir = await Directory.systemTemp.createTemp('agro-checkpoint-success-');
    final file = File('${dir.path}/identity.db');
    final key = randomProbeKey();
    LocalAuth? cleanup;
    try {
      final auth = LocalAuth(IdentityDatabase(file, key));
      cleanup = auth;
      await _seed(auth);
      await auth.login('qa_checkpoint_a', _password);
      await auth.closeForCheckpoint(_password);
      cleanup = null;
      expect(auth.session, isNull);
      expect(await IdentitySnapshots.verifyClosed(file, key),5);
      final backup = await IdentitySnapshots.checkpoint(file, Directory('${dir.path}/copies'), key);
      expect(await IdentitySnapshots.verifyClosed(backup, key),5);
      // Open a separate restored copy, never replace the active identity.
      final restored = File('${dir.path}/restored.db');
      await IdentitySnapshots.restoreToNewFile(backup, restored, key);
      final db = IdentityDatabase(restored, key);
      final reopened = LocalAuth(db);
      cleanup = reopened;
      await reopened.login('qa_checkpoint_a', _password);
      final a = await reopened.workspaceAccess((await reopened.workspaces()).single.id);
      expect(a.events!.where((event) => event.code == _event).length, 1);
      reopened.logout();
      await reopened.login('qa_checkpoint_b', _other);
      final b = await reopened.workspaceAccess((await reopened.workspaces()).single.id);
      expect(b.name, 'Farm B');
      expect(b.events!.any((event) => event.code == _event), isFalse);
      expect(await _events(db), 1);
    } finally {
      final auth = cleanup;
      if (auth != null) await auth.close();
      await dir.delete(recursive: true);
    }
  });
  testWidgets('Checkpoint: signed-out, wrong password, revoked membership and rate-limit rejected', (tester) async {
    await _fixture((auth, db) async {
      await expectLater(auth.closeForCheckpoint(_password), throwsA(isA<AuthDenied>()));
      await auth.login('qa_checkpoint_a', _password);
      await expectLater(auth.closeForCheckpoint(_other), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      expect((await db.customSelect('SELECT failures FROM local_auth_guard WHERE id=1').getSingle()).read<int>('failures'), 1);
      await auth.login('qa_checkpoint_a', _password);
      final id = auth.session!.userId;
      await db.customStatement("UPDATE organization_members SET status='revoked' WHERE user_id=?", [id]);
      await expectLater(auth.closeForCheckpoint(_password), throwsA(isA<AuthDenied>()));
      expect(auth.session, isNull);
      await auth.login('qa_checkpoint_a', _password);
      await db.customStatement('UPDATE local_account_guard SET failures=5,blocked_until_ms=? WHERE user_id=?',
          [DateTime.now().millisecondsSinceEpoch + 600000, id]);
      await expectLater(auth.closeForCheckpoint(_password), throwsA(isA<AuthDelayed>()));
      expect(auth.session, isNull);
      expect(await _events(db), 0);
    });
  });
  testWidgets('Checkpoint: logout cancels pending verification and audit failure denies the request', (tester) async {
    await _fixture((auth, db) async {
      await auth.login('qa_checkpoint_a', _password);
      final pending = auth.closeForCheckpoint(_password);
      final rejected = expectLater(pending, throwsA(isA<AuthDenied>()));
      auth.logout();
      await rejected;
      expect(await _events(db), 0);
      await auth.login('qa_checkpoint_a', _password);
      await db.customStatement("CREATE TRIGGER qa_reject_checkpoint BEFORE INSERT ON audit_events WHEN NEW.event_code='local.identity.checkpoint_requested' BEGIN SELECT RAISE(ABORT,'QA rollback'); END");
      await expectLater(auth.closeForCheckpoint(_password), throwsA(anything));
      expect(auth.session, isNull);
      expect(await _events(db), 0);
      await auth.login('qa_checkpoint_a', _password);
      expect((await auth.workspaces()).single.name, 'Farm A');
    });
  });
}
