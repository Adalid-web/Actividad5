import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'passwords.dart';

/// Plaintext is held temporarily; never log this object or its fields.
class RecoveryCodeIssue {
  final String code;
  final String enrollmentId;
  final String verifier;
  const RecoveryCodeIssue._(this.code, this.enrollmentId, this.verifier);
}

/// Isolated cryptographic primitive. A match is NOT authorization or a session.
/// No persistence, reset endpoint, UI, or recovery activation in this candidate.
class RecoveryCodeMaterial {
  static const _prefix = 'ASR1-';
  static final _idPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static final _base64Pattern = RegExp(r'^[A-Za-z0-9_-]{43}$');

  static bool _validId(String value) =>
      value.length == 36 && _idPattern.hasMatch(value);

  static String _encode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static List<int>? _decode(String value) {
    if (value.length != 43 || !_base64Pattern.hasMatch(value)) {
      return null;
    }
    try {
      final bytes = base64Url.decode('$value=');
      return bytes.length == 32 && _encode(bytes) == value ? bytes : null;
    } on FormatException {
      return null;
    }
  }

  static Future<List<int>> _digest(
    String accountId,
    String revision,
    String enrollmentId,
    String code,
  ) async {
    final message = utf8.encode(
      'AgroSmartAI.account.recovery.v1\n$accountId\n$revision\n$enrollmentId\n$code',
    );
    return (await Sha256().hash(message)).bytes;
  }

  /// The plaintext code must only be delivered once to an authenticated user
  /// after a future, atomic enrollment. Never log or persist it.
  static Future<RecoveryCodeIssue> issue({
    required String accountId,
    required String credentialRevision,
  }) async {
    if (!_validId(accountId) || !_validId(credentialRevision)) {
      throw ArgumentError('Invalid recovery binding');
    }
    final enrollmentId = newId();
    final code = '$_prefix${_encode(secureBytes(32))}';
    final verifier = _encode(
      await _digest(accountId, credentialRevision, enrollmentId, code),
    );
    return RecoveryCodeIssue._(code, enrollmentId, verifier);
  }

  /// The caller must supply trusted, current binding and verifier, never
  /// claimant-selected values. Consumption, throttling, rollback prevention,
  /// credential update and audit belong to a future transactional repository.
  static Future<bool> matches({
    required String accountId,
    required String credentialRevision,
    required String enrollmentId,
    required String code,
    required String verifier,
  }) async {
    if (!_validId(accountId) ||
        !_validId(credentialRevision) ||
        !_validId(enrollmentId) ||
        code.length != 48 ||
        !code.startsWith(_prefix) ||
        _decode(code.substring(_prefix.length)) == null) {
      return false;
    }
    final expected = _decode(verifier);
    if (expected == null) return false;
    final actual = await _digest(
      accountId,
      credentialRevision,
      enrollmentId,
      code,
    );
    var difference = 0;
    for (var i = 0; i < 32; i++) {
      difference |= actual[i] ^ expected[i];
    }
    return difference == 0;
  }
}
