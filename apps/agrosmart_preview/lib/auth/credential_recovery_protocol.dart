import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';

import 'identity_database.dart';
import 'local_auth.dart';
import 'lab_credential_anchor.dart';
import 'credential_rotation.dart';
import 'passwords.dart';
import 'recovery_code.dart';
import 'recovery_consumption.dart';
import '../build_capabilities.dart';

/// Only the independent registry owns the active enrollment. The password
/// verifier itself is never copied into it. The tag binds its exact revision.
class RecoveryEnrollment {
  final RecoveryBinding binding;
  final String credentialTag;
  final int issuedAtMs;
  const RecoveryEnrollment(this.binding, this.credentialTag, this.issuedAtMs);

  bool usableAt(int nowMs) =>
      nowMs >= issuedAtMs &&
      nowMs - issuedAtMs < const Duration(days: 30).inMilliseconds;
}

/// A real backend MUST provide durable compare-and-swap and anti-rollback
/// guarantees. The QA registry is intentionally NOT such a backend.
abstract interface class RecoveryRegistry implements RecoveryAnchorStore {
  Future<RecoveryEnrollment?> read(String accountId);
  Future<bool> replace(RecoveryEnrollment? previous, RecoveryEnrollment next);
}

// Integration-only native preparation capability. Older test registries do
// not acquire it implicitly and cannot authorize the new reset path.
abstract interface class RotationRecoveryRegistry implements RecoveryRegistry {
  RecoveryRotationProof? rotationProof(RecoveryBinding expected);
  Future<bool> markSpentAfterRotation(RecoveryBinding expected);
}

/// Isolated protocol for synthetic QA only; no production factory, login UI,
/// or production registry. Never call with live identity data. A successful
/// reset changes the verifier, not permissions, keys, or session state.
class RecoveryAccountProtocol {
  final IdentityDatabase _db;
  final LocalAuth _auth;
  final RecoveryRegistry _registry;
  bool _busy = false;
  final void Function()? beforeNativePrepareForTesting, afterPrepareForTesting;
  RecoveryAccountProtocol.forTesting(
    this._db,
    this._auth,
    this._registry, {
    this.beforeNativePrepareForTesting,
    this.afterPrepareForTesting,
  });

  Future<T> _exclusive<T>(Future<T> Function() work) async {
    if (!credentialEnabled) throw const AuthDenied();
    if (_busy) throw const AuthDelayed();
    _busy = true;
    try {
      return await work();
    } finally {
      _busy = false;
    }
  }

  Future<QueryRow?> _account(String selector, String value) async {
    // Selector is internal, never supplied by a form.
    final rows = await _db
        .customSelect(
          "SELECT u.id,c.password_verifier FROM users u JOIN local_credentials c ON c.user_id=u.id WHERE u.identity_kind='local' AND u.disabled=0 AND $selector=?",
          variables: [Variable<String>(value)],
        )
        .get();
    return rows.length == 1 ? rows.single : null;
  }

  static Future<String> _tag(String verifier) async => base64UrlEncode(
    (await Sha256().hash(
      utf8.encode('AgroSmartAI.recovery.credential.v1\n$verifier'),
    )).bytes,
  );

  // Use the existing persistent login guards. Do not reset the global guard
  // on recovery success; doing so would permit bypass using another account.
  static int _nextFailure(int previous) => previous >= 10 ? 10 : previous + 1;

  static int _blockedUntil(int now, int failures) {
    if (failures < 5) return 0;
    final seconds = 30 * (1 << (failures - 5));
    return now + (seconds > 900 ? 900 : seconds) * 1000;
  }

