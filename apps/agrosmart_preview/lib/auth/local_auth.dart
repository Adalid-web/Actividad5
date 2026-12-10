import 'dart:convert';
import 'dart:math' show Random;
import 'package:cryptography/cryptography.dart' show Sha256, SecretBox, Mac;
import 'package:drift/drift.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:agrosmart_domain/agrosmart_domain.dart';
import 'identity_database.dart';
import 'private_asset_cipher.dart';
import 'passwords.dart';
import 'resource_access.dart';
import 'portable_archive.dart';
import 'schema_v5.dart';
import 'agriculture_sql.dart';
import '../build_capabilities.dart';
import 'lab_credential_anchor.dart';
import 'credential_rotation.dart';
import 'farm_sync_sql.dart';
import 'agricultural_services_sql.dart';
import 'insights_sql.dart';
import 'advanced_insights_sql.dart';
import 'conversation_sql.dart';
import 'plot_map_sql.dart';
import 'library_sql.dart';
import 'inventory_sync_sql.dart';
import 'ml_series_sql.dart';
import 'ml_registry_sql.dart';
import '../intelligence/desktop_worker.dart';
import '../intelligence/document_library.dart';
import '../intelligence/plot_map_model.dart';
import '../intelligence/plot_boundary.dart';
import '../intelligence/conversation_turn.dart';
import '../intelligence/supply_insights.dart';
import '../intelligence/farm_insights.dart';
import '../intelligence/plant_result_policy.dart';
import 'farm_sync_transport.dart';
import '../intelligence/agricultural_assistant.dart';
part 'agriculture_repository.dart';
part 'assistant_repository.dart';
part 'farm_sync.dart';
part 'agricultural_services.dart';
part 'insights_repository.dart';
part 'advanced_insights_repository.dart';
part 'conversation_repository.dart';
part 'plot_map_repository.dart';
part 'library_repository.dart';
part 'inventory_sync.dart';
part 'ml_repository.dart';
part 'private_asset_repository.dart';

class AuthDenied implements Exception {
  const AuthDenied();
}

class AuthDelayed implements Exception {
  const AuthDelayed();
}

class LocalWorkspace {
  final String id, name;
  const LocalWorkspace(this.id, this.name);
}

class WorkspaceMember {
  final String name, role, status;
  const WorkspaceMember(this.name, this.role, this.status);
}

enum AuditFilter { all, account, access, backup }

class WorkspaceEvent {
  final String code, occurredAt;
  final int sequence;
  final bool legacy;
  final String? associatedName, targetName, targetRole, targetScope;
  const WorkspaceEvent(
    this.code,
    this.occurredAt,
    this.sequence,
    this.legacy, {
    this.associatedName,
    this.targetName,
    this.targetRole,
    this.targetScope,
  });
}

class WorkspaceAccess {
  final String name;
  final Set<String> roles, permissions;
  final Set<ResourceKind> resourceKinds;
  final bool canManageMembers,
      canCreateMember,
      canRevokeMember,
      canPortableArchive;
  final int? producerCount;
  final bool auditHasOlder;
  final String farmVisibilityStamp;
  final List<WorkspaceMember>? members;
  final List<WorkspaceEvent>? events;
  WorkspaceAccess({
    required this.name,
    required Set<String> roles,
    required Set<String> permissions,
    required Set<ResourceKind> resourceKinds,
    required this.producerCount,
    this.canManageMembers = false,
    this.canCreateMember = false,
    this.canRevokeMember = false,
    this.canPortableArchive = false,
    this.auditHasOlder = false,
    this.farmVisibilityStamp = '',
    required List<WorkspaceMember>? members,
    required List<WorkspaceEvent>? events,
  }) : roles = Set.unmodifiable(roles),
       permissions = Set.unmodifiable(permissions),
       resourceKinds = Set.unmodifiable(resourceKinds),
       members = members == null ? null : List.unmodifiable(members),
       events = events == null ? null : List.unmodifiable(events);
}

// Session policy is independent of the clock source. LocalSession owns the
// real monotonic clock; callers cannot substitute it in an authenticated session.
final class SessionDeadline {
  static const idleTimeout = Duration(minutes: 2);
  static const absoluteTimeout = Duration(hours: 1);
  final DateTime expiresAt;
  Duration _lastActivity = Duration.zero;
  Duration _lastObserved = Duration.zero;
  bool _expired = false;

  SessionDeadline(DateTime issuedAt)
    : expiresAt = issuedAt.toUtc().add(absoluteTimeout);

  bool isActive(Duration elapsed, DateTime nowUtc) {
    if (_expired) return false;
    if (elapsed < _lastObserved ||
        elapsed >= absoluteTimeout ||
        elapsed - _lastActivity >= idleTimeout ||
        !nowUtc.toUtc().isBefore(expiresAt)) {
      _expired = true;
      return false;
    }
    _lastObserved = elapsed;
    return true;
  }

  bool recordActivity(Duration elapsed, DateTime nowUtc) {
    if (!isActive(elapsed, nowUtc)) return false;
    _lastActivity = elapsed;
    return true;
  }
}

class LocalSession {
  static const idleTimeout = SessionDeadline.idleTimeout;
  static const absoluteTimeout = SessionDeadline.absoluteTimeout;
  final String userId;
  final String displayName;
  final Stopwatch _age = Stopwatch()..start();
  final SessionDeadline _deadline = SessionDeadline(DateTime.now().toUtc());
  LocalSession(this.userId, this.displayName);
  DateTime get expiresAt => _deadline.expiresAt;
  bool get active => _deadline.isActive(_age.elapsed, DateTime.now().toUtc());
  void touch() {
    _deadline.recordActivity(_age.elapsed, DateTime.now().toUtc());
  }
}

// This repository owns the session; UI cannot supply user IDs, roles or grants.
class LocalAuth {
  final IdentityDatabase _db;
  LocalSession? _session;
  // Private, in-memory binding to the verifier that authorized this session.
  String? _sessionVerifier;
  bool _busy = false;
  int _epoch = 0;
  int _operationGeneration = 0;
  int _libraryRevision = 0;
  int get libraryRevision => _libraryRevision;
  int get recoveryEpoch => _epoch;
  bool _checkingVisibleSession = false;
  LocalAuth(this._db);
  LocalSession? get session => _session?.active == true ? _session : null;
  void logout() {
    _session = null;
    _sessionVerifier = null;
    _epoch++;
  }

  // Only explicit foreground user activity renews an active session.
  bool recordUserActivity() {
    final current = session;
    if (current == null) return false;
    current.touch();
    return current.active;
  }

  Future<void> close() async {
    logout();
    await _db.close();
  }

