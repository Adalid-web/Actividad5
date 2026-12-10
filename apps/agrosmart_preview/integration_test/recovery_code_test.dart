import 'dart:convert';

import 'package:agrosmart_preview/auth/recovery_code.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const account = '12345678-1234-4234-8234-123456789abc';
const revision = '22345678-1234-4234-8234-123456789abc';
const enrollment = '32345678-1234-4234-8234-123456789abc';
// Public synthetic vector: bytes 0 through 31, NEVER a real recovery code.
const vectorCode = 'ASR1-AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
const vectorVerifier = 'ML3GrTJcIgHwgXd-RIJIHDwOK8Mu_ZhWmtPd1XKWZ6w';

Future<bool> check({
  String accountId = account,
  String credentialRevision = revision,
  String enrollmentId = enrollment,
  String code = vectorCode,
  String verifier = vectorVerifier,
}) => RecoveryCodeMaterial.matches(
  accountId: accountId,
  credentialRevision: credentialRevision,
  enrollmentId: enrollmentId,
  code: code,
  verifier: verifier,
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Independent SHA256 test vector matches', (tester) async {
    expect(await check(), isTrue);
  });

  testWidgets('Generated code round trip and canonical size', (tester) async {
    final issued = await RecoveryCodeMaterial.issue(
      accountId: account, credentialRevision: revision,
    );
    expect(issued.code.length, 48);
    expect(base64Url.decode('${issued.code.substring(5)}=').length, 32);
    expect(await check(code: issued.code, enrollmentId: issued.enrollmentId,
      verifier: issued.verifier), isTrue);
    expect(issued.toString().contains(issued.code), isFalse);
  });

  testWidgets('Wrong account, revision or enrollment rejected', (tester) async {
    expect(await check(accountId: revision), isFalse);
    expect(await check(credentialRevision: account), isFalse);
    expect(await check(enrollmentId: account), isFalse);
  });

  testWidgets('Modified code and verifier rejected', (tester) async {
    expect(await check(code: 'ASR1-B${vectorCode.substring(6)}'), isFalse);
    expect(await check(verifier: 'A${vectorVerifier.substring(1)}'), isFalse);
  });

  testWidgets('Malformed codes including noncanonical aliases rejected', (tester) async {
    final alias = '${vectorCode.substring(0, 47)}9';
    for (final invalid in ['', '$vectorCode=', '$vectorCode\n',
      ' $vectorCode', vectorCode.toLowerCase(), alias,
      'ASR1-${List.filled(10000, 'A').join()}']) {
      expect(await check(code: invalid), isFalse);
    }
  });

  testWidgets('Malformed verifier and context rejected', (tester) async {
    for (final invalid in ['', '$vectorVerifier=', '$vectorVerifier\n',
      'not-a-verifier']) {
      expect(await check(verifier: invalid), isFalse);
    }
    expect(await check(accountId: '$account\n'), isFalse);
    expect(await check(credentialRevision: 'invalid'), isFalse);
    expect(await check(enrollmentId: ''), isFalse);
    await expectLater(RecoveryCodeMaterial.issue(accountId: '',
      credentialRevision: revision), throwsArgumentError);
  });

  testWidgets('Separate enrollments do not share recovery material', (tester) async {
    final first = await RecoveryCodeMaterial.issue(
      accountId: account, credentialRevision: revision,
    );
    final second = await RecoveryCodeMaterial.issue(
      accountId: account, credentialRevision: revision,
    );
    expect(first.enrollmentId == second.enrollmentId, isFalse);
    expect(first.code == second.code, isFalse);
    expect(await check(code: first.code, enrollmentId: second.enrollmentId,
      verifier: second.verifier), isFalse);
  });
}
