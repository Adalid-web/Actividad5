part of 'local_auth.dart';

// LocalAuth remains the
// owner of the credential, session, DB and serialized transaction boundary.
final class FarmConflict implements Exception {
  const FarmConflict();
}

final class FarmRecord {
  final String id;
  final int revision;
  const FarmRecord(this.id, this.revision);
}

final class FarmSnapshot {
  final int revision;
  final Map<String, Object?> fields;
  FarmSnapshot(this.revision, Map<String, Object?> fields)
    : fields = Map.unmodifiable(fields);
}

final class FarmStock {
  final String id, name, unit;
  final int milli;
  const FarmStock(this.id, this.name, this.unit, this.milli);
}

enum FarmMovement { receive, adjustIn, adjustOut }

extension AgriculturalQa on LocalAuth {
  static void _id(String value) {
    if (!agricultureEnabled || !LocalAuth._resourceId(value)) {
      throw const AuthDenied();
    }
  }

  static bool _text(Object? v) =>
      v is String &&
      v.trim().isNotEmpty &&
      v.length <= 240 &&
      !v.contains('\u0000');
  static bool _date(Object? v) {
    if (v is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v)) {
      return false;
    }
    final d = DateTime.tryParse('${v}T00:00:00Z');
    return d != null &&
        d.year >= 1900 &&
        d.year <= 2200 &&
        d.toIso8601String().startsWith('${v}T');
  }

  static bool _timestamp(Object? v) {
    if (v is! String || v.length > 30 || !v.endsWith('Z')) return false;
    if (!RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?Z$',
        ).hasMatch(v) ||
        !_date(v.substring(0, 10))) {
      return false;
    }
    final d = DateTime.tryParse(v);
    return d != null &&
        d.toIso8601String().substring(0, 19) == v.substring(0, 19);
  }

  static bool _valid(String kind, Object? v) => switch (kind) {
    'text' => _text(v),
    'optional' =>
      v == null || (v is String && v.length <= 2000 && !v.contains('\u0000')),
    'area' => v is num && v.isFinite && v > 0 && v <= 1000000,
    'date' => _date(v),
    'optionalDate' => v == null || _date(v),
    'timestamp' => _timestamp(v),
    'activity' => const [
      'planting',
      'irrigation',
      'fertilization',
      'pestControl',
      'harvest',
      'other',
    ].contains(v),
    'unit' => const ['kg', 'l', 'unit'].contains(v),
    'optionalUnit' => v == null || const ['kg', 'l', 'unit'].contains(v),
    'optionalQuantity' =>
      v == null || (v is int && v >= 1 && v <= 1000000000000),
    _ => false,
  };
  Future<String> _farmActor(
    LocalSession current,
    String org,
    String permission,
    String readPermission, {
    String? kind,
    String? resource,
  }) async {
    final rows = await _select(
      kind == null ? farmGlobalActor : farmResourceActor,
      kind == null
          ? [permission, readPermission, org, current.userId]
          : [permission, readPermission, org, kind, resource!, current.userId],
    );
    _check(current);
    if (rows.length != 1) throw const AuthDenied();
    return rows.single.read<String>('id');
  }

  Future<void> _farmAuditOutbox(
    LocalSession current,
    String org,
    String actor,
    String entity,
    String id,
    String operation,
    String snapshot,
    String now, {
    String? operationId,
  }) async {
    final record = (await _select(snapshot, [org, id])).single;
    _check(current);
    await _db.customStatement(farmOutbox, [
      operationId ?? newId(),
      org,
      entity,
      id,
      operation,
      record.read<int>('server_version'),
      record.read<int>('local_revision'),
      record.read<String>('payload'),
      now,
    ]);
    _check(current);
    await _db.customStatement(farmAudit, [
      newId(),
      org,
      actor,
      'local.farm.$entity.$operation',
      id,
      now,
    ]);
    _check(current);
  }

  Future<void> _farmChanged(LocalSession current) async {
    final n = (await _db.customSelect('SELECT changes() AS n').getSingle())
        .read<int>('n');
    _check(current);
    if (n != 1) throw const FarmConflict();
  }

  /// Fixed, validated command vocabulary. IDs are created inside the repository.
  /// Existing rows cannot be reparented. Updates require the observed revision.
  Future<FarmRecord> farmWrite(
    String org,
    FarmAction action,
    List<Object?> values, {
    String? parent,
    String? id,
    int? revision,
  }) => _exclusive(() async {
    final current = _require();
    _id(org);
    final create = action.operation == 'create';
    final input = List<Object?>.unmodifiable(values);
    if (input.length != action.types.length ||
        (create && (id != null || revision != null)) ||
        (!create &&
            (id == null ||
                revision == null ||
                revision < 1 ||
                parent != null)) ||
        (create && ((action.guardKind.isEmpty) != (parent == null)))) {
      throw const AuthDenied();
    }
    for (var i = 0; i < input.length; i++) {
      if (!_valid(action.types[i], input[i])) throw const AuthDenied();
    }
    if (action == FarmAction.activityCreate ||
        action == FarmAction.activityUpdate) {
      if (input[0] == 'harvest') {
        if (input[3] is! int || input[4] is! String) throw const AuthDenied();
        _quantity(input[3] as int, input[4] as String);
      } else if (input[3] != null || input[4] != null) {
        throw const AuthDenied();
      }
    }
    if (parent != null) _id(parent);
    if (id != null) _id(id);
    final target = id ?? newId();
    final now = _now();
    final next = await _db.transaction(() async {
      await _validateSessionCredential(current);
      final actor = await _farmActor(
        current,
        org,
        action.permission,
        action.readPermission,
        kind: action.guardKind.isEmpty ? null : action.guardKind,
        resource: create ? parent : target,
      );
      await _db.customStatement(
        action.sql,
        create
            ? [target, org, ?parent, ...input, now, now]
            : [...input, now, org, target, revision!],
      );
      await _farmChanged(current);
      await _farmAuditOutbox(
        current,
        org,
        actor,
        action.entity,
        target,
        action.operation,
        action.snapshot,
        now,
      );
      return FarmRecord(target, create ? 1 : revision! + 1);
    });
    _check(current);
    return next;
  });

  /// Explicit mapped import: all rows or none, using the existing create command,
  /// permission, audit and outbox. No generic table/column or SQL input.
  Future<int> importProducers(
    String org,
    List<(String, String)> rows, {
    required LocalSession expected,
    required bool confirmed,
    required bool Function() active,
  }) => _exclusive(() async {
    final current = _require();
    _id(org);
    if (!libraryEnabled ||
        !identical(current, expected) ||
        !confirmed ||
        !active() ||
        rows.isEmpty ||
        rows.length > 20) {
      throw const AuthDenied();
    }
    final input = rows
        .map((r) => (r.$1.trim(), r.$2.trim()))
        .toList(growable: false);
    final seen = <(String, String)>{};
    for (final row in input) {
      if (!_text(row.$1) ||
          !_text(row.$2) ||
          !seen.add((row.$1.toLowerCase(), row.$2.toLowerCase()))) {
        throw const FarmConflict();
      }
    }
    final now = _now();
    await _db.transaction(() async {
      await _validateSessionCredential(current);
      final actor = await _farmActor(
        current,
        org,
        'producer.create',
        'producer.read',
      );
      for (final row in input) {
        if (!active() ||
            (await _select(farmProducerImportDuplicate, [
              org,
              row.$1,
              row.$2,
            ])).isNotEmpty) {
          throw const FarmConflict();
        }
        final id = newId();
        await _db.customStatement(farmProducerCreate, [
          id,
          org,
          row.$1,
          row.$2,
          now,
          now,
        ]);
        await _farmChanged(current);
        await _farmAuditOutbox(
          current,
          org,
          actor,
          'producer',
          id,
          'create',
          farmProducerSnapshot,
          now,
        );
      }
      if (!active()) throw const AuthDenied();
      _check(current);
    });
    _check(current);
    return input.length;
  });

  /// Closed mapped imports, one explicitly selected parent per batch. Use the
  /// same create vocabulary and transactions; never accept inventory balances.
  Future<int> importMappedFarm(
    String org,
    String kind,
    String? parent,
    List<List<String>> rows, {
    required LocalSession expected,
    required bool confirmed,
    required bool Function() active,
  }) => _exclusive(() async {
    final current = _require();
    _id(org);
    if (!libraryEnabled ||
        !identical(current, expected) ||
        !confirmed ||
        !active() ||
        rows.isEmpty ||
        rows.length > 20) {
      throw const AuthDenied();
    }
    final action = switch (kind) {
      'plot' => FarmAction.plotCreate,
      'crop' => FarmAction.cropCreate,
      'activity' || 'harvest' => FarmAction.activityCreate,
      'input' => FarmAction.inputCreate,
      _ => throw const AuthDenied(),
    };
    if ((action.guardKind.isEmpty) != (parent == null)) {
      throw const AuthDenied();
    }
    if (parent != null) _id(parent);
    final prepared = <List<Object?>>[];
    for (final raw in rows) {
      final r = raw.map((v) => v.trim()).toList(growable: false);
      List<Object?> values;
      if (kind == 'plot' && r.length == 3) {
        values = [r[0], r[1], double.tryParse(r[2])];
      } else if (kind == 'crop' && r.length == 4) {
        values = [
          r[0],
          r[1].isEmpty ? null : r[1],
          r[2],
          r[3].isEmpty ? null : r[3],
        ];
        if (r[3].isNotEmpty && r[3].compareTo(r[2]) < 0) {
          throw const AuthDenied();
        }
      } else if (kind == 'activity' && r.length == 3 && r[0] != 'harvest') {
        values = [r[0], r[1].isEmpty ? null : r[1], r[2], null, null];
      } else if (kind == 'harvest' && r.length == 4) {
        if (!RegExp(r'^\d{1,10}(?:\.\d{1,3})?$').hasMatch(r[2])) {
          throw const AuthDenied();
        }
        final parts = r[2].split('.');
        final milli =
            int.parse(parts[0]) * 1000 +
            (parts.length == 2 ? int.parse(parts[1].padRight(3, '0')) : 0);
        _quantity(milli, r[3]);
        values = ['harvest', r[0].isEmpty ? null : r[0], r[1], milli, r[3]];
      } else if (kind == 'input' && r.length == 3) {
        values = [r[0], r[1], r[2]];
      } else {
        throw const AuthDenied();
      }
      if (values.length != action.types.length) throw const AuthDenied();
      for (var i = 0; i < values.length; i++) {
        if (!_valid(action.types[i], values[i])) throw const AuthDenied();
      }
      prepared.add(values);
    }
    final now = _now();
    await _db.transaction(() async {
      await _validateSessionCredential(current);
      final actor = await _farmActor(
        current,
        org,
        action.permission,
        action.readPermission,
        kind: action.guardKind.isEmpty ? null : action.guardKind,
        resource: parent,
      );
      for (final v in prepared) {
        if (!active()) throw const AuthDenied();
        final (sql, args) = switch (kind) {
          'plot' => (
            farmPlotImportDuplicate,
            <String>[org, parent!, v[0] as String],
          ),
          'crop' => (
            farmCropImportDuplicate,
            <String>[
              org,
              parent!,
              v[0] as String,
              (v[1] as String?) ?? '',
              v[2] as String,
            ],
          ),
          'activity' || 'harvest' => (
            farmActivityImportDuplicate,
            <String>[
              org,
              parent!,
              v[0] as String,
              v[2] as String,
              (v[1] as String?) ?? '',
              (v[3] ?? 0).toString(),
              (v[4] as String?) ?? '',
            ],
          ),
          'input' => (farmInputImportDuplicate, <String>[org, v[0] as String]),
          _ => throw const AuthDenied(),
        };
        if ((await _select(sql, args)).isNotEmpty) throw const FarmConflict();
        final id = newId();
        await _db.customStatement(action.sql, [
          id,
          org,
          ?parent,
          ...v,
          now,
          now,
        ]);
        await _farmChanged(current);
        await _farmAuditOutbox(
          current,
          org,
          actor,
          action.entity,
          id,
          'create',
          action.snapshot,
          now,
        );
      }
      if (!active()) throw const AuthDenied();
      _check(current);
    });
    _check(current);
    return prepared.length;
  });
  static void _quantity(int quantity, String unit) {
    if (quantity < 1 ||
        quantity > 1000000000000 ||
        (unit == 'unit' && quantity % 1000 != 0)) {
      throw const AuthDenied();
    }
  }

  Future<String> _farmUnit(
    LocalSession current,
    String org,
    String input,
  ) async {
    final rows = await _select(farmInputUnit, [org, input]);
    _check(current);
    if (rows.length != 1) throw const AuthDenied();
    return rows.single.read<String>('unit_of_measure');
  }

  Future<String> _farmMovement(
    LocalSession current,
    String org,
    String actor,
    String input,
    String kind,
    int quantity,
    String unit,
    String now, {
    String? usage,
    String? reverses,
    String? reason,
  }) async {
    final id = newId(), op = newId();
    await _db.customStatement(farmMovementCreate, [
      id,
      org,
      input,
      actor,
      usage,
      kind,
      quantity,
      unit,
      now,
      op,
      reverses,
      reason,
    ]);
    await _farmChanged(current);
    await _farmAuditOutbox(
      current,
      org,
      actor,
      'inventoryMovement',
      id,
      'create',
      farmMovementSnapshot,
      now,
      operationId: op,
    );
    return id;
  }

  /// Stock is global under the current v4 policy. No scope escalation for a
  /// technician with inventory.consume but no authorized global input access.
  Future<String> farmStockMovement(
    String org,
    String input,
    FarmMovement kind,
    int milli, {
    String? reason,
  }) => _exclusive(() async {
    final current = _require();
    _id(org);
    _id(input);
    if (kind != FarmMovement.receive && !_text(reason)) {
      throw const AuthDenied();
    }
    if (reason != null && !_text(reason)) throw const AuthDenied();
    final result = await _db.transaction(() async {
      await _validateSessionCredential(current);
      final actor = await _farmActor(
        current,
        org,
        kind == FarmMovement.receive ? 'inventory.receive' : 'inventory.adjust',
        'inventory.read',
        kind: 'input',
        resource: input,
      );
      final unit = await _farmUnit(current, org, input);
      _quantity(milli, unit);
      return _farmMovement(
        current,
        org,
        actor,
        input,
        kind.name,
        milli,
        unit,
        _now(),
        reason: reason,
      );
    });
    _check(current);
    return result;
  });
  Future<String> farmConsume(
    String org,
    String activity,
    String input,
    int milli,
  ) => _exclusive(() async {
    final current = _require();
    _id(org);
    _id(activity);
    _id(input);
    final movement = await _db.transaction(() async {
      await _validateSessionCredential(current);
      final actors = await _select(farmConsumeActor, [
        org,
        current.userId,
        input,
        activity,
      ]);
      _check(current);
      if (actors.length != 1) throw const AuthDenied();
      final actor = actors.single.read<String>('id');
      final unit = await _farmUnit(current, org, input);
      _quantity(milli, unit);
      final usage = newId(), now = _now();
      await _db.customStatement(farmActivityInputCreate, [
        usage,
        org,
        activity,
        input,
        milli,
        unit,
        now,
        now,
      ]);
      await _farmChanged(current);
      await _farmAuditOutbox(
        current,
        org,
        actor,
        'activityInput',
        usage,
        'create',
        farmActivityInputSnapshot,
        now,
      );
      return _farmMovement(
        current,
        org,
        actor,
        input,
        'consume',
        milli,
        unit,
        now,
        usage: usage,
      );
    });
    _check(current);
    return movement;
  });
  Future<String> farmReverse(String org, String original, String reason) =>
      _exclusive(() async {
        final current = _require();
        _id(org);
        _id(original);
        if (!_text(reason)) throw const AuthDenied();
        final result = await _db.transaction(() async {
          await _validateSessionCredential(current);
          final actor = await _farmActor(
            current,
            org,
            'inventory.adjust',
            'inventory.read',
            kind: 'inventoryMovement',
            resource: original,
          );
          if (inventoryClientEnabled &&
              (await _select(syncBinding, [org])).isNotEmpty) {
            throw const FarmConflict();
          }
          final row = (await _select(farmMovementOriginal, [
            org,
            original,
          ])).single;
          final kind = switch (row.read<String>('kind')) {
            'receive' || 'adjustIn' => 'reverseOut',
            'consume' || 'adjustOut' => 'reverseIn',
            _ => throw const FarmConflict(),
          };
          return _farmMovement(
            current,
            org,
            actor,
            row.read<String>('input_id'),
            kind,
            row.read<int>('quantity_milli'),
            row.read<String>('unit_of_measure'),
            _now(),
            reverses: original,
            reason: reason,
          );
        });
        _check(current);
        return result;
      });
  Future<FarmSnapshot> farmRead(String org, FarmAction action, String id) =>
      _exclusive(() async {
        final current = _require();
        _id(org);
        _id(id);
        if (action.operation == 'create' || action.guardKind != action.entity) {
          throw const AuthDenied();
        }
        final result = await _db.transaction(() async {
          await _validateSessionCredential(current);
          await _farmActor(
            current,
            org,
            action.permission,
            action.readPermission,
            kind: action.entity,
            resource: id,
          );
          final row = (await _select(action.snapshot, [org, id])).single;
          _check(current);
          final fields =
              jsonDecode(row.read<String>('payload')) as Map<String, dynamic>;
          return FarmSnapshot(row.read<int>('local_revision'), fields);
        });
        _check(current);
        return result;
      });
  Future<Map<String, int>> farmCounts(String org) => _exclusive(() async {
    final current = _require();
    _id(org);
    final result = await _db.transaction(() async {
      await _validateSessionCredential(current);
      if ((await _select(farmReportActor, [org, current.userId])).length != 1) {
        throw const AuthDenied();
      }
      _check(current);
      final row = (await _select(farmReport, [org])).single;
      _check(current);
      return Map<String, int>.unmodifiable(
        row.data.map((k, v) => MapEntry(k, v as int)),
      );
    });
    _check(current);
    return result;
  });
  Future<Map<String, int>> farmHarvestTotals(String org) =>
      _exclusive(() async {
        final current = _require();
        _id(org);
        final result = await _db.transaction(() async {
          await _validateSessionCredential(current);
          if ((await _select(farmReportActor, [org, current.userId])).length !=
              1) {
            throw const AuthDenied();
          }
          _check(current);
          final rows = await _select(farmHarvestTotalsSql, [org]);
          _check(current);
          return Map<String, int>.unmodifiable({
            for (final row in rows)
              row.read<String>('unit'): row.read<int>('milli'),
          });
        });
        _check(current);
        return result;
      });
  Future<List<FarmStock>> farmStock(String org, {String? afterId}) =>
      _exclusive(() async {
        final current = _require();
        _id(org);
        if (afterId != null) _id(afterId);
        final result = await _db.transaction(() async {
          await _validateSessionCredential(current);
          await _farmActor(current, org, 'inventory.read', 'inventory.read');
          final rows = await _select(farmStockPage, [org, afterId ?? '']);
          _check(current);
          return List<FarmStock>.unmodifiable(
            rows.map(
              (r) => FarmStock(
                r.read<String>('id'),
                r.read<String>('name'),
                r.read<String>('unit_of_measure'),
                r.read<int>('balance_milli'),
              ),
            ),
          );
        });
        _check(current);
        return result;
      });
}

