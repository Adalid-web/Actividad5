import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'package:cryptography/cryptography.dart';

List<int> secureBytes(int size) {
  final random = Random.secure();
  return List.generate(size, (_) => random.nextInt(256));
}

String newId() {
  final b = secureBytes(16);
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class Passwords {
  static const prefix = r'$argon2id$v=19$m=19456,t=2,p=1$';
  static String _encode(List<int> bytes) =>
      base64.encode(bytes).replaceAll('=', '');
  static List<int> _decode(String s) => base64.decode(base64.normalize(s));
  static Future<List<int>> _derive(String password, List<int> salt) =>
      Isolate.run(() async {
        final key = await Argon2id(
          memory: 19456,
          iterations: 2,
          parallelism: 1,
          hashLength: 32,
        ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
        return key.extractBytes();
      });
  static bool valid(String password) =>
      password.runes.length >= 15 &&
      password.runes.length <= 128 &&
      utf8.encode(password).length <= 512;
  static Future<String> hash(String password) async {
    if (!valid(password)) throw ArgumentError('Invalid password length');
    final salt = secureBytes(16);
    return '$prefix${_encode(salt)}\$${_encode(await _derive(password, salt))}';
  }

  static Future<bool> verify(String password, String? verifier) async {
    if (utf8.encode(password).length > 512) return false;
    // A missing or invalid verifier still performs a full KDF. Never trust arbitrary cost fields.
    var salt = secureBytes(16);
    var expected = List<int>.filled(32, 0);
    var validFormat = false;
    if (verifier != null && verifier.startsWith(prefix)) {
      final parts = verifier.substring(prefix.length).split(r'$');
      if (parts.length == 2 && parts[0].length == 22 && parts[1].length == 43) {
        try {
          final s = _decode(parts[0]), h = _decode(parts[1]);
          if (s.length == 16 && h.length == 32) {
            salt = s;
            expected = h;
            validFormat = true;
          }
        } on FormatException {
          /* reject below */
        }
      }
    }
    final actual = await _derive(password, salt);
    var difference = 0;
    for (var i = 0; i < 32; i++) {
      difference |= actual[i] ^ expected[i];
    }
    return validFormat && difference == 0;
  }
}
