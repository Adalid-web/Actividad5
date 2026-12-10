import 'credential_recovery_protocol.dart';
import 'credential_rotation.dart';
import 'native_credential_anchor.dart';
import 'passwords.dart';
import 'recovery_consumption.dart';

/// Adapter to the existing code issue/verify/rate-limit/rotation protocol.
/// Only the blocked non-Android QA identity candidate may construct it.
class NativeRecoveryRegistry implements RotationRecoveryRegistry {
  final Map<String, List<Object?>> _observed = {};
  RecoveryEnrollment _decode(String id, List<Object?> raw) =>
      RecoveryEnrollment(
        RecoveryBinding(
          accountId: id,
          credentialRevision: raw[0] as String,
          enrollmentId: raw[1] as String,
          verifier: raw[2] as String,
        ),
        raw[3] as String,
        raw[4] as int,
      );
  bool _same(RecoveryBinding expected, RecoveryBinding actual) =>
      expected.accountId == actual.accountId &&
      expected.credentialRevision == actual.credentialRevision &&
      expected.enrollmentId == actual.enrollmentId &&
      expected.verifier == actual.verifier;
  @override
  Future<RecoveryEnrollment?> read(String accountId) async {
    final value = await NativeCredentialAnchor.readRecovery(accountId);
    if (value == null) {
      _observed.remove(accountId);
      return null;
    }
    _observed[accountId] = value;
    return _decode(accountId, value);
  }

  @override
  Future<bool> replace(
    RecoveryEnrollment? previous,
    RecoveryEnrollment next,
  ) async {
    final b = next.binding, old = _observed[b.accountId];
    if ((old == null) != (previous == null) ||
        old != null &&
            (!_same(previous!.binding, _decode(b.accountId, old).binding) ||
                previous.credentialTag != old[3] ||
                previous.issuedAtMs != old[4])) {
      return false;
    }
    final value = <Object?>[
      b.credentialRevision,
      b.enrollmentId,
      b.verifier,
      next.credentialTag,
      next.issuedAtMs,
      secureBytes(32).map((x) => x.toRadixString(16).padLeft(2, '0')).join(),
    ];
    if (!await NativeCredentialAnchor.replaceRecovery(
      b.accountId,
      old,
      value,
    )) {
      return false;
    }
    _observed[b.accountId] = value;
    return true;
  }

  @override
  RecoveryRotationProof? rotationProof(RecoveryBinding expected) {
    final raw = _observed[expected.accountId];
    if (raw == null ||
        !_same(expected, _decode(expected.accountId, raw).binding)) {
      return null;
    }
    return RecoveryRotationProof(
      expected.enrollmentId,
      NativeCredentialState.recoveryPayload(expected.accountId, raw),
      raw[5] as String,
    );
  }

  @override
  Future<bool> consume(RecoveryBinding expected) async {
    final raw = _observed[expected.accountId];
    if (raw == null ||
        !_same(expected, _decode(expected.accountId, raw).binding)) {
      return false;
    }
    if (!await NativeCredentialAnchor.replaceRecovery(
      expected.accountId,
      raw,
      null,
    )) {
      return false;
    }
    _observed.remove(expected.accountId);
    return true;
  }

  @override
  Future<bool> markSpentAfterRotation(RecoveryBinding expected) async {
    final ok = await NativeCredentialAnchor.recoverySpent(
      expected.accountId,
      expected.enrollmentId,
    );
    if (ok) _observed.remove(expected.accountId);
    return ok;
  }
}
