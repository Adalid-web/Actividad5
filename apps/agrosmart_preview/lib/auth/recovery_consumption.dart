import 'recovery_code.dart';

/// Internal trusted identity context, never assembled from form fields.
class RecoveryBinding {
  final String accountId;
  final String credentialRevision;
  final String enrollmentId;
  final String verifier;
  const RecoveryBinding({
    required this.accountId,
    required this.credentialRevision,
    required this.enrollmentId,
    required this.verifier,
  });
}

/// Contract for an independently maintained anchor. A successful return must
/// mean a durable, atomic compare-and-consume of the exact active binding.
/// Missing, spent, revoked or mismatched bindings must never be recreated.
abstract interface class RecoveryAnchorStore {
  Future<bool> consume(RecoveryBinding expected);
}

/// Experimental reservation only. Not a reset authorization or session.
/// A future integration must check current enabled account/revision again
/// inside its credential-update transaction, enforce attempt limits, and
/// never undo a reservation after a failed/interrupted credential update.
class RecoveryConsumption {
  final RecoveryAnchorStore _anchor;
  const RecoveryConsumption(this._anchor);

  Future<bool> reserve(RecoveryBinding trustedBinding, String code) async {
    try {
      final matches = await RecoveryCodeMaterial.matches(
        accountId: trustedBinding.accountId,
        credentialRevision: trustedBinding.credentialRevision,
        enrollmentId: trustedBinding.enrollmentId,
        code: code,
        verifier: trustedBinding.verifier,
      );
      if (!matches) return false;
      return await _anchor.consume(trustedBinding);
    } on Exception {
      return false;
    } on StateError {
      return false;
    }
  }
}

/// Prototype SQL for a separate QA anchor database only. No production
/// migration or anchor creation/reconciliation from restored identity data.
/// This SQL is durable but NOT resistant to rollback of the anchor itself.
const recoveryAnchorSchema = '''
CREATE TABLE recovery_anchor (
  account_id TEXT PRIMARY KEY NOT NULL,
  credential_revision TEXT NOT NULL,
  enrollment_id TEXT NOT NULL UNIQUE,
  verifier TEXT NOT NULL CHECK(length(verifier) = 43),
  spent INTEGER NOT NULL DEFAULT 0 CHECK(spent IN (0, 1))
) STRICT
''';

const recoveryAnchorConsumeSql = '''
UPDATE recovery_anchor SET spent = 1
WHERE account_id = ? AND credential_revision = ? AND enrollment_id = ?
  AND verifier = ? AND spent = 0
''';