  static String loginName(String value) => value.trim().toLowerCase();
  static bool validLogin(String value) =>
      RegExp(r'^[a-z0-9][a-z0-9._-]{2,39}$').hasMatch(loginName(value));
  String _now() => DateTime.now().toUtc().toIso8601String();
  int _millis() => DateTime.now().millisecondsSinceEpoch;
  Future<List<QueryRow>> _select(String sql, List<String> args) => _db
      .customSelect(
        sql,
        variables: args.map((v) => Variable<String>(v)).toList(),
      )
      .get();
  Future<T> _exclusive<T>(Future<T> Function() work) async {
    if (_busy) throw const AuthDelayed();
    _busy = true;
    _operationGeneration++;
    try {
      return await work();
    } finally {
      _busy = false;
    }
  }

  Future<QueryRow> _guard() => _db
      .customSelect(
        'SELECT failures,blocked_until_ms FROM local_auth_guard WHERE id=1',
      )
      .getSingle();
  Future<void> _checkGuard() async {
    if ((await _guard()).read<int>('blocked_until_ms') > _millis()) {
      throw const AuthDelayed();
    }
  }

  // Reserve before hashing; process termination does not erase failed attempts.
  Future<void> _reserveAttempt() => _db.transaction(() async {
    final guard = await _guard();
    final now = _millis();
    if (guard.read<int>('blocked_until_ms') > now) throw const AuthDelayed();
    final previous = guard.read<int>('failures');
    final failures = previous >= 10 ? 10 : previous + 1;
    final delay = failures < 5 ? 0 : 30 * (1 << (failures - 5));
    await _db.customStatement(
      'UPDATE local_auth_guard SET failures=?,blocked_until_ms=? WHERE id=1',
      [failures, delay == 0 ? 0 : now + (delay > 900 ? 900 : delay) * 1000],
    );
  });
  Future<void> _reserveAccount(String userId) => _db.transaction(() async {
    await _db.customStatement(
      'INSERT INTO local_account_guard VALUES(?,0,0) ON CONFLICT(user_id) DO NOTHING',
      [userId],
    );
    final guard = (await _select(
      'SELECT failures,blocked_until_ms FROM local_account_guard WHERE user_id=?',
      [userId],
    )).single;
    final now = _millis();
    if (guard.read<int>('blocked_until_ms') > now) throw const AuthDelayed();
    final previous = guard.read<int>('failures');
    final failures = previous >= 10 ? 10 : previous + 1;
    final delay = failures < 5 ? 0 : 30 * (1 << (failures - 5));
    await _db.customStatement(
      'UPDATE local_account_guard SET failures=?,blocked_until_ms=? WHERE user_id=?',
      [
        failures,
        delay == 0 ? 0 : now + (delay > 900 ? 900 : delay) * 1000,
        userId,
      ],
    );
  });
  Future<void> register({
    required String username,
    required String displayName,
    required String password,
    required String workspace,
  }) => _exclusive(() async {
    if (_session != null) throw const AuthDenied();
    await _checkGuard();
    final login = loginName(username),
        display = displayName.trim(),
        org = workspace.trim();
    if (!validLogin(login) ||
        !Passwords.valid(password) ||
        display.isEmpty ||
        display.length > 80 ||
        org.isEmpty ||
        org.length > 100) {
      throw const AuthDenied();
    }
    final epoch = _epoch;
    final verifier = await Passwords.hash(password);
    if (epoch != _epoch) throw const AuthDenied();
    final uid = newId(), oid = newId(), mid = newId();
    await _db.transaction(() async {
      if (epoch != _epoch) throw const AuthDenied();
      if ((await _select(
        "SELECT id FROM users WHERE identity_kind='local' AND login_name=?",
        [login],
      )).isNotEmpty) {
        throw const AuthDenied();
      }
      await _db.customStatement(
        "INSERT INTO users(id,display_name,login_name,identity_kind) VALUES(?,?,?,'local')",
        [uid, display, login],
      );
      await _db.customStatement('INSERT INTO local_credentials VALUES(?,?,?)', [
        uid,
        verifier,
        _now(),
      ]);
      if (credentialEnabled &&
          (!await LabCredentialAnchor.enroll(uid, verifier) ||
              epoch != _epoch)) {
        throw const AuthDenied();
      }
      await _db.customStatement(
        "INSERT INTO organizations VALUES(?,?,'local',?)",
        [oid, org, _now()],
      );
      await _db.customStatement(
        "INSERT INTO organization_members VALUES(?,?,?,'active')",
        [mid, oid, uid],
      );
      await _db.customStatement(
        "INSERT INTO member_roles VALUES(?,?,'Owner')",
        [oid, mid],
      );
      await _db.customStatement(
        'INSERT INTO audit_events(id,organization_id,member_id,event_code,occurred_at) VALUES(?,?,?,?,?)',
        [newId(), oid, mid, 'local.account.created', _now()],
      );
    });
  });
  Future<void> _loginAudit(String userId, String code) async {
    final memberships = await _select(
      "SELECT m.id,m.organization_id FROM organization_members m JOIN organizations o ON o.id=m.organization_id WHERE m.user_id=? AND m.status='active' AND o.kind='local'",
      [userId],
    );
    for (final member in memberships) {
      await _db.customStatement(
        'INSERT INTO audit_events(id,organization_id,member_id,event_code,occurred_at) VALUES(?,?,?,?,?)',
        [
          newId(),
          member.read<String>('organization_id'),
          member.read<String>('id'),
          code,
          _now(),
        ],
      );
    }
  }

