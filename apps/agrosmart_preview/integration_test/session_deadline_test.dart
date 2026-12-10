import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final issued = DateTime.utc(2026, 12, 4, 12);
  DateTime at(Duration elapsed) => issued.add(elapsed);

  testWidgets('Exact idle boundary and no revival by late activity', (tester) async {
    final policy = SessionDeadline(issued);
    const before = Duration(minutes: 1, seconds: 59, milliseconds: 999);
    const boundary = Duration(minutes: 2);
    expect(policy.isActive(before, at(before)), isTrue);
    expect(policy.isActive(boundary, at(boundary)), isFalse);
    expect(policy.recordActivity(boundary, at(boundary)), isFalse);
  });

  testWidgets('Passive polling cannot renew the idle deadline', (tester) async {
    final policy = SessionDeadline(issued);
    for (var i = 1; i < 120; i++) {
      final elapsed = Duration(seconds: i);
      expect(policy.isActive(elapsed, at(elapsed)), isTrue);
    }
    const end = Duration(minutes: 2);
    expect(policy.isActive(end, at(end)), isFalse);
  });

  testWidgets('Activity renews idle but not absolute deadline', (tester) async {
    final policy = SessionDeadline(issued);
    for (var i = 1; i < 60; i++) {
      final elapsed = Duration(minutes: i);
      expect(policy.recordActivity(elapsed, at(elapsed)), isTrue);
    }
    const before = Duration(minutes: 59, seconds: 59, milliseconds: 999);
    const end = Duration(hours: 1);
    expect(policy.recordActivity(before, at(before)), isTrue);
    expect(policy.expiresAt, at(end));
    expect(policy.isActive(end, at(end)), isFalse);
    expect(policy.recordActivity(end, at(end)), isFalse);
  });

  testWidgets('Wall-clock rollback cannot extend monotonic absolute limit', (tester) async {
    final policy = SessionDeadline(issued);
    final rolledBack = issued.subtract(const Duration(hours: 1));
    for (var i = 1; i < 60; i++) {
      expect(policy.recordActivity(Duration(minutes: i), rolledBack), isTrue);
    }
    expect(policy.isActive(const Duration(hours: 1), rolledBack), isFalse);
  });

  testWidgets('Observed wall-clock expiry stays expired after rollback', (tester) async {
    final policy = SessionDeadline(issued);
    const elapsed = Duration(seconds: 20);
    expect(policy.isActive(elapsed, issued.add(const Duration(hours: 1))), isFalse);
    expect(policy.isActive(elapsed, at(elapsed)), isFalse);
    expect(policy.recordActivity(elapsed, at(elapsed)), isFalse);
  });

  testWidgets('Invalid monotonic regression fails closed', (tester) async {
    final policy = SessionDeadline(issued);
    const elapsed = Duration(seconds: 30);
    expect(policy.recordActivity(elapsed, at(elapsed)), isTrue);
    expect(policy.isActive(const Duration(seconds: 29), at(elapsed)), isFalse);
    expect(policy.isActive(elapsed, at(elapsed)), isFalse);
  });

  testWidgets('Production session starts active with strict limits', (tester) async {
    final session = LocalSession('qa-synthetic', 'QA only');
    expect(LocalSession.idleTimeout, const Duration(minutes: 2));
    expect(LocalSession.absoluteTimeout, const Duration(hours: 1));
    expect(session.active, isTrue);
    session.touch();
    expect(session.active, isTrue);
  });
}
