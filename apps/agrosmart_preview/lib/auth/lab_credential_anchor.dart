// Staged QA only. Never copied into the production app.
import 'package:flutter/services.dart';
import '../build_capabilities.dart';
import 'native_credential_anchor.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

class LabCredentialAnchor {
  static const _channel = MethodChannel('com.agrosmart.securitylab/v1');
  static Future<bool> _invoke(
    String method,
    String id, [
    String? verifier,
    String? replacement,
  ]) async {
    if (!credentialEnabled) return false;
    if (defaultTargetPlatform != TargetPlatform.android) {
      return NativeCredentialAnchor.invoke(
        method,
        id,
        verifier,
        replacement: replacement,
      );
    }
    try {
      return await _channel.invokeMethod<bool>(method, {
            'id': id,
            'verifier': ?verifier,
            'replacement': ?replacement,
          }) ==
          true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> enroll(String id, String verifier) =>
      _invoke('credentialEnroll', id, verifier);
  static Future<bool> migrateLegacy(String id, String verifier) async =>
      legacyMigrationEnabled &&
      await _invoke('credentialMigrateLegacy', id, verifier);
  static Future<bool> check(String id, String verifier) =>
      _invoke('credentialCheck', id, verifier);
  static Future<bool> rotate(String id, String verifier, String replacement) =>
      _invoke('credentialRotate', id, verifier, replacement);
  static Future<bool> transition(
    String method,
    String id,
    String old,
    String replacement,
    String operation,
    String event, {
    String? payload,
    String? mac,
  }) async {
    if (!credentialEnabled) return false;
    if (defaultTargetPlatform != TargetPlatform.android) {
      return NativeCredentialAnchor.invoke(
        method,
        id,
        old,
        replacement: replacement,
        operation: operation,
        event: event,
        payload: payload,
        mac: mac,
      );
    }
    try {
      return await _channel.invokeMethod<bool>(method, {
            'id': id,
            'verifier': old,
            'replacement': replacement,
            'operation': operation,
            'event': event,
            'payload': ?payload,
            'mac': ?mac,
          }) ==
          true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> disposeFixture(String id) =>
      _invoke('credentialDisposeFixture', id);
}
