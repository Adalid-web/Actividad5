import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import '../build_capabilities.dart';

/// Generic, opt-in reminder. Never contains a plot, account or alert type.
class PrivateReminder {
  static const _channel = MethodChannel('com.agrosmart/private_reminder_v1');
  static bool get supported =>
      libraryEnabled &&
      !kIsWeb &&
      const [
        TargetPlatform.android,
        TargetPlatform.iOS,
      ].contains(defaultTargetPlatform);
  static Future<bool> permission() async =>
      supported && await _channel.invokeMethod<bool>('permission') == true;
  static bool get multiple =>
      supported && defaultTargetPlatform == TargetPlatform.android;
  static Future<bool> schedule(
    DateTime when, {
    int slot = 0,
    int days = 0,
  }) async {
    if (!supported) return false;
    if (slot < 0 ||
        slot > 7 ||
        !const [0, 1, 7].contains(days) ||
        !multiple && (slot != 0 || days != 0)) {
      throw const FormatException('Reminder options');
    }
    final utc = when.toUtc();
    final delta = utc.difference(DateTime.now().toUtc());
    if (delta < const Duration(minutes: 1) || delta > const Duration(days: 7)) {
      throw const FormatException('Reminder date');
    }
    return await _channel.invokeMethod<bool>('schedule', {
          'utcMillis': utc.millisecondsSinceEpoch,
          if (multiple) 'slot': slot,
          if (multiple) 'days': days,
        }) ==
        true;
  }

  static Future<void> cancel({int slot = 0}) async {
    if (supported) {
      await _channel.invokeMethod<void>(
        'cancel',
        multiple ? {'slot': slot} : null,
      );
    }
  }

  static Future<void> cancelAll() async {
    if (multiple) {
      await _channel.invokeMethod<void>('cancelAll');
    } else {
      await cancel();
    }
  }
}
