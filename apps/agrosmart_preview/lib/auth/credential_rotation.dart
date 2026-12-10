// QA-only durable commit intent. Production identity schema remains v5.
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'identity_database.dart';
import 'lab_credential_anchor.dart';
import 'local_auth.dart' show AuthDenied;
import 'passwords.dart';
import 'qa_rotation_schema.dart';
import '../build_capabilities.dart';

const rotationChanged = 'local.account.password_changed';
const rotationRecovered = 'local.account.password_recovered';
const _table = 'qa_credential_rotation';

// Authenticated metadata only; never stores or transmits a recovery code.
class RecoveryRotationProof {
  final String enrollment, payload, mac;
  const RecoveryRotationProof(this.enrollment, this.payload, this.mac);
}

class CredentialRotation {
  final IdentityDatabase db;
  CredentialRotation(this.db);
  static final _busy = Expando<bool>();
  Future<T> _exclusive<T>(Future<T> Function() action) async {
    if (_busy[db] == true) throw const AuthDenied();
    _busy[db] = true;
    try {
      return await action();
    } finally {
      _busy[db] = false;
    }
  }

  Future<void> _schema() async {
    if (!credentialEnabled) throw const AuthDenied();
    final row = await db
        .customSelect(
          "SELECT sql FROM sqlite_master WHERE type='table' AND name='$_table'",
        )
        .getSingle();
    if (row.read<String>('sql') != qaRotationDdl) throw const AuthDenied();
  }

  Future<QueryRow?> _intent(String id) async {
    final rows = await db
        .customSelect(
          'SELECT * FROM $_table WHERE user_id=?',
          variables: [Variable<String>(id)],
        )
        .get();
    return rows.isEmpty ? null : rows.single;
  }

  Future<String?> _current(String id) async {
    final rows = await db
        .customSelect(
          "SELECT c.password_verifier FROM local_credentials c JOIN users u ON u.id=c.user_id WHERE u.id=? AND u.identity_kind='local' AND u.disabled=0",
          variables: [Variable<String>(id)],
        )
        .get();
    return rows.length == 1
        ? rows.single.read<String>('password_verifier')
        : null;
  }

  Future<bool> _native(
    String method,
    QueryRow row, {
    RecoveryRotationProof? proof,
  }) => LabCredentialAnchor.transition(
    method,
    row.read<String>('user_id'),
    row.read<String>('previous'),
    row.read<String>('replacement'),
    row.read<String>('operation'),
    row.read<String>('event'),
    payload: proof?.payload,
    mac: proof?.mac,
  );

  // Write the intent durably BEFORE native preparation. An unprepared row
  // grants nothing and can be superseded only while the current key is valid.
  Future<void> prepare(
    String id,
    String previous,
    String replacement,
    String event, {
    required bool Function() authorized,
    RecoveryRotationProof? proof,
    void Function()? beforeNativePrepareForTesting,
  }) => _exclusive(() async {
    if ((event == rotationRecovered) != (proof != null)) {
      throw const AuthDenied();
    }
    await _schema();
    await db.transaction(() async {
      if (!authorized() ||
          await _current(id) != previous ||
          !await LabCredentialAnchor.check(id, previous) ||
          !authorized()) {
        throw const AuthDenied();
      }
      await db.customStatement('DELETE FROM $_table WHERE user_id=?', [id]);
      await db.customStatement('INSERT INTO $_table VALUES(?,?,?,?,?)', [
        id,
        previous,
        replacement,
        proof?.enrollment ?? newId(),
        event,
      ]);
      if (!authorized()) throw const AuthDenied();
    });
    beforeNativePrepareForTesting?.call();
    final row = await _intent(id);
    if (row == null ||
        row.read<String>('previous') != previous ||
        row.read<String>('replacement') != replacement ||
        row.read<String>('event') != event ||
        !authorized() ||
        !await _native('credentialPrepare', row, proof: proof)) {
      throw const AuthDenied();
    }
    // From this point onward old access remains blocked, even on cancellation.
  });

