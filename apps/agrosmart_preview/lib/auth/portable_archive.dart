import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'passwords.dart';

// Explicit data-only schema. Never serialize identity, authorization, sync or
// audit tables. This is a historical read-only archive, not a live DB restore.
import '../build_capabilities.dart';

const portableColumnsV1 = <String, Map<String, String>>{
  'producers': {
    'id': 'id',
    'full_name': 's',
    'community': 's',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'plots': {
    'id': 'id',
    'producer_id': 'id',
    'name': 's',
    'location': 's',
    'area_hectares': 'number',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'crop_batches': {
    'id': 'id',
    'plot_id': 'id',
    'crop_name': 's',
    'variety': 'optional',
    'planting_date': 's',
    'estimated_harvest_date': 'optional',
    'status': 'crop',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'agricultural_activities': {
    'id': 'id',
    'crop_batch_id': 'id',
    'activity_type': 'activity',
    'description': 'optional',
    'performed_at': 's',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'agricultural_inputs': {
    'id': 'id',
    'name': 's',
    'category': 's',
    'unit_of_measure': 'unit',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'activity_inputs': {
    'id': 'id',
    'activity_id': 'id',
    'input_id': 'id',
    'quantity_milli': 'quantity',
    'unit_of_measure': 'unit',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'inventory_movements': {
    'id': 'id',
    'input_id': 'id',
    'activity_input_id': 'optionalId',
    'kind': 'movement',
    'quantity_milli': 'quantity',
    'unit_of_measure': 'unit',
    'performed_at': 's',
    'reverses_id': 'optionalId',
    'reason': 'optional',
  },
};
const portableColumnsV2 = <String, Map<String, String>>{
  'producers': {
    'id': 'id',
    'full_name': 's',
    'community': 's',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'plots': {
    'id': 'id',
    'producer_id': 'id',
    'name': 's',
    'location': 's',
    'area_hectares': 'number',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'crop_batches': {
    'id': 'id',
    'plot_id': 'id',
    'crop_name': 's',
    'variety': 'optional',
    'planting_date': 's',
    'estimated_harvest_date': 'optional',
    'status': 'crop',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'agricultural_activities': {
    'id': 'id',
    'crop_batch_id': 'id',
    'activity_type': 'activity',
    'description': 'optional',
    'performed_at': 's',
    'harvest_quantity_milli': 'optionalQuantity',
    'harvest_unit': 'optionalUnit',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'agricultural_inputs': {
    'id': 'id',
    'name': 's',
    'category': 's',
    'unit_of_measure': 'unit',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'activity_inputs': {
    'id': 'id',
    'activity_id': 'id',
    'input_id': 'id',
    'quantity_milli': 'quantity',
    'unit_of_measure': 'unit',
    'created_at': 's',
    'updated_at': 's',
    'is_deleted': 'flag',
  },
  'inventory_movements': {
    'id': 'id',
    'input_id': 'id',
    'activity_input_id': 'optionalId',
    'kind': 'movement',
    'quantity_milli': 'quantity',
    'unit_of_measure': 'unit',
    'performed_at': 's',
    'reverses_id': 'optionalId',
    'reason': 'optional',
  },
};
const portableColumnsV3 = <String, Map<String, String>>{
  ...portableColumnsV2,
  'irrigation_plans': {
    'id': 'id',
    'crop_batch_id': 'id',
    'scheduled_at': 's',
    'note': 'optional',
    'status': 'irrigationStatus',
    'activity_id': 'optionalId',
    'revision': 'quantity',
    'created_at': 's',
    'updated_at': 's',
  },
  'plant_observations': {
    'id': 'id',
    'crop_batch_id': 'id',
    'note': 's',
    'observed_at': 's',
    'created_at': 's',
  },
  'plant_analyses': {
    'id': 'id',
    'crop_batch_id': 'id',
    'image_sha256': 'digest',
    'model_sha256': 'digest',
    'status': 'analysisStatus',
    'label': 'optional',
    'score': 'optionalScore',
    'reason': 'optional',
    'observed_at': 's',
  },
};
const portableColumns = servicesEnabled
    ? portableColumnsV3
    : (agricultureEnabled ? portableColumnsV2 : portableColumnsV1);
const portableOwnerSql =
    "SELECT m.id,o.name FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=? AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND mr.role_code='Owner' AND (SELECT count(*) FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code IN ('producer.read','plot.read','crop.read','activity.read','inventory.read','report.export'))=6";
String portableSelectSql(String table) {
  final columns = portableColumns[table];
  if (columns == null) throw ArgumentError('Unknown archive table');
  return 'SELECT ${columns.keys.join(',')} FROM $table WHERE organization_id=? ORDER BY id LIMIT ${PortableArchive.maxRows + 1}';
}

String portableBudgetSql(String table) {
  final columns = portableColumns[table];
  if (columns == null) throw ArgumentError('Unknown archive table');
  final sizes = columns.keys
      .map((c) => 'coalesce(length(CAST($c AS BLOB)),0)')
      .join('+');
  return 'SELECT count(*) AS n,coalesce(sum($sizes),0) AS bytes FROM $table WHERE organization_id=?';
}

final class PortableArchive {
  static const maxRows = 1000; // per table, never silently truncate
  static const maxPlain = 2 * 1024 * 1024;
  static const maxFile = maxPlain + 52;
  static const _magic = [65, 71, 82, 79, 80, 66, 1, 0]; // AGROPB, v1, reserved
  static bool validPassphrase(String phrase) =>
      Passwords.valid(phrase) && phrase.runes.length >= 20;
  static bool _id(Object? v) =>
      v is String &&
      RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(v) &&
      RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(v);
  static bool _string(Object? v) =>
      v is String && v.length <= 4096 && !v.contains('\u0000');
  static bool _valid(String kind, Object? v) => switch (kind) {
    'id' => _id(v),
    'optionalId' => v == null || _id(v),
    's' => _string(v) && (v as String).trim().isNotEmpty,
    'optional' => v == null || _string(v),
    'flag' => v is int && (v == 0 || v == 1),
    'number' => v is num && v.isFinite && v > 0,
    'quantity' => v is int && v >= 1 && v <= 1000000000000,
    'optionalQuantity' =>
      v == null || (v is int && v >= 1 && v <= 1000000000000),
    'optionalUnit' => v == null || const ['kg', 'l', 'unit'].contains(v),
    'digest' => v is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(v),
    'optionalScore' =>
      v == null || (v is num && v.isFinite && v >= 0 && v <= 1),
    'analysisStatus' => const [
      'hypothesis',
      'uncertain',
      'quality_rejected',
    ].contains(v),
    'irrigationStatus' => const [
      'scheduled',
      'completed',
      'cancelled',
    ].contains(v),
    'crop' => const ['planned', 'active', 'harvested', 'archived'].contains(v),
    'activity' => const [
      'planting',
      'irrigation',
      'fertilization',
      'pestControl',
      'harvest',
      'other',
    ].contains(v),
    'unit' => const ['kg', 'l', 'unit'].contains(v),
    'movement' => const [
      'receive',
      'consume',
      'adjustIn',
      'adjustOut',
      'reverseIn',
      'reverseOut',
    ].contains(v),
    _ => false,
  };
  static Never _invalid() =>
      throw const FormatException('Invalid portable archive');
  static Map<String, Object?> validate(Object? data) {
    if (data is! Map<String, dynamic> ||
        data.length != 4 ||
        data['version'] is! int ||
        (data['version'] != 1 &&
            !(agricultureEnabled && data['version'] == 2) &&
            !(servicesEnabled && data['version'] == 3)) ||
        !_string(data['organization']) ||
        (data['organization'] as String).trim().isEmpty ||
        !_string(data['created']) ||
        DateTime.tryParse(data['created'] as String) == null ||
        data['tables'] is! Map<String, dynamic>) {
      _invalid();
    }
    final tables = data['tables'] as Map<String, dynamic>;
    final schema = data['version'] == 1
        ? portableColumnsV1
        : data['version'] == 2
        ? portableColumnsV2
        : portableColumnsV3;
    if (tables.length != schema.length) {
      _invalid();
    }
    final indexes = <String, Map<String, Map<String, dynamic>>>{};
    for (final entry in schema.entries) {
      final rows = tables[entry.key];
      if (rows is! List || rows.length > maxRows) {
        _invalid();
      }
      final index = <String, Map<String, dynamic>>{};
      for (final row in rows) {
        if (row is! Map<String, dynamic> || row.length != entry.value.length) {
          _invalid();
        }
        for (final col in entry.value.entries) {
          if (!row.containsKey(col.key) || !_valid(col.value, row[col.key])) {
            _invalid();
          }
        }
        final id = row['id'] as String;
        if (index.containsKey(id)) {
          _invalid();
        }
        index[id] = row;
      }
      indexes[entry.key] = index;
    }
    void reference(Map<String, dynamic> row, String col, String table) {
      if (!indexes[table]!.containsKey(row[col])) {
        _invalid();
      }
    }

    for (final r in indexes['plots']!.values) {
      reference(r, 'producer_id', 'producers');
    }
    for (final r in indexes['crop_batches']!.values) {
      reference(r, 'plot_id', 'plots');
      if (r['estimated_harvest_date'] != null &&
          (r['estimated_harvest_date'] as String).compareTo(
                r['planting_date'] as String,
              ) <
              0) {
        _invalid();
      }
    }
    for (final r in indexes['agricultural_activities']!.values) {
      reference(r, 'crop_batch_id', 'crop_batches');
      if ((data['version'] as int) >= 2) {
        final qty = r['harvest_quantity_milli'], unit = r['harvest_unit'];
        if ((qty == null) != (unit == null) ||
            (r['activity_type'] != 'harvest' && qty != null) ||
            (unit == 'unit' && (qty as int) % 1000 != 0)) {
          _invalid();
        }
      }
    }
    if (data['version'] == 3) {
      final linked = <String>{};
      for (final r in indexes['irrigation_plans']!.values) {
        reference(r, 'crop_batch_id', 'crop_batches');
        if (r['note'] == null ||
            (r['note'] as String).length > 240 ||
            DateTime.tryParse(r['scheduled_at'] as String) == null ||
            (r['status'] == 'completed') != (r['activity_id'] != null)) {
          _invalid();
        }
        if (r['activity_id'] != null) {
          reference(r, 'activity_id', 'agricultural_activities');
          final a = indexes['agricultural_activities']![r['activity_id']]!;
          if (!linked.add(r['activity_id'] as String) ||
              a['crop_batch_id'] != r['crop_batch_id'] ||
              a['activity_type'] != 'irrigation' ||
              a['is_deleted'] != 0) {
            _invalid();
          }
        }
      }
      for (final r in indexes['plant_observations']!.values) {
        reference(r, 'crop_batch_id', 'crop_batches');
        if ((r['note'] as String).length > 1000 ||
            DateTime.tryParse(r['observed_at'] as String) == null) {
          _invalid();
        }
      }
      for (final r in indexes['plant_analyses']!.values) {
        reference(r, 'crop_batch_id', 'crop_batches');
        if (DateTime.tryParse(r['observed_at'] as String) == null) _invalid();
        if (r['status'] == 'hypothesis') {
          if (r['label'] is! String ||
              !RegExp(
                r'^[a-z][a-z0-9_]{1,63}$',
              ).hasMatch(r['label'] as String) ||
              r['label'] == 'unknown' ||
              r['score'] == null ||
              r['reason'] != null) {
            _invalid();
          }
        } else if (r['label'] != null ||
            r['score'] != null ||
            (r['status'] == 'uncertain'
                ? r['reason'] != null
                : !const [
                    'small_image',
                    'exposure',
                    'low_detail',
                  ].contains(r['reason']))) {
          _invalid();
        }
      }
    }
    void inputCheck(Map<String, dynamic> r) {
      reference(r, 'input_id', 'agricultural_inputs');
      if (indexes['agricultural_inputs']![r['input_id']]!['unit_of_measure'] !=
              r['unit_of_measure'] ||
          (r['unit_of_measure'] == 'unit' &&
              (r['quantity_milli'] as int) % 1000 != 0)) {
        _invalid();
      }
    }

    final pairs = <String>{};
    for (final r in indexes['activity_inputs']!.values) {
      reference(r, 'activity_id', 'agricultural_activities');
      inputCheck(r);
      if (!pairs.add('${r['activity_id']}:${r['input_id']}')) {
        _invalid();
      }
    }
    final consumed = <String>{}, reversed = <String>{};
    final balances = <String, int>{};
    for (final r in indexes['inventory_movements']!.values) {
      inputCheck(r);
      final kind = r['kind'];
      final linked = r['activity_input_id'];
      final reverse = r['reverses_id'];
      if ((kind == 'consume') != (linked != null) ||
          (const ['reverseIn', 'reverseOut'].contains(kind)) !=
              (reverse != null)) {
        _invalid();
      }
      if (const [
            'adjustIn',
            'adjustOut',
            'reverseIn',
            'reverseOut',
          ].contains(kind) &&
          (r['reason'] == null || (r['reason'] as String).trim().isEmpty)) {
        _invalid();
      }
      if (linked != null) {
        reference(r, 'activity_input_id', 'activity_inputs');
        final other = indexes['activity_inputs']![linked]!;
        if (!consumed.add(linked as String) ||
            other['input_id'] != r['input_id'] ||
            other['quantity_milli'] != r['quantity_milli']) {
          _invalid();
        }
      }
      if (reverse != null) {
        reference(r, 'reverses_id', 'inventory_movements');
        final other = indexes['inventory_movements']![reverse]!;
        if (!reversed.add(reverse as String) ||
            other['input_id'] != r['input_id'] ||
            other['quantity_milli'] != r['quantity_milli'] ||
            !(kind == 'reverseIn'
                ? const ['consume', 'adjustOut'].contains(other['kind'])
                : const ['receive', 'adjustIn'].contains(other['kind']))) {
          _invalid();
        }
      }
      final id = r['input_id'] as String, qty = r['quantity_milli'] as int;
      balances[id] =
          (balances[id] ?? 0) +
          (const ['receive', 'adjustIn', 'reverseIn'].contains(kind)
              ? qty
              : -qty);
    }
    if (balances.values.any((v) => v < 0)) {
      _invalid();
    }
    return Map<String, Object?>.from(data);
  }

  static Future<SecretKey> _key(String phrase, List<int> salt) => Argon2id(
    memory: 65536,
    iterations: 3,
    parallelism: 1,
    hashLength: 32,
  ).deriveKey(secretKey: SecretKey(utf8.encode(phrase)), nonce: salt);
  static Future<Uint8List> seal(Map<String, Object?> data, String phrase) =>
      Isolate.run(() async {
        if (!validPassphrase(phrase)) {
          _invalid();
        }
        final plain = utf8.encode(jsonEncode(validate(data)));
        if (plain.length > maxPlain) {
          _invalid();
        }
        final salt = secureBytes(16), nonce = secureBytes(12);
        final header = <int>[..._magic, ...salt, ...nonce];
        final box = await AesGcm.with256bits().encrypt(
          plain,
          secretKey: await _key(phrase, salt),
          nonce: nonce,
          aad: header,
        );
        return Uint8List.fromList([
          ...header,
          ...box.cipherText,
          ...box.mac.bytes,
        ]);
      });
  static bool hasHeader(Uint8List bytes) =>
      bytes.length > 52 &&
      bytes.length <= maxFile &&
      List.generate(
        _magic.length,
        (i) => bytes[i] == _magic[i],
      ).every((v) => v);
  static Future<Map<String, Object?>> open(Uint8List bytes, String phrase) =>
      Isolate.run(() async {
        if (!validPassphrase(phrase) || !hasHeader(bytes)) {
          _invalid();
        }
        final header = bytes.sublist(0, 36),
            salt = bytes.sublist(8, 24),
            nonce = bytes.sublist(24, 36);
        final box = SecretBox(
          bytes.sublist(36, bytes.length - 16),
          nonce: nonce,
          mac: Mac(bytes.sublist(bytes.length - 16)),
        );
        final plain = await AesGcm.with256bits().decrypt(
          box,
          secretKey: await _key(phrase, salt),
          aad: header,
        );
        return validate(jsonDecode(utf8.decode(plain)));
      });
}
