import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.agrosmart.qa/biometric_native_v1');

  testWidgets('Native ECDSA P-256 verifier passes seven synthetic checks', (tester) async {
    final result = await channel.invokeMapMethod<String, bool>('proofChecks');
    expect(result, {
      'validProof': true,
      'wrongKeyRejected': true,
      'alteredPayloadRejected': true,
      'malformedProofRejected': true,
      'wrongCurveRejected': true,
      'emptyPayloadRejected': true,
      'oversizedInputRejected': true,
    });
  });

  testWidgets('Keystore probe denies use or reports unavailable capability', (tester) async {
    final outcome = await channel.invokeMethod<String>('keyProbe');
    debugPrint('QA Keystore probe outcome: $outcome');
    const prefix = 'key_policy_rejected:';
    if (outcome != null && outcome.startsWith(prefix)) {
      const allowedReasons = {
        'missing_private_key',
        'exportable_private_key',
        'secure_hardware_level',
        'key_origin',
        'key_size',
        'key_purpose',
        'digest_policy',
        'authentication_required',
        'hardware_authentication_enforcement',
        'strong_biometric_only',
        'authentication_per_use',
        'enrollment_invalidation',
      };
      final reasons = outcome.substring(prefix.length).split(',');
      expect(reasons, isNotEmpty);
      expect(reasons.every(allowedReasons.contains), isTrue);
      expect(reasons.toSet().length, reasons.length);
      debugPrint('QA policy rejection reasons: ${reasons.join(', ')}');
    } else {
      expect(outcome, isIn([
        'unsupported_api',
        'no_secure_lock',
        'strong_biometric_unavailable',
        'unauthenticated_signing_denied',
      ]));
    }
    if (outcome != 'unauthenticated_signing_denied') {
      debugPrint('QA: actual auth-per-use signing denial not exercised.');
    }
    debugPrint('QA: no positive biometric authentication or physical hardware attestation tested.');
  });

  testWidgets('Native QA bridge refuses signing requests and arbitrary arguments', (tester) async {
    await expectLater(
      channel.invokeMethod<void>('sign'),
      throwsA(isA<MissingPluginException>()),
    );
    await expectLater(
      channel.invokeMethod<void>('keyProbe', {'alias': 'qa-forbidden'}),
      throwsA(isA<PlatformException>().having(
        (error) => error.code, 'code', 'invalid_arguments',
      )),
    );
  });
}
