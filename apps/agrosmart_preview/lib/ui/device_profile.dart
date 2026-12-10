import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// No identifiers, GPS, storage contents or device fingerprint are collected.
/// Profiles affect presentation only; they never bypass an access gate.
enum FarmPerformanceProfile { light, balanced, advanced }

final class FarmDeviceProfile {
  final bool tv, lowRam;
  final int memoryClassMiB;
  const FarmDeviceProfile({
    required this.tv,
    required this.lowRam,
    required this.memoryClassMiB,
  });
  static const fallback = FarmDeviceProfile(
    tv: false,
    lowRam: true,
    memoryClassMiB: 0,
  );
  FarmPerformanceProfile get suggested => lowRam || memoryClassMiB < 128
      ? FarmPerformanceProfile.light
      : memoryClassMiB >= 256
      ? FarmPerformanceProfile.advanced
      : FarmPerformanceProfile.balanced;
  static Future<FarmDeviceProfile> read() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return fallback;
    }
    try {
      final info = await const MethodChannel(
        'com.agrosmart/device_profile_v1',
      ).invokeMapMethod<String, Object?>('read');
      if (info == null ||
          info.length != 3 ||
          info['tv'] is! bool ||
          info['lowRam'] is! bool ||
          info['memoryClassMiB'] is! int) {
        return fallback;
      }
      final memory = info['memoryClassMiB'] as int;
      if (memory < 16 || memory > 8192) return fallback;
      return FarmDeviceProfile(
        tv: info['tv'] as bool,
        lowRam: info['lowRam'] as bool,
        memoryClassMiB: memory,
      );
    } catch (_) {
      return fallback;
    }
  }
}
