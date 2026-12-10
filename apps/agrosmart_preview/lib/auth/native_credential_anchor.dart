import 'dart:convert';
import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../build_capabilities.dart';

/// One protected record per account. The existing exclusive identity file
/// lock is mandatory. OS secure storage is NOT a certified rollback-resistant
/// CAS service; this candidate must remain disabled on real accounts.
class NativeCredentialState {
  final Future<String?> Function() read;
  final Future<void> Function(String) write;
  NativeCredentialState(this.read, this.write);
  static bool id(String s) => RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  ).hasMatch(s);
  static bool hex(Object? s) =>
      s is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(s);
  static bool b64(Object? s) =>
      s is String && RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(s);
  static Future<String> _digest(List<String> items) async =>
      (await Sha256().hash(
        utf8.encode(jsonEncode(items)),
      )).bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  static Future<String> _rev(String account, String? verifier) async {
    if (verifier == null || verifier.length < 20 || verifier.length > 1024) {
      throw const FormatException();
    }
    return _digest(['AgroSmart.native.credential.v1', account, verifier]);
  }

  static Future<String> _tag(String verifier) async => base64UrlEncode(
    (await Sha256().hash(
      utf8.encode('AgroSmartAI.recovery.credential.v1\n$verifier'),
    )).bytes,
  );
  // revision, enrollment, verifier, credential tag, issuedAtMs, opaque token.
  static bool validRecovery(Object? r) =>
      r is List &&
      r.length == 6 &&
      r[0] is String &&
      id(r[0] as String) &&
      r[1] is String &&
      id(r[1] as String) &&
      b64(r[2]) &&
      r[3] is String &&
      RegExp(r'^[A-Za-z0-9_-]{43}=$').hasMatch(r[3] as String) &&
      r[4] is int &&
      (r[4] as int) > 0 &&
      hex(r[5]);
  static String recoveryPayload(String account, List<Object?> r) =>
      jsonEncode(['AgroSmart.native.recovery.v1', account, ...r.take(5)]);
  static bool same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);
  Map<String, Object?>? _record(String? raw) {
    if (raw == null) return null;
    final v = jsonDecode(raw);
    if (v is! Map<String, dynamic> || v['version'] != 1) {
      throw const FormatException('Protected state');
    }
    final r = Map<String, Object?>.from(v);
    if (r.length == 2 && hex(r['pending'])) return r;
    if (!hex(r['active']) ||
        r.keys.any(
          (k) => !const {
            'version',
            'active',
            'completed',
            'spent',
            'recovery',
          }.contains(k),
        ) ||
        r.containsKey('completed') && !hex(r['completed']) ||
        r.containsKey('spent') &&
            (!r.containsKey('completed') ||
                r['spent'] is! String ||
                !id(r['spent'] as String)) ||
        r.containsKey('recovery') && !validRecovery(r['recovery'])) {
      throw const FormatException('Protected state');
    }
    return r;
  }

  Future<bool> _replace(String? old, Map<String, Object?> record) async {
    final value = jsonEncode(record);
    if (await read() != old) return false;
    await write(value);
    return await read() == value;
  }

  Future<List<Object?>?> recovery() async {
    final r = _record(await read());
    if (r == null || !hex(r['active'])) return null;
    final value = r['recovery'];
    return value == null ? null : List<Object?>.from(value as List);
  }

  Future<bool> replaceRecovery(
    List<Object?>? expected,
    List<Object?>? next,
  ) async {
    final raw = await read(), record = _record(raw);
    if (record == null ||
        !hex(record['active']) ||
        !same(record['recovery'], expected) ||
        next != null && !validRecovery(next)) {
      return false;
    }
    if (next == null) {
      record.remove('recovery');
    } else {
      record['recovery'] = next;
    }
    return _replace(raw, record);
  }

  Future<bool> spent(String enrollment) async {
    final r = _record(await read());
    return r != null && hex(r['active']) && r['spent'] == enrollment;
  }

  Future<bool> invoke(
    String method,
    String account,
    String? verifier, {
    String? replacement,
    String? operation,
    String? event,
    String? payload,
    String? mac,
  }) async {
    if (!id(account)) return false;
    final old = await _rev(account, verifier),
        raw = await read(),
        stored = _record(raw);
    if (method == 'credentialCheck') return stored?['active'] == old;
    if (method == 'credentialEnroll') {
      return raw == null && await _replace(raw, {'version': 1, 'active': old});
    }
    if (!const [
          'credentialPrepare',
          'credentialIsPrepared',
          'credentialConsumePrepared',
          'credentialIsFinished',
          'credentialFinish',
        ].contains(method) ||
        operation == null ||
        !id(operation) ||
        !const {
          'local.account.password_changed',
          'local.account.password_recovered',
        }.contains(event)) {
      return false;
    }
    final recovered = event == 'local.account.password_recovered',
        next = await _rev(account, replacement);
    if (next == old) return false;
    final proof = await _digest([
      'AgroSmart.native.pending.v1',
      account,
      old,
      next,
      operation,
      event!,
    ]);
    final pending = <String, Object?>{'version': 1, 'pending': proof};
    final completed = <String, Object?>{
      'version': 1,
      'active': next,
      'completed': proof,
      if (recovered) 'spent': operation,
    };
    final isPending = same(stored, pending),
        isFinished = same(stored, completed);
    if (method == 'credentialIsPrepared') return isPending;
    if (method == 'credentialConsumePrepared') {
      return recovered &&
          isPending; // already consumed in the single protected write
    }
    if (method == 'credentialIsFinished') return isFinished;
    if (method == 'credentialPrepare') {
      if (isPending) return true;
      if (stored == null || stored['active'] != old) return false;
      if (recovered) {
        final r = stored['recovery'];
        if (!validRecovery(r)) return false;
        final binding = List<Object?>.from(r as List);
        final now = DateTime.now().millisecondsSinceEpoch,
            issued = binding[4] as int;
        if (binding[1] != operation ||
            binding[3] != await _tag(verifier!) ||
            payload != recoveryPayload(account, binding) ||
            mac != binding[5] ||
            now < issued ||
            now - issued >= const Duration(days: 30).inMilliseconds) {
          return false;
        }
      }
      // One write simultaneously blocks old credentials and consumes/revokes
      // the enrollment. No separate spent-state gap before SQL commit.
      return _replace(raw, pending);
    }
    return isFinished || isPending && await _replace(raw, completed);
  }
}