  // Resume only when the submitted NEW password verifies against the exact
  // native-bound intent. Callers already reserved persistent login attempts.
  Future<bool> resume(
    String id,
    String password, {
    required bool Function() authorized,
  }) => _exclusive(() async {
    await _schema();
    final row = await _intent(id);
    if (row == null) return false;
    final prepared = await _native('credentialIsPrepared', row);
    // Native candidate only: the protected store retains the exact completion
    // proof. Remove a stale SQL intent only after authenticating the NEW
    // password and verifying the already committed credential in the same DB.
    if (!prepared) {
      if (!nativeIdentityEnabled ||
          defaultTargetPlatform == TargetPlatform.android ||
          !const {
            rotationChanged,
            rotationRecovered,
          }.contains(row.read<String>('event')) ||
          !await _native('credentialIsFinished', row)) {
        return false;
      }
      final replacement = row.read<String>('replacement');
      if (!authorized() ||
          !await Passwords.verify(password, replacement) ||
          !authorized()) {
        throw const AuthDenied();
      }
      await db.transaction(() async {
        final exact = await _intent(id);
        if (exact == null ||
            exact.read<String>('operation') != row.read<String>('operation') ||
            await _current(id) != replacement ||
            !await _native('credentialIsFinished', exact) ||
            !authorized()) {
          throw const AuthDenied();
        }
        await db.customStatement(
          'DELETE FROM $_table WHERE user_id=? AND operation=?',
          [id, row.read<String>('operation')],
        );
      });
      return true;
    }
    if (!authorized() ||
        !await Passwords.verify(password, row.read<String>('replacement')) ||
        !authorized()) {
      throw const AuthDenied();
    }
    await _finish(id);
    return true;
  });

  // SQL credential + audit commit exactly once before native finalization.
  // If interrupted after SQL commit, its exact replacement is recognized and
  // audit entries are not repeated. If the journal is lost, deny, never enroll.
  Future<void> finish(String id, {void Function()? afterSqlCommitForTesting}) =>
      _exclusive(
        () => _finish(id, afterSqlCommitForTesting: afterSqlCommitForTesting),
      );
  Future<void> _finish(
    String id, {
    void Function()? afterSqlCommitForTesting,
  }) async {
    await _schema();
    final row = await _intent(id);
    if (row == null || !await _native('credentialIsPrepared', row)) {
      throw const AuthDenied();
    }
    final old = row.read<String>('previous'),
        replacement = row.read<String>('replacement');
    final event = row.read<String>('event');
    if (event == rotationRecovered &&
        !await _native('credentialConsumePrepared', row)) {
      throw const AuthDenied();
    }
    await db.transaction(() async {
      final exact = await _intent(id);
      if (exact == null ||
          exact.read<String>('operation') != row.read<String>('operation') ||
          !await _native('credentialIsPrepared', exact)) {
        throw const AuthDenied();
      }
      final current = await _current(id);
      if (current == replacement) return;
      if (current != old) throw const AuthDenied();
      final now = DateTime.now().toUtc().toIso8601String();
      await db.customStatement(
        'UPDATE local_credentials SET password_verifier=?,updated_at=? WHERE user_id=? AND password_verifier=?',
        [replacement, now, id, old],
      );
      if (await _current(id) != replacement) throw const AuthDenied();
      final members = await db
          .customSelect(
            "SELECT m.id,m.organization_id FROM organization_members m JOIN organizations o ON o.id=m.organization_id WHERE m.user_id=? AND m.status='active' AND o.kind='local'",
            variables: [Variable<String>(id)],
          )
          .get();
      for (final member in members) {
        await db.customStatement(
          'INSERT INTO audit_events(id,organization_id,member_id,event_code,occurred_at) VALUES(?,?,?,?,?)',
          [
            newId(),
            member.read<String>('organization_id'),
            member.read<String>('id'),
            event,
            now,
          ],
        );
      }
      if (event == rotationChanged) {
        await db.customStatement(
          'UPDATE local_auth_guard SET failures=0,blocked_until_ms=0 WHERE id=1',
        );
        await db.customStatement(
          'UPDATE local_account_guard SET failures=0,blocked_until_ms=0 WHERE user_id=?',
          [id],
        );
      }
    });
    afterSqlCommitForTesting?.call();
    if (!await _native('credentialFinish', row)) throw const AuthDenied();
    await db.customStatement(
      'DELETE FROM $_table WHERE user_id=? AND operation=?',
      [id, row.read<String>('operation')],
    );
  }
}