final class FarmCalendarItem {
  final String id, crop, day, status;
  const FarmCalendarItem(this.id, this.crop, this.day, this.status);
}

final class FarmMovementItem {
  final String id, kind, unit, date, name;
  final int milli;
  const FarmMovementItem(
    this.id,
    this.kind,
    this.unit,
    this.date,
    this.name,
    this.milli,
  );
}

extension FarmReadModels on LocalAuth {
  Future<Map<String, int>> scopedFarmCounts(String org) => _exclusive(() async {
    final session = _require();
    if (!agricultureEnabled || !LocalAuth._resourceId(org)) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _validateSessionCredential(session);
      final rows = await _select(farmScopedCounts, [
        org,
        session.userId,
        'report.read',
      ]);
      _check(session);
      return Map<String, int>.unmodifiable({
        for (final r in rows) r.read<String>('kind'): r.read<int>('n'),
      });
    });
    _check(session);
    return result;
  });
  Future<Map<String, int>> scopedHarvestTotals(String org) =>
      _exclusive(() async {
        final session = _require();
        if (!agricultureEnabled || !LocalAuth._resourceId(org)) {
          throw const AuthDenied();
        }
        final result = await _db.transaction(() async {
          await _validateSessionCredential(session);
          final rows = await _select(farmScopedHarvests, [
            org,
            session.userId,
            'report.read',
          ]);
          _check(session);
          return Map<String, int>.unmodifiable({
            for (final r in rows) r.read<String>('unit'): r.read<int>('milli'),
          });
        });
        _check(session);
        return result;
      });
  Future<List<FarmCalendarItem>> farmCalendarPage(
    String org, {
    FarmCalendarItem? after,
  }) => _exclusive(() async {
    final session = _require();
    if (!agricultureEnabled || !LocalAuth._resourceId(org)) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _validateSessionCredential(session);
      final rows = await _select(farmCalendar, [
        org,
        session.userId,
        'crop.read',
        after?.day ?? '',
        after?.id ?? '',
      ]);
      _check(session);
      return List<FarmCalendarItem>.unmodifiable(
        rows.map(
          (r) => FarmCalendarItem(
            r.read<String>('id'),
            r.read<String>('crop_name'),
            r.read<String>('estimated_harvest_date'),
            r.read<String>('status'),
          ),
        ),
      );
    });
    _check(session);
    return result;
  });
  Future<List<FarmMovementItem>> farmMovementPage(
    String org, {
    String? after,
  }) => _exclusive(() async {
    final session = _require();
    if (!agricultureEnabled ||
        !LocalAuth._resourceId(org) ||
        (after != null && !LocalAuth._resourceId(after))) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _validateSessionCredential(session);
      final rows = await _select(farmMovementPageSql, [
        org,
        session.userId,
        'inventory.read',
        after ?? '',
      ]);
      _check(session);
      return List<FarmMovementItem>.unmodifiable(
        rows.map(
          (r) => FarmMovementItem(
            r.read<String>('id'),
            r.read<String>('kind'),
            r.read<String>('unit_of_measure'),
            r.read<String>('performed_at'),
            r.read<String>('name'),
            r.read<int>('quantity_milli'),
          ),
        ),
      );
    });
    _check(session);
    return result;
  });
}