class NativeCredentialAnchor {
  static const _storage = FlutterSecureStorage();
  static bool _busy = false;
  static Future<T> _locked<T>(
    String id,
    Future<T> Function(NativeCredentialState) action,
  ) async {
    if (!nativeIdentityEnabled || _busy || !NativeCredentialState.id(id)) {
      throw StateError('Native credential unavailable');
    }
    _busy = true;
    try {
      final key = 'agrosmart.native.candidate.credential.v1.$id';
      return await action(
        NativeCredentialState(
          () => _storage.read(key: key),
          (value) => _storage.write(key: key, value: value),
        ),
      );
    } finally {
      _busy = false;
    }
  }

  static Future<bool> invoke(
    String method,
    String id,
    String? verifier, {
    String? replacement,
    String? operation,
    String? event,
    String? payload,
    String? mac,
  }) async {
    try {
      return await _locked(
        id,
        (s) => s.invoke(
          method,
          id,
          verifier,
          replacement: replacement,
          operation: operation,
          event: event,
          payload: payload,
          mac: mac,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  static Future<List<Object?>?> readRecovery(String id) =>
      _locked(id, (s) => s.recovery());
  static Future<bool> replaceRecovery(
    String id,
    List<Object?>? expected,
    List<Object?>? next,
  ) => _locked(id, (s) => s.replaceRecovery(expected, next));
  static Future<bool> recoverySpent(String id, String enrollment) =>
      _locked(id, (s) => s.spent(enrollment));
}
