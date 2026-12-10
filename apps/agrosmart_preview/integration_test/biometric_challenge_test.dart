import 'dart:convert';

import 'package:agrosmart_preview/auth/biometric_challenge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

BiometricBinding binding({
  String account = 'qa-a',
  String revision = 'rev-a',
  String key = 'key-a',
  int epoch = 1,
  BiometricPurpose purpose = BiometricPurpose.unlock,
}) => BiometricBinding(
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
  setUp(() {
    now = const Duration(seconds: 1);
    gate = BiometricChallengeGate.forTesting(() => now);
  });

  testWidgets('One use only; payload encodes complete binding', (tester) async {
    final challenge = gate.issue(binding());
    final payload = gate.takeForVerification(challenge, binding());
    expect(payload, isNotNull);
    final fields = jsonDecode(utf8.decode(payload!)) as List<dynamic>;
    expect(fields.take(6), ['AgroSmartAI.biometric.challenge.v1', 'unlock',
      'qa-a', 'rev-a', 'key-a', 1]);
    expect(base64Url.decode(fields[6] as String), hasLength(32));
    expect(gate.takeForVerification(challenge, binding()), isNull);
  });

  testWidgets('Fresh challenge replaces prior request', (tester) async {
    final first = gate.issue(binding());
    final second = gate.issue(binding());
    expect(second.payload, isNot(equals(first.payload)));
    expect(gate.takeForVerification(first, binding()), isNull);
    expect(gate.takeForVerification(second, binding()), isNotNull);
  });

  testWidgets('Exact expiry and monotonic regression deny permanently', (tester) async {
    final first = gate.issue(binding());
    now += const Duration(seconds: 30);
    expect(gate.takeForVerification(first, binding()), isNull);
    now = const Duration(seconds: 1);
    expect(gate.takeForVerification(first, binding()), isNull);
    final second = gate.issue(binding());
    now = Duration.zero;
    expect(gate.takeForVerification(second, binding()), isNull);
    now = const Duration(seconds: 1);
    expect(gate.takeForVerification(second, binding()), isNull);
    final third = gate.issue(binding());
    now += const Duration(milliseconds: 29999);
    expect(gate.takeForVerification(third, binding()), isNotNull);
  });

  testWidgets('Account mismatch consumes request', (tester) async {
    final challenge = gate.issue(binding());
    expect(gate.takeForVerification(challenge, binding(account: 'qa-b')), isNull);
    expect(gate.takeForVerification(challenge, binding()), isNull);
  });

  testWidgets('Credential revision and key mismatch deny', (tester) async {
    final first = gate.issue(binding());
    expect(gate.takeForVerification(first, binding(revision: 'rev-b')), isNull);
    final second = gate.issue(binding());
    expect(gate.takeForVerification(second, binding(key: 'key-b')), isNull);
  });

  testWidgets('Purpose and session epoch mismatch deny', (tester) async {
    final first = gate.issue(binding());
    expect(gate.takeForVerification(first, binding(purpose: BiometricPurpose.enrollment)), isNull);
    final second = gate.issue(binding());
    expect(gate.takeForVerification(second, binding(epoch: 2)), isNull);
  });

  testWidgets('Cancellation and foreign gate deny late callback', (tester) async {
    final first = gate.issue(binding());
    gate.cancel();
    expect(gate.takeForVerification(first, binding()), isNull);
    final other = BiometricChallengeGate.forTesting(() => now);
    final second = other.issue(binding());
    expect(gate.takeForVerification(second, binding()), isNull);
    expect(other.takeForVerification(second, binding()), isNotNull);
  });

  testWidgets('Invalid binding revokes previous request', (tester) async {
    final first = gate.issue(binding());
    expect(() => gate.issue(binding(account: '')), throwsArgumentError);
    expect(gate.takeForVerification(first, binding()), isNull);
    expect(() => gate.issue(binding(epoch: -1)), throwsArgumentError);
  });

  testWidgets('Production constructor generates one-use random challenges', (tester) async {
    final production = BiometricChallengeGate();
    final nonces = <String>{};
    for (var i = 0; i < 32; i++) {
      final challenge = production.issue(binding());
      final fields = jsonDecode(utf8.decode(challenge.payload)) as List<dynamic>;
      nonces.add(fields[6] as String);
      expect(production.takeForVerification(challenge, binding()), isNotNull);
      expect(production.takeForVerification(challenge, binding()), isNull);
    }
    expect(nonces, hasLength(32));
  });
}