extension FarmBrowse on LocalAuth {
  Future<List<ResourceSummary>> browseFarm(
    String org,
    ResourceKind kind, {
    String query = '',
    String? after,
    bool harvestOnly = false,
  }) => _exclusive(() async {
    final session = _require();
    if (!agricultureEnabled ||
        !LocalAuth._resourceId(org) ||
        (after != null && !LocalAuth._resourceId(after)) ||
        query.length > 120 ||
        query.contains('\u0000') ||
        (harvestOnly && kind != ResourceKind.activity)) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _validateSessionCredential(session);
      final allowed = await _select(resourceCapabilitySql, [
        org,
        session.userId,
        kind.permission,
        kind.scope,
      ]);
      _check(session);
      if (allowed.isEmpty) throw const AuthDenied();
      final rows = await _select(
        kind == ResourceKind.activity ? farmActivityBrowseSql : farmBrowseSql,
        [
          org,
          kind.name,
          after ?? '',
          session.userId,
          query.trim(),
          harvestOnly ? '1' : '0',
        ],
      );
      _check(session);
      return List<ResourceSummary>.unmodifiable(
        rows.map(
          (r) => ResourceSummary(r.read<String>('id'), r.read<String>('label')),
        ),
      );
    });
    _check(session);
    return result;
  });
  Future<FarmSnapshot> browseFarmDetail(
    String org,
    ResourceKind kind,
    String id,
  ) => _exclusive(() async {
    final session = _require();
    if (!agricultureEnabled ||
        !LocalAuth._resourceId(org) ||
        !LocalAuth._resourceId(id)) {
      throw const AuthDenied();
    }
    final sql = switch (kind) {
      ResourceKind.producer => farmProducerSnapshot,
      ResourceKind.plot => farmPlotSnapshot,
      ResourceKind.cropBatch => farmCropSnapshot,
      ResourceKind.activity => farmActivitySnapshot,
      ResourceKind.input => farmInputSnapshot,
      _ => throw const AuthDenied(),
    };
    final result = await _db.transaction(() async {
      await _validateSessionCredential(session);
      final allowed = await _select(resourceDetailSql, [
        org,
        kind.name,
        id,
        session.userId,
      ]);
      _check(session);
      if (allowed.length != 1) throw const AuthDenied();
      final rows = await _select(sql, [org, id]);
      _check(session);
      if (rows.length != 1) throw const AuthDenied();
      final row = rows.single;
      final fields =
          jsonDecode(row.read<String>('payload')) as Map<String, dynamic>;
      return FarmSnapshot(row.read<int>('local_revision'), fields);
    });
    _check(session);
    return result;
  });
}
