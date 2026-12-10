import 'dart:convert';
import 'dart:math';

/// Preparation only: this gate never verifies a signature or creates a session.
enum BiometricPurpose { enrollment, unlock }

class BiometricBinding {
  const BiometricBinding({
    required this.accountId,
    required this.credentialRevision,
    required this.keyId,
    required this.sessionEpoch,
    required this.purpose,
  });

  final String accountId;
  final String credentialRevision;
  final String keyId;
  final int sessionEpoch;
  final BiometricPurpose purpose;

  bool get _valid =>
      accountId.isNotEmpty &&
      credentialRevision.isNotEmpty &&
      keyId.isNotEmpty &&
      sessionEpoch >= 0;

  bool _matches(BiometricBinding other) =>
      accountId == other.accountId &&
      credentialRevision == other.credentialRevision &&
      keyId == other.keyId &&
      sessionEpoch == other.sessionEpoch &&
      purpose == other.purpose;
}

class BiometricChallenge {
  BiometricChallenge._(this.binding, this._nonce, this._issuedAt);

  final BiometricBinding binding;
  final String _nonce;
  final Duration _issuedAt;

  /// Ordered, versioned UTF-8 payload; revision must be an opaque identifier,
  /// never a password, password hash, private key or other secret.
  List<int> get payload => utf8.encode(
    jsonEncode([
      'AgroSmartAI.biometric.challenge.v1',
      binding.purpose.name,
      binding.accountId,
      binding.credentialRevision,
      binding.keyId,
      binding.sessionEpoch,
      _nonce,
    ]),
  );
}

class BiometricChallengeGate {
  BiometricChallengeGate() : _now = _monotonicClock();

  /// Deterministic clock for tests only. No platform or UI integration yet.
  BiometricChallengeGate.forTesting(this._now);

  static const lifetime = Duration(seconds: 30);
  final Duration Function() _now;
  BiometricChallenge? _pending;
  BiometricChallenge? _verifying;

  static Duration Function() _monotonicClock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  BiometricChallenge issue(BiometricBinding binding) {
    cancel();
    if (!binding._valid) {
      throw ArgumentError('Invalid biometric binding.');
    }
    final now = _now();
    if (now.isNegative) {
      throw StateError('Invalid monotonic clock.');
    }
    final random = Random.secure();
    final nonce = base64UrlEncode(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    final challenge = BiometricChallenge._(binding, nonce, now);
    _pending = challenge;
    return challenge;
  }

  void cancel() {
    _pending = null;
    _verifying = null;
  }

  /// Isolated proof lifecycle, not an authentication or authorization API.
  /// [readCurrent] must read trusted account/key/credential/lifecycle state and
  /// return null when unavailable, revoked, disabled, or not in the foreground.
  /// [verifySignature] must verify the signed payload against the trusted
  /// enrolled public key, NOT a sensor success flag or caller-supplied key.
  /// The future repository must cancel on every security state transition,
  /// and still revalidate atomically at the point of granting a session.
  /// No production caller or enrolled key store is provided in this candidate.
  Future<bool> verifyForDecision(
    BiometricChallenge challenge, {
    required BiometricBinding? Function() readCurrent,
    required Future<bool> Function(List<int>) verifySignature,
  }) async {
    if (!identical(_pending, challenge)) {
      return false;
    }
    // Consume before any callback or await; no second verification can start.
    _pending = null;
    _verifying = challenge;
    try {
      final startedAt = _now();
      final initial = readCurrent();
      final beforeVerify = _now();
      if (!identical(_verifying, challenge) ||
          startedAt < challenge._issuedAt ||
          beforeVerify < startedAt ||
          beforeVerify - challenge._issuedAt >= lifetime ||
          initial == null ||
          !initial._valid ||
          !challenge.binding._matches(initial)) {
        return false;
      }
      if (!await verifySignature(List<int>.unmodifiable(challenge.payload))) {
        return false;
      }
      final afterVerify = _now();
      if (!identical(_verifying, challenge) ||
          afterVerify < beforeVerify ||
          afterVerify - challenge._issuedAt >= lifetime) {
        return false;
      }
      final current = readCurrent();
      final finishedAt = _now();
      return identical(_verifying, challenge) &&
          current != null &&
          current._valid &&
          challenge.binding._matches(current) &&
          finishedAt >= afterVerify &&
          finishedAt - challenge._issuedAt < lifetime;
    } catch (_) {
      // Unavailable trusted state, verifier or clock must fail closed.
      return false;
    } finally {
      // A late completion cannot clear a newer operation.
      if (identical(_verifying, challenge)) {
        _verifying = null;
      }
    }
  }

  /// Reserves the exact pending request for a single verification attempt.
  /// A non-null payload is NOT authentication, authorization, or proof of key
  /// possession. A future verifier must check a signature with the enrolled
  /// key and revalidate expiry, binding, account and lifecycle after awaits.
  List<int>? takeForVerification(
    BiometricChallenge challenge,
    BiometricBinding current,
  ) {
    if (!identical(_pending, challenge)) {
      return null;
    }
    cancel();
    final age = _now() - challenge._issuedAt;
    if (age.isNegative ||
        age >= lifetime ||
        !current._valid ||
        !challenge.binding._matches(current)) {
      return null;
    }
    return challenge.payload;
  }
}
