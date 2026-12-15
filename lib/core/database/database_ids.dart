import 'dart:math';

String newUuidV4() {
  final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String utcNowIso() => DateTime.now().toUtc().toIso8601String();

abstract final class SyntheticSeedIds {
  static const organization = '10000000-0000-4000-8000-000000000001';
  static const user = '10000000-0000-4000-8000-000000000002';
  static const member = '10000000-0000-4000-8000-000000000003';
  static const roleAdmin = '10000000-0000-4000-8000-000000000004';
  static const roleProducer = '10000000-0000-4000-8000-000000000005';
  static const permissionRead = '10000000-0000-4000-8000-000000000006';
  static const permissionWrite = '10000000-0000-4000-8000-000000000007';
  static const memberRole = '10000000-0000-4000-8000-000000000008';
  static const rolePermissionRead = '10000000-0000-4000-8000-000000000009';
  static const rolePermissionWrite = '10000000-0000-4000-8000-000000000010';
  static const unitKilogram = '10000000-0000-4000-8000-000000000011';
  static const unitLiter = '10000000-0000-4000-8000-000000000012';
  static const producer = '10000000-0000-4000-8000-000000000013';
  static const plot = '10000000-0000-4000-8000-000000000014';
  static const crop = '10000000-0000-4000-8000-000000000015';
  static const input = '10000000-0000-4000-8000-000000000016';
  static const activity = '10000000-0000-4000-8000-000000000017';
  static const activityInput = '10000000-0000-4000-8000-000000000018';
}