  Future<void> login(String username, String password) => _exclusive(() async {
    logout();
    final epoch = _epoch;
    await _reserveAttempt();
    final rows = validLogin(username)
        ? await _select(
            "SELECT u.id,u.display_name,u.disabled,c.password_verifier FROM users u JOIN local_credentials c ON c.user_id=u.id WHERE u.identity_kind='local' AND u.login_name=?",
            [loginName(username)],
          )
        : <QueryRow>[];
    var candidate = rows.length == 1 ? rows.single : null;
    if (candidate != null) {
      final id = candidate.read<String>('id');
      await _reserveAccount(id);
      if (credentialEnabled &&
          candidate.read<int>('disabled') == 0 &&
          epoch == _epoch &&
          await CredentialRotation(
            _db,
          ).resume(id, password, authorized: () => epoch == _epoch)) {
        final fresh = await _select(
          "SELECT u.id,u.display_name,u.disabled,c.password_verifier FROM users u JOIN local_credentials c ON c.user_id=u.id WHERE u.identity_kind='local' AND u.id=? AND u.login_name=?",
          [id, loginName(username)],
        );
        candidate = fresh.length == 1 ? fresh.single : null;
      }
    }
    final row = candidate;
    final valid = await Passwords.verify(
      password,
      row?.read<String>('password_verifier'),
    );
    if (!valid ||
        row == null ||
        row.read<int>('disabled') != 0 ||
        epoch != _epoch) {
      // Ensure the cooldown starts no earlier than the completed failed attempt.
      await _db.transaction(() async {
        final now = _millis();
        final global = await _guard();
        final count = global.read<int>('failures');
        if (count >= 5) {
          final delay = 30 * (1 << (count - 5));
          await _db.customStatement(
            'UPDATE local_auth_guard SET blocked_until_ms=? WHERE id=1',
            [now + (delay > 900 ? 900 : delay) * 1000],
          );
        }
        if (row != null) {
          final id = row.read<String>('id');
          final account = (await _select(
            'SELECT failures FROM local_account_guard WHERE user_id=?',
            [id],
          )).single.read<int>('failures');
          if (account >= 5) {
            final delay = 30 * (1 << (account - 5));
            await _db.customStatement(
              'UPDATE local_account_guard SET blocked_until_ms=? WHERE user_id=?',
              [now + (delay > 900 ? 900 : delay) * 1000, id],
            );
          }
          if (!valid || row.read<int>('disabled') != 0) {
            await _loginAudit(id, 'local.account.login_rejected');
          }
        }
      });
      throw const AuthDenied();
    }
    final userId = row.read<String>('id');
    // The verified credential must still be current at the authorization
    // decision. Roll back guard resets if the account or verifier changed.
    final verifiedVerifier = row.read<String>('password_verifier');
    final displayName = await _db.transaction(() async {
      if (epoch != _epoch) throw const AuthDenied();
      await _db.customStatement(
        'UPDATE local_auth_guard SET failures=0,blocked_until_ms=0 WHERE id=1',
      );
      if (epoch != _epoch) throw const AuthDenied();
      await _db.customStatement(
        'UPDATE local_account_guard SET failures=0,blocked_until_ms=0 WHERE user_id=?',
        [userId],
      );
      if (epoch != _epoch) throw const AuthDenied();
      final fresh = await _select(
        "SELECT u.display_name,c.password_verifier FROM users u JOIN local_credentials c ON c.user_id=u.id WHERE u.id=? AND u.login_name=? AND u.identity_kind='local' AND u.disabled=0",
        [userId, loginName(username)],
      );
      if (epoch != _epoch ||
          fresh.length != 1 ||
          fresh.single.read<String>('password_verifier') != verifiedVerifier) {
        throw const AuthDenied();
      }
      if (credentialEnabled &&
          (!await LabCredentialAnchor.check(userId, verifiedVerifier) ||
              epoch != _epoch)) {
        throw const AuthDenied();
      }
      await _loginAudit(userId, 'local.account.credential_verified');
      if (epoch != _epoch) throw const AuthDenied();
      return fresh.single.read<String>('display_name');
    });
    if ((credentialEnabled &&
            !await LabCredentialAnchor.check(userId, verifiedVerifier)) ||
        epoch != _epoch) {
      throw const AuthDenied();
    }
    _sessionVerifier = verifiedVerifier;
    _session = LocalSession(userId, displayName);
  });
  // A password change is a single sensitive action, not a reusable grant.
  // Only the current local account can be changed. No user ID from the UI.
  /// Explicit QA-only legacy migration, never a fallback from login. The
  /// existing verifier is authenticated, not replaced. Prior unanchored
  /// history cannot be attested retroactively. Native marker permits only
  /// exact interrupted enrollment; an initialized account cannot be repaired.
  Future<void> migrateLegacyAccount(
    String username,
    String password, {
    required bool consent,
  }) => _exclusive(() async {
    if (!legacyMigrationEnabled ||
        nativeIdentityEnabled ||
        !consent ||
        session != null) {
      throw const AuthDenied();
    }
    logout();
    final epoch = _epoch;
    await _reserveAttempt();
    final rows = validLogin(username)
        ? await _select(
            "SELECT u.id,c.password_verifier FROM users u JOIN local_credentials c ON c.user_id=u.id WHERE u.identity_kind='local' AND u.login_name=? AND u.disabled=0",
            [loginName(username)],
          )
        : <QueryRow>[];
    final row = rows.length == 1 ? rows.single : null;
    final id = row?.read<String>('id'),
        verifier = row?.read<String>('password_verifier');
    if (id != null) await _reserveAccount(id);
    final valid = await Passwords.verify(password, verifier);
    if (!valid || id == null || verifier == null || epoch != _epoch) {
      throw const AuthDenied();
    }
    Future<void> verifyCurrent() async {
      final fresh = await _select(
        "SELECT u.id FROM users u JOIN local_credentials c ON c.user_id=u.id WHERE u.id=? AND u.identity_kind='local' AND u.disabled=0 AND c.password_verifier=?",
        [id, verifier],
      );
      final pending = await _select(
        'SELECT user_id FROM qa_credential_rotation WHERE user_id=?',
        [id],
      );
      if (epoch != _epoch || fresh.length != 1 || pending.isNotEmpty) {
        throw const AuthDenied();
      }
    }

    // Durable authorization audit before touching native key state.
    await _db.transaction(() async {
      await verifyCurrent();
      if (await LabCredentialAnchor.check(id, verifier)) {
        throw const AuthDenied();
      }
      if (epoch != _epoch) throw const AuthDenied();
      await _loginAudit(id, 'local.account.legacy_migration_prepared');
      if (epoch != _epoch) throw const AuthDenied();
    });
    if (epoch != _epoch ||
        !await LabCredentialAnchor.migrateLegacy(id, verifier)) {
      throw const AuthDenied();
    }
    await _db.transaction(() async {
      await verifyCurrent();
      if (!await LabCredentialAnchor.check(id, verifier) || epoch != _epoch) {
        throw const AuthDenied();
      }
      await _loginAudit(id, 'local.account.legacy_migration_completed');
      await _db.customStatement(
        'UPDATE local_auth_guard SET failures=0,blocked_until_ms=0 WHERE id=1',
      );
      await _db.customStatement(
        'UPDATE local_account_guard SET failures=0,blocked_until_ms=0 WHERE user_id=?',
        [id],
      );
      if (epoch != _epoch) throw const AuthDenied();
    });
    // Deliberately no session: explicit login is still required.
  });
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) => _exclusive(() async {
    final current = _require();
    try {
      if (!Passwords.valid(newPassword) || currentPassword == newPassword) {
        throw const AuthDenied();
      }
      await _validateSessionCredential(current);
      await _reserveAttempt();
      _check(current);
      await _reserveAccount(current.userId);
      _check(current);
      final rows = await _select(
        "SELECT c.password_verifier FROM local_credentials c JOIN users u ON u.id=c.user_id WHERE u.id=? AND u.identity_kind='local' AND u.disabled=0",
        [current.userId],
      );
      _check(current);
      final previous = rows.length == 1
          ? rows.single.read<String>('password_verifier')
          : null;
      if (previous == null || previous != _sessionVerifier) {
        throw const AuthDenied();
      }
      final verified = await Passwords.verify(currentPassword, previous);
      _check(current);
      if (!verified) throw const AuthDenied();
      final replacement = await Passwords.hash(newPassword);
      _check(current);
      if (credentialEnabled) {
        final rotation = CredentialRotation(_db);
        await rotation.prepare(
          current.userId,
          previous,
          replacement,
          rotationChanged,
          authorized: () => identical(current, session),
        );
        // Once native preparation succeeds, a canceled UI can only defer the
        // committed intent. It cannot reactivate the old credential.
        await rotation.finish(current.userId);
      } else {
        await _db.transaction(() async {
          _check(current);
          // Re-read the exact verifier and account status within the write transaction.
          final fresh = await _select(
            "SELECT c.password_verifier FROM local_credentials c JOIN users u ON u.id=c.user_id WHERE u.id=? AND u.identity_kind='local' AND u.disabled=0",
            [current.userId],
          );
          _check(current);
          if (fresh.length != 1 ||
              fresh.single.read<String>('password_verifier') != previous) {
            throw const AuthDenied();
          }
          final now = _now();
          await _db.customStatement(
            'UPDATE local_credentials SET password_verifier=?,updated_at=? WHERE user_id=? AND password_verifier=?',
            [replacement, now, current.userId, previous],
          );
          _check(current);
          final changed = await _select(
            'SELECT password_verifier FROM local_credentials WHERE user_id=?',
            [current.userId],
          );
          _check(current);
          if (changed.length != 1 ||
              changed.single.read<String>('password_verifier') != replacement) {
            throw const AuthDenied();
          }
          final members = await _select(
            "SELECT m.id,m.organization_id FROM organization_members m JOIN organizations o ON o.id=m.organization_id WHERE m.user_id=? AND m.status='active' AND o.kind='local'",
            [current.userId],
          );
          _check(current);
          for (final member in members) {
            await _db.customStatement(
              'INSERT INTO audit_events(id,organization_id,member_id,event_code,occurred_at) VALUES(?,?,?,?,?)',
              [
                newId(),
                member.read<String>('organization_id'),
                member.read<String>('id'),
                'local.account.password_changed',
                now,
              ],
            );
            _check(current);
          }
          await _db.customStatement(
            'UPDATE local_auth_guard SET failures=0,blocked_until_ms=0 WHERE id=1',
          );
          _check(current);
          await _db.customStatement(
            'UPDATE local_account_guard SET failures=0,blocked_until_ms=0 WHERE user_id=?',
            [current.userId],
          );
          _check(current);
        });
      }
    } finally {
      // Even a denied attempt requires a fresh login; a committed change never
      // retains the old session. Cancellation before commit rolls back writes.
      logout();
    }
  });
  // Authorize a single internal checkpoint request. No reusable grant or
  // caller-supplied path, key, user ID or export capability. The caller may
  // reopen only through the protected database opener after this closes.
  Future<void> closeForCheckpoint(String password) => _exclusive(() async {
    final current = _require();
    try {
      await _validateSessionCredential(current);
      await _reserveAttempt();
      _check(current);
      await _reserveAccount(current.userId);
      _check(current);
      final rows = await _select(
        "SELECT c.password_verifier FROM local_credentials c JOIN users u ON u.id=c.user_id WHERE u.id=? AND u.identity_kind='local' AND u.disabled=0",
        [current.userId],
      );
      _check(current);
      final verifier = rows.length == 1
          ? rows.single.read<String>('password_verifier')
          : null;
      if (verifier == null || verifier != _sessionVerifier) {
        throw const AuthDenied();
      }
      final verified = await Passwords.verify(password, verifier);
      _check(current);
      if (!verified) throw const AuthDenied();
      await _db.transaction(() async {
        _check(current);
        final fresh = await _select(
          "SELECT c.password_verifier FROM local_credentials c JOIN users u ON u.id=c.user_id WHERE u.id=? AND u.identity_kind='local' AND u.disabled=0",
          [current.userId],
        );
        _check(current);
        if (fresh.length != 1 ||
            fresh.single.read<String>('password_verifier') != verifier) {
          throw const AuthDenied();
        }
        final members = await _select(
          "SELECT m.id,m.organization_id FROM organization_members m JOIN organizations o ON o.id=m.organization_id WHERE m.user_id=? AND m.status='active' AND o.kind='local'",
          [current.userId],
        );
        _check(current);
        if (members.isEmpty) throw const AuthDenied();
        final now = _now();
        for (final member in members) {
          await _db.customStatement(
            'INSERT INTO audit_events(id,organization_id,member_id,event_code,occurred_at) VALUES(?,?,?,?,?)',
            [
              newId(),
              member.read<String>('organization_id'),
              member.read<String>('id'),
              'local.identity.checkpoint_requested',
              now,
            ],
          );
          _check(current);
        }
        await _db.customStatement(
          'UPDATE local_auth_guard SET failures=0,blocked_until_ms=0 WHERE id=1',
        );
        _check(current);
        await _db.customStatement(
          'UPDATE local_account_guard SET failures=0,blocked_until_ms=0 WHERE user_id=?',
          [current.userId],
        );
        _check(current);
      });
      _check(current);
      // Reopening via the protected opener creates and verifies the copy.
      // The audit event records the authorized request, not copy completion.
      logout();
      await _db.close();
    } finally {
      logout();
    }
  });
  LocalSession _require() {
    final current = session;
    if (current == null) {
      logout();
      throw const AuthDenied();
    }
    return current;
  }

  void _check(LocalSession current) {
    if (!identical(current, session)) throw const AuthDenied();
  }

  // Validate against the current identity within the same read transaction
  // as protected data. This is not a hardware-backed rollback detector.
  Future<void> _validateSessionCredential(LocalSession current) async {
    _check(current);
    try {
      final verifier = _sessionVerifier;
      if (verifier == null) throw const AuthDenied();
      final rows = await _select(
        "SELECT u.id FROM users u JOIN local_credentials c ON c.user_id=u.id WHERE u.id=? AND u.identity_kind='local' AND u.disabled=0 AND c.password_verifier=?",
        [current.userId, verifier],
      );
      _check(current);
      if (rows.length != 1 ||
          (credentialEnabled &&
              !await LabCredentialAnchor.check(current.userId, verifier))) {
        throw const AuthDenied();
      }
      _check(current);
    } catch (_) {
      if (identical(_session, current)) logout();
      rethrow;
    }
  }

  // Read-only foreground check. Never renew the deadline or grant a session.
  // If an interactive operation starts while the read is pending, discard its
  // result: that operation owns its own authorization decision.
  Future<void> revalidateVisibleSession() async {
    if (_busy || _checkingVisibleSession) return;
    final current = session;
    if (current == null) {
      if (_session != null) logout();
      return;
    }
    final generation = _operationGeneration;
    final verifier = _sessionVerifier;
    _checkingVisibleSession = true;
    var valid = false;
    try {
      if (verifier != null) {
        final rows = await _select(
          "SELECT u.id FROM users u JOIN local_credentials c ON c.user_id=u.id WHERE u.id=? AND u.identity_kind='local' AND u.disabled=0 AND c.password_verifier=?",
          [current.userId, verifier],
        );
        valid =
            rows.length == 1 &&
            (!credentialEnabled ||
                await LabCredentialAnchor.check(current.userId, verifier));
      }
    } catch (_) {
      // Unavailable identity state fails closed for the observed session.
      valid = false;
    } finally {
      _checkingVisibleSession = false;
    }
    if (_busy ||
        generation != _operationGeneration ||
        !identical(_session, current)) {
      return;
    }
    if (!valid || !current.active) logout();
  }

  Future<List<LocalWorkspace>> workspaces() => _exclusive(() async {
    final current = _require();
    final result = await _db.transaction(() async {
      await _validateSessionCredential(current);
      final rows = await _select(
        "SELECT o.id,o.name FROM organizations o JOIN organization_members m ON m.organization_id=o.id JOIN users u ON u.id=m.user_id WHERE u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND EXISTS(SELECT 1 FROM member_roles mr JOIN role_permissions rp ON rp.role_code=mr.role_code WHERE mr.organization_id=m.organization_id AND mr.member_id=m.id) ORDER BY o.name",
        [current.userId],
      );
      _check(current);
      return rows
          .map(
            (r) => LocalWorkspace(r.read<String>('id'), r.read<String>('name')),
          )
          .toList();
    });
    _check(current);
    return result;
  });
  // Broad workspace aggregates remain restricted; scoped resources are
  // returned only by listResources and resourceDetails. No online authority.
  Future<WorkspaceAccess> workspaceAccess(
    String organizationId, {
    int? auditBefore,
    AuditFilter auditFilter = AuditFilter.all,
  }) => _exclusive(() async {
    final current = _require();
    final access = await _db.transaction(() async {
      await _validateSessionCredential(current);
      final member = await _select(
        "SELECT m.id,o.name FROM organization_members m JOIN organizations o ON o.id=m.organization_id JOIN users u ON u.id=m.user_id WHERE u.id=? AND u.disabled=0 AND u.identity_kind='local' AND m.status='active' AND o.kind='local' AND m.organization_id=?",
        [current.userId, organizationId],
      );
      _check(current);
      if (member.length != 1) throw const AuthDenied();
      final memberId = member.single.read<String>('id');
      final rows = await _select(
        'SELECT mr.role_code,rp.permission_code FROM member_roles mr JOIN role_permissions rp ON rp.role_code=mr.role_code WHERE mr.organization_id=? AND mr.member_id=?',
        [organizationId, memberId],
      );
      _check(current);
      final roles = rows.map((r) => r.read<String>('role_code')).toSet();
      final grants = rows.map((r) => r.read<String>('permission_code')).toSet();
      if (roles.isEmpty) throw const AuthDenied();
      final context = AccessContext(
        organizationId: organizationId,
        active: true,
        expiresAt: current.expiresAt,
        permissions: grants,
      );
      bool allowed(String permission) => canAccess(
        context: context,
        resourceOrganizationId: organizationId,
        permission: permission,
        now: DateTime.now().toUtc(),
        resourceAssigned: true,
        online: false,
        requiresOnline: false,
      );
      // Global scope and its grant must come from the same role.
      final broadGrants = rows
          .where(
            (r) =>
                r.read<String>('role_code') == 'Owner' ||
                r.read<String>('role_code') == 'Administrator',
          )
          .map((r) => r.read<String>('permission_code'))
          .toSet();
      final resourceKinds = <ResourceKind>{};
      for (final kind in ResourceKind.values) {
        if (broadGrants.contains(kind.permission) ||
            (kind.scope != 'global' &&
                rows.any((r) {
                  final role = r.read<String>('role_code');
                  return const [
                        'AgriculturalTechnician',
                        'Worker',
                        'Viewer',
                      ].contains(role) &&
                      r.read<String>('permission_code') == kind.permission &&
                      rows.any(
                        (base) =>
                            base.read<String>('role_code') == role &&
                            base.read<String>('permission_code') ==
                                '${kind.scope}.read',
                      );
                }))) {
          resourceKinds.add(kind);
        }
      }
      int? count;
      List<WorkspaceMember>? members;
      List<WorkspaceEvent>? events;
      var auditHasOlder = false;
      if (broadGrants.contains('producer.read') && allowed('producer.read')) {
        count = (await _select(
          'SELECT count(*) AS n FROM producers WHERE organization_id=? AND is_deleted=0',
          [organizationId],
        )).single.read<int>('n');
        _check(current);
      }
      if (broadGrants.contains('member.read') && allowed('member.read')) {
        final result = await _select(
          "SELECT u.display_name,m.status,mr.role_code FROM organization_members m JOIN users u ON u.id=m.user_id LEFT JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=? ORDER BY u.display_name,m.id,mr.role_code LIMIT 100",
          [organizationId],
        );
        _check(current);
        members = result
            .map(
              (r) => WorkspaceMember(
                r.read<String>('display_name'),
                r.readNullable<String>('role_code') ?? 'Sin rol',
                r.read<String>('status'),
              ),
            )
            .toList();
      }
      if (broadGrants.contains('audit.read') && allowed('audit.read')) {
        if (auditBefore != null && auditBefore <= 0) throw const AuthDenied();
        final result = await _db
            .customSelect(
              auditPageSql,
              variables: [
                Variable<String>(organizationId),
                Variable<int>(auditBefore ?? 0),
                Variable<String>(auditFilter.name),
                Variable<int>(members != null ? 1 : 0),
              ],
            )
            .get();
        _check(current);
        if (result.any((r) => r.read<int>('verified') != 1)) {
          throw StateError('Audit page integrity failed');
        }
        auditHasOlder = result.length > 50;
        events = result
            .take(50)
            .map(
              (r) => WorkspaceEvent(
                r.read<String>('event_code'),
                r.read<String>('occurred_at'),
                r.read<int>('seq'),
                r.read<String>('origin') == 'legacy',
                associatedName: r.readNullable<String>('associated_name'),
                targetName: r.readNullable<String>('target_name'),
                targetRole: r.readNullable<String>('target_role'),
                targetScope: r.readNullable<String>('target_scope'),
              ),
            )
            .toList();
      }
      _check(current);
      final ownerGrants = rows
          .where((r) => r.read<String>('role_code') == 'Owner')
          .map((r) => r.read<String>('permission_code'))
          .toSet();
      final manageMembers = ownerGrants.containsAll(const [
        'member.read',
        'role.assign',
      ]);
      // Candidate presentation cache invalidation: same role/grant sets alone
      // cannot identify a revoked resource assignment. No grant is cached.
      var farmVisibilityStamp = '';
      if (agricultureEnabled) {
        final assignments = await _select(
          'SELECT role_code,scope_kind,resource_id FROM resource_assignments WHERE organization_id=? AND member_id=? ORDER BY role_code,scope_kind,resource_id',
          [organizationId, memberId],
        );
        final head = await _select(
          'SELECT COALESCE(MAX(seq),0) AS n FROM audit_chain WHERE organization_id=?',
          [organizationId],
        );
        _check(current);
        farmVisibilityStamp = jsonEncode([
          head.single.read<int>('n'),
          rows
              .map(
                (r) => [
                  r.read<String>('role_code'),
                  r.read<String>('permission_code'),
                ].join(':'),
              )
              .toList()
            ..sort(),
          assignments
              .map(
                (r) => [
                  r.read<String>('role_code'),
                  r.read<String>('scope_kind'),
                  r.read<String>('resource_id'),
                ],
              )
              .toList(),
        ]);
      }
      return WorkspaceAccess(
        name: member.single.read<String>('name'),
        roles: roles,
        farmVisibilityStamp: farmVisibilityStamp,
        permissions: grants,
        resourceKinds: resourceKinds,
        canManageMembers: manageMembers,
        canCreateMember: manageMembers && ownerGrants.contains('member.invite'),
        canRevokeMember: manageMembers && ownerGrants.contains('member.remove'),
        canPortableArchive: ownerGrants.containsAll(const [
          'producer.read',
          'plot.read',
          'crop.read',
          'activity.read',
          'inventory.read',
          'report.export',
        ]),
        producerCount: count,
        members: members,
        events: events,
        auditHasOlder: auditHasOlder,
      );
    });
    _check(current);
    return access;
  });
  Future<void> verifyWorkspaceAudit(
    String organizationId,
  ) => _exclusive(() async {
    final current = _require();
    await _db.transaction(() async {
      await _validateSessionCredential(current);
      final allowed = await _select(
        "SELECT 1 AS ok FROM organization_members m JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions rp ON rp.role_code=mr.role_code WHERE m.organization_id=? AND m.user_id=? AND m.status='active' AND o.kind='local' AND mr.role_code IN ('Owner','Administrator') AND rp.permission_code='audit.read' LIMIT 1",
        [organizationId, current.userId],
      );
      _check(current);
      if (allowed.isEmpty) throw const AuthDenied();
      final definitions = await _db.customSelect(auditDefinitionsSql).get();
      final issues = await _db
          .customSelect(
            auditVerifySql,
            variables: [Variable<String>(organizationId)],
          )
          .get();
      _check(current);
      if (!auditDefinitionsMatch(
            definitions.map((row) => row.readNullable<String>('sql')),
          ) ||
          issues.isNotEmpty) {
        throw StateError('Audit integrity failed');
      }
    });
    _check(current);
  });
  Future<int> producerCount(String organizationId) async {
    final access = await workspaceAccess(organizationId);
    final count = access.producerCount;
    if (count == null) throw const AuthDenied();
    return count;
  }

  // A page is bounded and ordered by UUID. No unrestricted detail fallback.
  static bool _resourceId(String value) => RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  ).hasMatch(value);
  Future<List<ResourceSummary>> listResources(
    String organizationId,
    ResourceKind kind, {
    String? afterId,
  }) => _exclusive(() async {
    final current = _require();
    if (!_resourceId(organizationId) ||
        (afterId != null && !_resourceId(afterId))) {
      throw const AuthDenied();
    }
    final page = await _db.transaction(() async {
      await _validateSessionCredential(current);
      final capability = await _select(resourceCapabilitySql, [
        organizationId,
        current.userId,
        kind.permission,
        kind.scope,
      ]);
      _check(current);
      if (capability.isEmpty) throw const AuthDenied();
      final rows = await _select(resourceListSql, [
        organizationId,
        kind.name,
        afterId ?? '',
        current.userId,
      ]);
      _check(current);
      return List<ResourceSummary>.unmodifiable(
        rows.map(
          (r) => ResourceSummary(r.read<String>('id'), r.read<String>('label')),
        ),
      );
    });
    _check(current);
    return page;
  });
  Future<ResourceSummary> resourceDetails(
    String organizationId,
    ResourceKind kind,
    String resourceId,
  ) => _exclusive(() async {
    final current = _require();
    if (!_resourceId(organizationId) || !_resourceId(resourceId)) {
      throw const AuthDenied();
    }
    final detail = await _db.transaction(() async {
      await _validateSessionCredential(current);
      final rows = await _select(resourceDetailSql, [
        organizationId,
        kind.name,
        resourceId,
        current.userId,
      ]);
      _check(current);
      if (rows.length != 1) throw const AuthDenied();
      return ResourceSummary(
        rows.single.read<String>('id'),
        rows.single.read<String>('label'),
      );
    });
    _check(current);
    return detail;
  });
  // Owner-only local assignment of EXISTING members/roles, not a membership
  // invitation, role change or agricultural write. Require fresh password.
  // Revalidate the actor, permission, target and resource in the write transaction.
  Future<void> setResourceAssignment({
    required String organizationId,
    required String memberId,
    required ResourceAssignmentRole role,
    required ResourceKind scope,
    required String resourceId,
    required bool grant,
    required String password,
  }) => _exclusive(() async {
    final current = _require();
    try {
      if (!_resourceId(organizationId) ||
          !_resourceId(memberId) ||
          !_resourceId(resourceId) ||
          (scope != ResourceKind.producer && scope != ResourceKind.plot)) {
        throw const AuthDenied();
      }
      await _validateSessionCredential(current);
      final managers = await _select(resourceManagerSql, [
        organizationId,
        current.userId,
        scope.permission,
      ]);
      _check(current);
      if (managers.length != 1) throw const AuthDenied();
      await _reserveAttempt();
      _check(current);
      await _reserveAccount(current.userId);
      _check(current);
      final verifier = _sessionVerifier;
      if (verifier == null || !await Passwords.verify(password, verifier)) {
        throw const AuthDenied();
      }
      _check(current);
      await _db.transaction(() async {
        await _validateSessionCredential(current);
        final actor = await _select(resourceManagerSql, [
          organizationId,
          current.userId,
          scope.permission,
        ]);
        _check(current);
        if (actor.length != 1) throw const AuthDenied();
        final target = await _select(resourceTargetSql, [
          organizationId,
          memberId,
          current.userId,
          role.code,
          scope.permission,
        ]);
        _check(current);
        if (target.length != 1) throw const AuthDenied();
        final resource = await _select(resourceActiveSql, [
          organizationId,
          scope.name,
          resourceId,
        ]);
        _check(current);
        if (resource.length != 1) throw const AuthDenied();
        final args = [
          organizationId,
          memberId,
          role.code,
          scope.name,
          resourceId,
        ];
        final present = (await _select(
          resourceAssignmentExistsSql,
          args,
        )).isNotEmpty;
        _check(current);
        if (grant == present) throw const AuthDenied();
        if (grant) {
          await _db.customStatement(resourceAssignSql, [
            ...args,
            scope == ResourceKind.producer ? resourceId : null,
            scope == ResourceKind.plot ? resourceId : null,
          ]);
        } else {
          await _db.customStatement(resourceRevokeSql, args);
        }
        _check(current);
        final event = newId();
        await _db.customStatement(
          'INSERT INTO audit_events(id,organization_id,member_id,event_code,resource_id,occurred_at) VALUES(?,?,?,?,?,?)',
          [
            event,
            organizationId,
            actor.single.read<String>('id'),
            grant
                ? 'local.resource.assignment_granted'
                : 'local.resource.assignment_revoked',
            resourceId,
            _now(),
          ],
        );
        _check(current);
        await _db.customStatement(
          'INSERT INTO resource_assignment_audit(event_id,organization_id,target_member_id,role_code,scope_kind) VALUES(?,?,?,?,?)',
          [event, organizationId, memberId, role.code, scope.name],
        );
        _check(current);
        await _db.customStatement(
          'UPDATE local_auth_guard SET failures=0,blocked_until_ms=0 WHERE id=1',
        );
        _check(current);
        await _db.customStatement(
          'UPDATE local_account_guard SET failures=0,blocked_until_ms=0 WHERE user_id=?',
          [current.userId],
        );
        _check(current);
      });
      _check(current);
    } finally {
      logout();
    }
  });

  Future<String> _memberManager(
    LocalSession current,
    String org,
    String permission,
  ) async {
    await _validateSessionCredential(current);
    final rows = await _select(memberManagerSql, [
      org,
      current.userId,
      permission,
    ]);
    _check(current);
    if (rows.length != 1) throw const AuthDenied();
    return rows.single.read<String>('id');
  }

  Future<void> _memberReauthenticate(
    LocalSession current,
    String org,
    String permission,
    String password,
  ) async {
    await _memberManager(current, org, permission);
    await _reserveAttempt();
    _check(current);
    await _reserveAccount(current.userId);
    _check(current);
    final verifier = _sessionVerifier;
    if (verifier == null || !await Passwords.verify(password, verifier)) {
      throw const AuthDenied();
    }
    _check(current);
  }

  Future<void> _memberAudit(
    LocalSession current,
    String org,
    String actor,
    String event,
    String target,
  ) async {
    await _db.customStatement(
      'INSERT INTO audit_events(id,organization_id,member_id,event_code,resource_id,occurred_at) VALUES(?,?,?,?,?,?)',
      [newId(), org, actor, event, target, _now()],
    );
    _check(current);
    await _db.customStatement(
      'UPDATE local_auth_guard SET failures=0,blocked_until_ms=0 WHERE id=1',
    );
    _check(current);
    await _db.customStatement(
      'UPDATE local_account_guard SET failures=0,blocked_until_ms=0 WHERE user_id=?',
      [current.userId],
    );
    _check(current);
  }

  Future<List<ManagedMember>> listManagedMembers(
    String org, {
    String? afterId,
  }) => _exclusive(() async {
    final current = _require();
    if (!_resourceId(org) || (afterId != null && !_resourceId(afterId))) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _memberManager(current, org, 'role.assign');
      final rows = await _select(managedMembersSql, [
        org,
        afterId ?? '',
        current.userId,
      ]);
      _check(current);
      return List<ManagedMember>.unmodifiable(
        rows.map(
          (r) => ManagedMember(
            r.read<String>('id'),
            r.read<String>('display_name'),
            r.read<String>('role_code'),
            r.read<String>('status') == 'active',
          ),
        ),
      );
    });
    _check(current);
    return result;
  });
  // Provision a NEW local account, with a password entered by the new member.
  // No lookup or takeover of an existing login; no Owner or remote role.
  Future<void> createManagedMember({
    required String org,
    required String username,
    required String displayName,
    required String memberPassword,
    required ManagedRole role,
    required String ownerPassword,
  }) => _exclusive(() async {
    final current = _require();
    try {
      final login = loginName(username), display = displayName.trim();
      if (!_resourceId(org) ||
          !validLogin(login) ||
          display.isEmpty ||
          display.length > 80 ||
          !Passwords.valid(memberPassword) ||
          memberPassword == ownerPassword) {
        throw const AuthDenied();
      }
      await _memberReauthenticate(current, org, 'member.invite', ownerPassword);
      final verifier = await Passwords.hash(memberPassword);
      _check(current);
      await _db.transaction(() async {
        final actor = await _memberManager(current, org, 'member.invite');
        if ((await _select(
          "SELECT id FROM users WHERE identity_kind='local' AND login_name=?",
          [login],
        )).isNotEmpty) {
          throw const AuthDenied();
        }
        _check(current);
        final uid = newId(), mid = newId();
        await _db.customStatement(
          "INSERT INTO users(id,display_name,login_name,identity_kind) VALUES(?,?,?,'local')",
          [uid, display, login],
        );
        _check(current);
        await _db.customStatement(
          'INSERT INTO local_credentials VALUES(?,?,?)',
          [uid, verifier, _now()],
        );
        if (credentialEnabled &&
            !await LabCredentialAnchor.enroll(uid, verifier)) {
          throw const AuthDenied();
        }
        _check(current);
        await _db.customStatement(
          "INSERT INTO organization_members VALUES(?,?,?,'active')",
          [mid, org, uid],
        );
        _check(current);
        await _db.customStatement('INSERT INTO member_roles VALUES(?,?,?)', [
          org,
          mid,
          role.code,
        ]);
        _check(current);
        await _memberAudit(current, org, actor, 'local.member.created', mid);
      });
      _check(current);
    } finally {
      logout();
    }
  });
  // Replace all non-owner roles or revoke membership. A revoked member can
  // be reactivated explicitly with a fresh role and no old assignments.
  Future<void> changeManagedMember({
    required String org,
    required String memberId,
    required ManagedRole? role,
    required String password,
  }) => _exclusive(() async {
    final current = _require();
    try {
      if (!_resourceId(org) || !_resourceId(memberId)) throw const AuthDenied();
      final permission = role == null ? 'member.remove' : 'role.assign';
      await _memberReauthenticate(current, org, permission, password);
      await _db.transaction(() async {
        final actor = await _memberManager(current, org, permission);
        final target = await _select(managedTargetSql, [
          org,
          memberId,
          current.userId,
        ]);
        _check(current);
        if (target.length != 1) throw const AuthDenied();
        final active = target.single.read<String>('status') == 'active';
        if (!active && role == null) throw const AuthDenied();
        // Reactivation also requires invitation permission, not only role.assign.
        if (!active) await _memberManager(current, org, 'member.invite');
        // Delete roles (FK cascades to scoped assignments) before any new role.
        await _db.customStatement(
          'DELETE FROM member_roles WHERE organization_id=? AND member_id=?',
          [org, memberId],
        );
        _check(current);
        await _db.customStatement(
          'UPDATE organization_members SET status=? WHERE organization_id=? AND id=?',
          [role == null ? 'revoked' : 'active', org, memberId],
        );
        _check(current);
        if (role != null) {
          await _db.customStatement('INSERT INTO member_roles VALUES(?,?,?)', [
            org,
            memberId,
            role.code,
          ]);
          _check(current);
        }
        await _memberAudit(
          current,
          org,
          actor,
          role == null
              ? 'local.member.revoked'
              : (active
                    ? 'local.member.role_changed'
                    : 'local.member.reactivated'),
          memberId,
        );
      });
      _check(current);
    } finally {
      logout();
    }
  });
  Future<List<AssignmentState>> listAssignmentStates(
    String org,
    String memberId,
    ResourceAssignmentRole role,
    ResourceKind scope, {
    String? afterId,
  }) => _exclusive(() async {
    final current = _require();
    if (!_resourceId(org) ||
        !_resourceId(memberId) ||
        (afterId != null && !_resourceId(afterId)) ||
        (scope != ResourceKind.producer && scope != ResourceKind.plot)) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _memberManager(current, org, 'role.assign');
      final manager = await _select(resourceManagerSql, [
        org,
        current.userId,
        scope.permission,
      ]);
      _check(current);
      if (manager.length != 1) throw const AuthDenied();
      final target = await _select(resourceTargetSql, [
        org,
        memberId,
        current.userId,
        role.code,
        scope.permission,
      ]);
      _check(current);
      if (target.length != 1) throw const AuthDenied();
      final rows = await _select(assignmentStatesSql, [
        memberId,
        role.code,
        org,
        scope.name,
        afterId ?? '',
      ]);
      _check(current);
      return List<AssignmentState>.unmodifiable(
        rows.map(
          (r) => AssignmentState(
            r.read<String>('id'),
            r.read<String>('label'),
            r.read<int>('assigned') == 1,
          ),
        ),
      );
    });
    _check(current);
    return result;
  });
  // Full historical AGRICULTURAL archive only. Owner + all six permissions from
  // that same role. Never access credentials or restore authorization state.
  Future<QueryRow> _portableOwner(LocalSession current, String org) async {
    if (!_resourceId(org)) throw const AuthDenied();
    await _validateSessionCredential(current);
    final rows = await _select(portableOwnerSql, [org, current.userId]);
    _check(current);
    if (rows.length != 1) throw const AuthDenied();
    return rows.single;
  }

  Future<void> _portableReauthenticate(
    LocalSession current,
    String org,
    String password,
  ) async {
    await _portableOwner(current, org);
    await _reserveAttempt();
    _check(current);
    await _reserveAccount(current.userId);
    _check(current);
    final verifier = _sessionVerifier;
    if (verifier == null || !await Passwords.verify(password, verifier)) {
      throw const AuthDenied();
    }
    _check(current);
  }

  Future<void> _portableAudit(
    LocalSession current,
    String org,
    String event,
  ) async {
    await _db.transaction(() async {
      final actor = await _portableOwner(current, org);
      await _memberAudit(current, org, actor.read<String>('id'), event, org);
    });
    _check(current);
  }

  Future<Uint8List> createPortableArchive(
    String org,
    String password,
    String phrase,
  ) => _exclusive(() async {
    final current = _require();
    try {
      if (!PortableArchive.validPassphrase(phrase) || password == phrase) {
        throw const AuthDenied();
      }
      await _portableReauthenticate(current, org, password);
      final data = await _db.transaction(() async {
        final owner = await _portableOwner(current, org);
        final tables = <String, Object?>{};
        var bytes = 0;
        for (final table in portableColumns.keys) {
          final budget = (await _select(portableBudgetSql(table), [
            org,
          ])).single;
          _check(current);
          bytes += budget.read<int>('bytes');
          if (budget.read<int>('n') > PortableArchive.maxRows ||
              bytes > PortableArchive.maxPlain) {
            throw const AuthDenied();
          }
          final rows = await _select(portableSelectSql(table), [org]);
          _check(current);
          if (rows.length > PortableArchive.maxRows) throw const AuthDenied();
          tables[table] = rows.map((r) => r.data).toList();
        }
        return <String, Object?>{
          'version': servicesEnabled ? 3 : (agricultureEnabled ? 2 : 1),
          'organization': owner.read<String>('name'),
          'created': _now(),
          'tables': tables,
        };
      });
      _check(current);
      final bytes = await PortableArchive.seal(data, phrase);
      _check(current);
      // Record authorized preparation, not external-provider save success.
      await _portableAudit(current, org, 'local.portable.prepared');
      return bytes;
    } finally {
      logout();
    }
  });
  // Decrypt into a read-only historical view. No insertion, merge, credential
  // recovery or authority from the archive. The destination owner is current.
  Future<Map<String, Object?>> inspectPortableArchive(
    String org,
    String password,
    String phrase,
    Uint8List bytes,
  ) => _exclusive(() async {
    final current = _require();
    try {
      if (!PortableArchive.validPassphrase(phrase) ||
          !PortableArchive.hasHeader(bytes)) {
        throw const AuthDenied();
      }
      await _portableReauthenticate(current, org, password);
      final data = await PortableArchive.open(bytes, phrase);
      _check(current);
      await _portableAudit(current, org, 'local.portable.inspected');
      return data;
    } catch (_) {
      logout();
      rethrow;
    }
  });
}
