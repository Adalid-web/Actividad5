import 'dart:convert';
import 'package:cryptography/cryptography.dart' show SecretKeyData;
import 'package:cryptography/dart.dart' show DartHmac;
import 'package:sqlite3/sqlite3.dart' as sqlite;

// Domain-separated MAC key derived from the existing random device DB secret.
// This is local tamper evidence, NOT a trusted external freshness anchor.
void registerAuditMac(
  sqlite.Database db,
  String databaseKey, {
  bool readOnly = false,
}) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(databaseKey)) {
    throw StateError('Audit key unavailable');
  }
  final bytes = List<int>.generate(
    32,
    (i) => int.parse(databaseKey.substring(i * 2, i * 2 + 2), radix: 16),
  );
  final hmac = DartHmac.sha256();
  final key = SecretKeyData(
    hmac
        .calculateMacSync(
          utf8.encode('AgroSmart/audit/v5/key'),
          secretKeyData: SecretKeyData(bytes),
          nonce: const [],
        )
        .bytes,
  );
  db.createFunction(
    functionName: 'agro_audit_mac',
    deterministic: true,
    directOnly: readOnly,
    function: (args) {
      if (!((args.length == 10 && args[0] == 'event') ||
              (args.length == 7 && args[0] == 'assignment')) ||
          args.any(
            (value) => value != null && value is! String && value is! int,
          )) {
        throw ArgumentError('Invalid audit input');
      }
      final data = utf8.encode(jsonEncode(args.toList(growable: false)));
      final mac = hmac.calculateMacSync(
        data,
        secretKeyData: key,
        nonce: const [],
      );
      return mac.bytes
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
    },
  );
}
