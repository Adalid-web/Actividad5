import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart' show DartHmac;

/// AES-256-GCM with a domain-separated key derived from the random device DB
/// secret, not a password. The protected SQLite key remains the root of trust.
/// Metadata is authenticated, even if a ciphertext is swapped within a DB.
class PrivateAssetCipher {
  static const maxBytes = 2 * 1024 * 1024;
  final SecretKeyData _key;
  PrivateAssetCipher(String dbKey) : _key = _derive(dbKey);
  static SecretKeyData _derive(String value) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) {
      throw StateError('Invalid root key');
    }
    final bytes = Uint8List.fromList(
      List.generate(
        32,
        (i) => int.parse(value.substring(i * 2, i * 2 + 2), radix: 16),
      ),
    );
    try {
      return SecretKeyData(
        DartHmac.sha256()
            .calculateMacSync(
              utf8.encode('AgroSmart/private-ai-assets/v1/key'),
              secretKeyData: SecretKeyData(bytes),
              nonce: const [],
            )
            .bytes,
      );
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  static Future<String> digest(List<int> bytes) async => (await Sha256().hash(
    bytes,
  )).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  static List<int> aad(
    String org,
    String user,
    String id,
    String? crop,
    String format,
    String hash,
    int size,
    String date,
  ) => utf8.encode(
    jsonEncode([
      'AgroSmart/private-ai-assets/v1',
      org,
      user,
      id,
      crop,
      format,
      hash,
      size,
      date,
      1,
    ]),
  );
  Future<void> verifyRow(Map<String, Object?> row) async {
    if (row['key_version'] != 1) {
      throw const FormatException('Asset key version');
    }
    final org = row['organization_id'] as String,
        user = row['user_id'] as String,
        id = row['id'] as String,
        crop = row['crop_id'] as String?,
        format = row['format'] as String,
        hash = row['digest'] as String,
        size = row['byte_count'] as int,
        date = row['created_at'] as String;
    final box = SecretBox(
      row['ciphertext'] as List<int>,
      nonce: row['nonce'] as List<int>,
      mac: Mac(row['tag'] as List<int>),
    );
    final bytes = await open(
      box,
      aad(org, user, id, crop, format, hash, size, date),
      hash,
      size,
    );
    bytes.fillRange(0, bytes.length, 0);
  }

  Future<SecretBox> seal(Uint8List bytes, List<int> metadata) async {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const FormatException('Asset size');
    }
    final random = Random.secure(),
        nonce = List<int>.generate(12, (_) => random.nextInt(256));
    return AesGcm.with256bits().encrypt(
      bytes,
      secretKey: _key,
      nonce: nonce,
      aad: metadata,
    );
  }

  Future<Uint8List> open(
    SecretBox box,
    List<int> metadata,
    String hash,
    int size,
  ) async {
    if (size < 1 ||
        size > maxBytes ||
        box.nonce.length != 12 ||
        box.mac.bytes.length != 16 ||
        box.cipherText.length != size) {
      throw const FormatException('Asset envelope');
    }
    final bytes = Uint8List.fromList(
      await AesGcm.with256bits().decrypt(box, secretKey: _key, aad: metadata),
    );
    try {
      if (bytes.length != size || await digest(bytes) != hash) {
        throw const FormatException('Asset integrity');
      }
      return bytes;
    } catch (_) {
      bytes.fillRange(0, bytes.length, 0);
      rethrow;
    }
  }
}