  Future<void> _reserve(String? id) async {
    await _db.transaction(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final global = await _db
          .customSelect(
            'SELECT failures,blocked_until_ms FROM local_auth_guard WHERE id=1',
          )
          .getSingle();
      if (global.read<int>('blocked_until_ms') > now) {
        throw const AuthDelayed();
      }
      final count = _nextFailure(global.read<int>('failures'));
      await _db.customStatement(
        'UPDATE local_auth_guard SET failures=?,blocked_until_ms=? WHERE id=1',
        [count, _blockedUntil(now, count)],
      );
    });
    if (id != null) {
      await _db.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        await _db.customStatement(
          'INSERT INTO local_account_guard VALUES(?,0,0) ON CONFLICT(user_id) DO NOTHING',
          [id],
        );
        final guard = await _db
            .customSelect(
              'SELECT failures,blocked_until_ms FROM local_account_guard WHERE user_id=?',
              variables: [Variable<String>(id)],
            )
            .getSingle();
        if (guard.read<int>('blocked_until_ms') > now) {
          throw const AuthDelayed();
        }
        final failures = _nextFailure(guard.read<int>('failures'));
        await _db.customStatement(
          'UPDATE local_account_guard SET failures=?,blocked_until_ms=? WHERE user_id=?',
          [failures, _blockedUntil(now, failures), id],
        );
      });
    }
  }

  // Explicit proof is shared by issuance and revocation. Recheck the
  // credential after Argon2 and require the same visible session throughout.
  Future<String> _prove(LocalSession session, String password) async {
    await _auth.revalidateVisibleSession();
    if (!identical(_auth.session, session)) throw const AuthDenied();
    final row = await _account('u.id', session.userId);
    await _reserve(session.userId);
    final verifier = row?.read<String>('password_verifier');
    if (!await Passwords.verify(password, verifier) || verifier == null) {
      throw const AuthDenied();
    }
    await _requireCurrent(session, verifier);
    return verifier;
  }

  Future<void> _requireCurrent(LocalSession session, String verifier) async {
    final row = await _account('u.id', session.userId);
    if (!identical(_auth.session, session) ||
        row?.read<String>('password_verifier') != verifier ||
        !await LabCredentialAnchor.check(session.userId, verifier) ||
        !identical(_auth.session, session)) {
      throw const AuthDenied();
    }
  }

  Future<void> _audit(
    LocalSession session,
    String verifier,
    String event,
  ) async {
    await _db.transaction(() async {
      await _requireCurrent(session, verifier);
      final members = await _db
          .customSelect(
            recoveryResetMembersSql,
            variables: [Variable<String>(session.userId)],
          )
          .get();
      final now = DateTime.now().toUtc().toIso8601String();
      for (final member in members) {
        await _db.customStatement(recoveryLifecycleAuditSql, [
          newId(),
          member.read<String>('organization_id'),
          member.read<String>('id'),
          event,
          now,
        ]);
      }
      await _requireCurrent(session, verifier);
    });
  }

  /// A code is issued only after fresh password proof and active session.
  Future<RecoveryCodeIssue> enroll(String password) => _exclusive(() async {
    final session = _auth.session;
    if (session == null) throw const AuthDenied();
    final verifier = await _prove(session, password);
    return _publish(session, verifier);
  });

  Future<RecoveryCodeIssue> _publish(
    LocalSession session,
    String verifier,
  ) async {
    final revision = newId();
    final issue = await RecoveryCodeMaterial.issue(
      accountId: session.userId,
      credentialRevision: revision,
    );
    final tag = await _tag(verifier);
    final previous = await _registry.read(session.userId);
    final next = RecoveryEnrollment(
      RecoveryBinding(
        accountId: session.userId,
        credentialRevision: revision,
        enrollmentId: issue.enrollmentId,
        verifier: issue.verifier,
      ),
      tag,
      DateTime.now().millisecondsSinceEpoch,
    );
    await _requireCurrent(session, verifier);
    if (!await _registry.replace(previous, next)) throw const AuthDenied();
    try {
      await _audit(session, verifier, 'local.account.recovery_code_issued');
      await _requireCurrent(session, verifier);
      return issue;
    } catch (_) {
      // Do not disclose a code if its audit fails. Attempt to spend the new
      // binding, never reactivate the previous one. A registry failure may
      // leave an undisclosed random code; the operation still fails closed.
      await _registry.consume(next.binding);
      rethrow;
    }
  }

  /// Explicit revocation is password-protected. Consumption precedes audit,
  /// so a failure to record the event must never revive the revoked code.
  Future<void> revoke(String password) => _exclusive(() async {
    final session = _auth.session;
    if (session == null) throw const AuthDenied();
    final verifier = await _prove(session, password);
    final enrollment = await _registry.read(session.userId);
    if (enrollment == null || enrollment.binding.accountId != session.userId) {
      throw const AuthDenied();
    }
    await _requireCurrent(session, verifier);
    if (!await _registry.consume(enrollment.binding)) throw const AuthDenied();
    await _audit(session, verifier, 'local.account.recovery_code_revoked');
  });

  /// Authenticate the exact recovery key and prepare a durable native intent
  /// before consuming it. A prepared intent blocks old access and can resume.
  Future<void> reset(
    String username,
    String code,
    String password,
  ) => _exclusive(() async {
    if (_auth.session != null || !Passwords.valid(password)) {
      throw const AuthDenied();
    }
    final epoch = _auth.recoveryEpoch;
    final row = LocalAuth.validLogin(username)
        ? await _account('u.login_name', LocalAuth.loginName(username))
        : null;
    final id = row?.read<String>('id');
    await _reserve(id);
    if (row == null || id == null) throw const AuthDenied();
    final old = row.read<String>('password_verifier');
    if (!await LabCredentialAnchor.check(id, old)) throw const AuthDenied();
    final enrollment = await _registry.read(id);
    if (enrollment == null ||
        enrollment.binding.accountId != id ||
        enrollment.credentialTag != await _tag(old) ||
        !enrollment.usableAt(DateTime.now().millisecondsSinceEpoch)) {
      throw const AuthDenied();
    }
    final binding = enrollment.binding;
    // Cheap code proof before expensive Argon2. Reserve irreversibly only
    // after validation and derivation, so invalid passwords do not burn codes.
    if (!await RecoveryCodeMaterial.matches(
      accountId: id,
      credentialRevision: binding.credentialRevision,
      enrollmentId: binding.enrollmentId,
      code: code,
      verifier: binding.verifier,
    )) {
      throw const AuthDenied();
    }
    if (await Passwords.verify(password, old)) throw const AuthDenied();
    final replacement = await Passwords.hash(password);
    if ((_auth.session != null || _auth.recoveryEpoch != epoch) ||
        !enrollment.usableAt(DateTime.now().millisecondsSinceEpoch)) {
      throw const AuthDenied();
    }
    final registry = _registry;
    if (registry is! RotationRecoveryRegistry) throw const AuthDenied();
    final proof = registry.rotationProof(binding);
    if (proof == null || proof.enrollment != binding.enrollmentId) {
      throw const AuthDenied();
    }
    final rotation = CredentialRotation(_db);
    await rotation.prepare(
      id,
      old,
      replacement,
      rotationRecovered,
      proof: proof,
      beforeNativePrepareForTesting: beforeNativePrepareForTesting,
      authorized: () =>
          _auth.session == null &&
          _auth.recoveryEpoch == epoch &&
          enrollment.usableAt(DateTime.now().millisecondsSinceEpoch),
    );
    afterPrepareForTesting?.call();
    await rotation.finish(id);
    if (!await registry.markSpentAfterRotation(binding)) {
      throw const AuthDenied();
    }
  });
}

const recoveryResetUpdateSql =
    "UPDATE local_credentials SET password_verifier=?,updated_at=? WHERE user_id=? AND password_verifier=? AND EXISTS(SELECT 1 FROM users WHERE id=local_credentials.user_id AND identity_kind='local' AND disabled=0)";
const recoveryResetMembersSql =
    "SELECT m.id,m.organization_id FROM organization_members m JOIN organizations o ON o.id=m.organization_id WHERE m.user_id=? AND m.status='active' AND o.kind='local'";
const recoveryResetAuditSql =
    "INSERT INTO audit_events(id,organization_id,member_id,event_code,occurred_at) VALUES(?,?,?,'local.account.password_recovered',?)";

const recoveryLifecycleAuditSql =
    "INSERT INTO audit_events(id,organization_id,member_id,event_code,occurred_at) VALUES(?,?,?,?,?)";
