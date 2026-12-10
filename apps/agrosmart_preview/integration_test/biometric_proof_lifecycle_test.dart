import 'dart:async';

import 'package:agrosmart_preview/auth/biometric_challenge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

BiometricBinding binding({String account = 'qa-a', String revision = 'rev-a',
  String key = 'key-a', int epoch = 1,
  BiometricPurpose purpose = BiometricPurpose.unlock}) => BiometricBinding(
  accountId: account,
  credentialRevision: revision,
  keyId: key,
  sessionEpoch: epoch,
  purpose: purpose,
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Duration now;
  late BiometricChallengeGate gate;
  late BiometricBinding? current;
  setUp(() {
    now = const Duration(seconds: 1);
    gate = BiometricChallengeGate.forTesting(() => now);
    current = binding();
  });

  // Synthetic verifier outcomes exercise the lifecycle only; no hardware,
  // signature or authentication success is claimed by these tests.
  testWidgets('Current proof accepted for decision once, immutable payload', (tester) async {
    final challenge = gate.issue(binding());
    var calls = 0;
    Future<bool> verify(List<int> payload) async {
      calls++;
      expect(payload, challenge.payload);
      expect(() => payload[0] = 0, throwsUnsupportedError);
      return true;
    }
    expect(await gate.verifyForDecision(challenge,
      readCurrent: () => current, verifySignature: verify), isTrue);
    expect(await gate.verifyForDecision(challenge,
      readCurrent: () => current, verifySignature: verify), isFalse);
    expect(calls, 1);
  });

  testWidgets('False proof and verifier failure consume request', (tester) async {
    final first = gate.issue(binding());
    expect(await gate.verifyForDecision(first,
      readCurrent: () => current, verifySignature: (_) async => false), isFalse);
    expect(await gate.verifyForDecision(first,
      readCurrent: () => current, verifySignature: (_) async => true), isFalse);
    final second = gate.issue(binding());
    expect(await gate.verifyForDecision(second,
      readCurrent: () => current,
      verifySignature: (_) async => throw StateError('Synthetic failure')), isFalse);
    expect(await gate.verifyForDecision(second,
      readCurrent: () => current, verifySignature: (_) async => true), isFalse);
  });

  testWidgets('Ineligible state denies before signature work', (tester) async {
    final challenge = gate.issue(binding());
    current = null;
    var calls = 0;
    expect(await gate.verifyForDecision(challenge,
      readCurrent: () => current, verifySignature: (_) async {
        calls++;
        return true;
      }), isFalse);
    expect(calls, 0);
  });

  testWidgets('Cancellation and duplicate calls reject pending proof', (tester) async {
    final challenge = gate.issue(binding());
    final signature = Completer<bool>();
    final pending = gate.verifyForDecision(challenge,
      readCurrent: () => current, verifySignature: (_) => signature.future);
    expect(await gate.verifyForDecision(challenge,
      readCurrent: () => current, verifySignature: (_) async => true), isFalse);
    gate.cancel();
    signature.complete(true);
    expect(await pending, isFalse);
  });

  testWidgets('New request survives stale verification completion', (tester) async {
    final old = gate.issue(binding());
    final oldSignature = Completer<bool>();
    final oldResult = gate.verifyForDecision(old,
      readCurrent: () => current, verifySignature: (_) => oldSignature.future);
    final fresh = gate.issue(binding());
    final freshSignature = Completer<bool>();
    final freshResult = gate.verifyForDecision(fresh,
      readCurrent: () => current, verifySignature: (_) => freshSignature.future);
    oldSignature.complete(true);
    expect(await oldResult, isFalse);
    freshSignature.complete(true);
    expect(await freshResult, isTrue);
  });

  testWidgets('Expiry at completion and clock regression deny', (tester) async {
    final first = gate.issue(binding());
    final sig1 = Completer<bool>();
    final result1 = gate.verifyForDecision(first,
      readCurrent: () => current, verifySignature: (_) => sig1.future);
    now += const Duration(seconds: 30);
    sig1.complete(true);
    expect(await result1, isFalse);
    now = const Duration(seconds: 1);
    final second = gate.issue(binding());
    now += const Duration(seconds: 5);
    final sig2 = Completer<bool>();
    final result2 = gate.verifyForDecision(second,
      readCurrent: () => current, verifySignature: (_) => sig2.future);
    now -= const Duration(seconds: 1);
    sig2.complete(true);
    expect(await result2, isFalse);
  });

  testWidgets('Changed account, credential, key, epoch, purpose or revoked state deny', (tester) async {
    final changes = <BiometricBinding?>[
      binding(account: 'qa-b'), binding(revision: 'rev-b'), binding(key: 'key-b'),
      binding(epoch: 2), binding(purpose: BiometricPurpose.enrollment), null,
    ];
    for (final changed in changes) {
      current = binding();
      final challenge = gate.issue(binding());
      final sig = Completer<bool>();
      final result = gate.verifyForDecision(challenge,
        readCurrent: () => current, verifySignature: (_) => sig.future);
      current = changed;
      sig.complete(true);
      expect(await result, isFalse);
    }
  });

  testWidgets('Final trusted state failure or cancellation denies proof', (tester) async {
    final first = gate.issue(binding());
    var reads = 0;
    expect(await gate.verifyForDecision(first, readCurrent: () {
      if (++reads == 2) {
        throw StateError('Synthetic repository unavailable');
      }
      return current;
    }, verifySignature: (_) async => true), isFalse);
    final second = gate.issue(binding());
    reads = 0;
    expect(await gate.verifyForDecision(second, readCurrent: () {
      if (++reads == 2) {
        gate.cancel();
      }
      return current;
    }, verifySignature: (_) async => true), isFalse);
  });
}
