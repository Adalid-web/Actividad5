part of 'local_auth.dart';

// A foreground, explicit QA-only sync. No tokens or remote credentials are
// stored. A binding is immutable, and a request is frozen BEFORE transmission.
final class FarmSyncResult {
  final int uploaded, downloaded, localOnly;
  final String state;
  const FarmSyncResult(
    this.uploaded,
    this.downloaded,
    this.localOnly,
    this.state,
  );
}

final class _SyncKind {
  final String snapshot, ack, insert, update, read, create, edit, archive;
  final List<String> fields, mutable, types;
  final String? parentField, parentKind, children;
  const _SyncKind(
    this.snapshot,
    this.ack,
    this.insert,
    this.update,
    this.read,
    this.create,
    this.edit,
    this.archive,
    this.fields,
    this.mutable,
    this.types, {
    this.parentField,
    this.parentKind,
    this.children,
  });
}

const _syncKinds = <String, _SyncKind>{
  'producer': _SyncKind(
    farmProducerSnapshot,
    syncProducerAck,
    syncProducerInsert,
    syncProducerUpdate,
    'producer.read',
    'producer.create',
    'producer.update',
    'producer.archive',
    ['full_name', 'community'],
    ['full_name', 'community'],
    ['text', 'text'],
    children: syncProducerChildren,
  ),
  'plot': _SyncKind(
    farmPlotSnapshot,
    syncPlotAck,
    syncPlotInsert,
    syncPlotUpdate,
    'plot.read',
    'plot.create',
    'plot.update',
    'plot.archive',
    ['producer_id', 'name', 'location', 'area_hectares'],
    ['name', 'location', 'area_hectares'],
    ['id', 'text', 'text', 'area'],
    parentField: 'producer_id',
    parentKind: 'producer',
    children: syncPlotChildren,
  ),
  'cropBatch': _SyncKind(
    farmCropSnapshot,
    syncCropAck,
    syncCropInsert,
    syncCropUpdate,
    'crop.read',
    'crop.create',
    'crop.update',
    'crop.archive',
    [
      'plot_id',
      'crop_name',
      'variety',
      'planting_date',
      'estimated_harvest_date',
      'status',
    ],
    [
      'crop_name',
      'variety',
      'planting_date',
      'estimated_harvest_date',
      'status',
    ],
    ['id', 'text', 'optional', 'date', 'optionalDate', 'status'],
    parentField: 'plot_id',
    parentKind: 'plot',
    children: syncCropChildren,
  ),
  'activity': _SyncKind(
    farmActivitySnapshot,
    syncActivityAck,
    syncActivityInsert,
    syncActivityUpdate,
    'activity.read',
    'activity.create',
    'activity.update',
    'activity.cancel',
    [
      'crop_batch_id',
      'activity_type',
      'description',
      'performed_at',
      'harvest_quantity_milli',
      'harvest_unit',
    ],
    [
      'activity_type',
      'description',
      'performed_at',
      'harvest_quantity_milli',
      'harvest_unit',
    ],
    [
      'id',
      'activity',
      'optional',
      'timestamp',
      'optionalQuantity',
      'optionalUnit',
    ],
    parentField: 'crop_batch_id',
    parentKind: 'cropBatch',
  ),
};
Map<String, Object?> _syncMap(Object? value) {
  if (value is! Map<String, dynamic>) throw const FarmConflict();
  return Map<String, Object?>.from(value);
}

bool _syncId(Object? value) =>
    value is String &&
    RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    ).hasMatch(value) &&
    value != '00000000-0000-0000-0000-000000000000';
int _syncInt(Object? value, {int min = 0}) {
  if (value is! int || value < min || value > 9007199254740991) {
    throw const FarmConflict();
  }
  return value;
}

bool _syncEqual(Map<String, Object?> a, Map<String, Object?> b) =>
    a.length == b.length &&
    a.entries.every((e) => b.containsKey(e.key) && b[e.key] == e.value);
Map<String, Object?> _syncPayload(String type, String id, Object? value) {
  final kind = _syncKinds[type];
  if (kind == null || !_syncId(id)) throw const FarmConflict();
  final p = _syncMap(value),
      keys = {'id', ...kind.fields, 'created_at', 'updated_at', 'is_deleted'};
  if (p.length != keys.length ||
      !p.keys.every(keys.contains) ||
      p['id'] != id ||
      !AgriculturalQa._timestamp(p['created_at']) ||
      !AgriculturalQa._timestamp(p['updated_at']) ||
      !const [0, 1].contains(p['is_deleted']) ||
      p['is_deleted'] is! int) {
    throw const FarmConflict();
  }
  for (var i = 0; i < kind.fields.length; i++) {
    final v = p[kind.fields[i]], t = kind.types[i];
    if (!(t == 'id'
        ? _syncId(v)
        : t == 'status'
        ? const ['planned', 'active', 'harvested', 'archived'].contains(v)
        : AgriculturalQa._valid(t, v))) {
      throw const FarmConflict();
    }
  }
  if (type == 'cropBatch' &&
      p['estimated_harvest_date'] != null &&
      (p['estimated_harvest_date'] as String).compareTo(
            p['planting_date'] as String,
          ) <
          0) {
    throw const FarmConflict();
  }
  if (type == 'activity') {
    if (p['activity_type'] == 'harvest') {
      if (p['harvest_quantity_milli'] is! int || p['harvest_unit'] is! String) {
        throw const FarmConflict();
      }
      AgriculturalQa._quantity(
        p['harvest_quantity_milli'] as int,
        p['harvest_unit'] as String,
      );
    } else if (p['harvest_quantity_milli'] != null ||
        p['harvest_unit'] != null) {
      throw const FarmConflict();
    }
  }
  return p;
}

extension FarmSynchronization on LocalAuth {
  Future<String> _syncOwner(LocalSession session, String org) async {
    if (!farmSyncEnabled || !_syncId(org)) throw const AuthDenied();
    final actor = (await _portableOwner(session, org)).read<String>('id');
    if ((await _select(syncOwnerOnly, [org])).single.read<int>('n') != 1 ||
        (await _select(syncOwnerRole, [org, actor])).single.read<int>('n') !=
            1 ||
        (!inventoryClientEnabled &&
            (await _select(syncInventoryBlock, [org])).isNotEmpty) ||
        (inventoryClientEnabled &&
            (await _select(inventoryUntracked, [org])).isNotEmpty) ||
        (await _select(syncUntracked, [org])).isNotEmpty) {
      throw const AuthDenied();
    }
    _check(session);
    return actor;
  }

  Future<void> _syncPermit(
    LocalSession session,
    String org,
    _SyncKind kind,
    String op,
  ) async {
    final permission = switch (op) {
      'create' => kind.create,
      'update' => kind.edit,
      'archive' => kind.archive,
      _ => throw const AuthDenied(),
    };
    await _farmActor(session, org, permission, kind.read);
  }

  Future<QueryRow?> _syncRow(String org, String type, String id) async {
    final rows = await _select(_syncKinds[type]!.snapshot, [org, id]);
    return rows.isEmpty ? null : rows.single;
  }

  Future<void> _syncChanged(LocalSession session) => _farmChanged(session);
  Future<int> _syncCheckpoint(String org) async {
    final rows = await _select(syncCursor, [org]);
    return rows.isEmpty
        ? 0
        : _syncInt(int.tryParse(rows.single.read<String>('cursor')));
  }

  Future<QueryRow?> _syncFreeze(
    LocalSession session,
    String org,
  ) => _db.transaction(() async {
    await _syncOwner(session, org);
    final rows = await _select(syncNext, [org]);
    if (rows.isEmpty) return null;
    final row = rows.single, status = row.read<String>('status');
    if (status != 'pending' && status != 'syncing') return row;
    final type = row.read<String>('entity_type'),
        id = row.read<String>('entity_id'),
        op = row.read<String>('operation_type');
    final kind = _syncKinds[type]!, revision = row.read<int>('local_revision');
    await _syncPermit(session, org, kind, op);
    _syncPayload(type, id, jsonDecode(row.read<String>('payload')));
    if (type == 'producer' &&
        (await _select(syncProducerPhone, [org, id])).isNotEmpty) {
      throw const FarmConflict();
    }
    final current = await _syncRow(org, type, id);
    if (current == null || current.read<int>('local_revision') < revision) {
      throw const FarmConflict();
    }
    final base = row.read<int>('base_version'),
        version = current.read<int>('server_version');
    if (status == 'syncing') {
      // Retries replay exactly the previously persisted envelope.
      if (version != base) throw const FarmConflict();
      return row;
    }
    if (op == 'create' && (version != 0 || base != 0 || revision != 1)) {
      throw const FarmConflict();
    }
    if (version != base) {
      // Only rebase on our own immediately preceding ACK, never a foreign edit.
      final previous = await _db
          .customSelect(
            syncPrevious,
            variables: [
              Variable<String>(org),
              Variable<String>(type),
              Variable<String>(id),
              Variable<int>(revision - 1),
            ],
          )
          .get();
      if (previous.length != 1 ||
          previous.single.read<int>('base_version') + 1 != version ||
          base > version) {
        throw const FarmConflict();
      }
    }
    if (op != 'create' && (version == 0 || revision < 2)) {
      throw const FarmConflict();
    }
    await _db.customStatement(syncPrepare, [
      version,
      org,
      row.read<String>('operation_id'),
    ]);
    await _syncChanged(session);
    return (await _select(syncNext, [org])).single;
  });
  Future<void> _syncAckReceipt(
    LocalSession session,
    String org,
    QueryRow row,
    Object? receipt,
  ) => _db.transaction(() async {
    final actor = await _syncOwner(session, org);
    final type = row.read<String>('entity_type'),
        id = row.read<String>('entity_id'),
        op = row.read<String>('operation_id');
    final base = row.read<int>('base_version'),
        revision = row.read<int>('local_revision'),
        kind = _syncKinds[type]!;
    await _syncPermit(session, org, kind, row.read<String>('operation_type'));
    final r = _syncMap(receipt), version = _syncInt(r['version'], min: 1);
    _syncInt(r['cursor'], min: 1);
    if (r.length != 4 ||
        r['operationId'] != op ||
        r['entityId'] != id ||
        version != base + 1) {
      throw const FarmConflict();
    }
    await _db.customStatement(syncAck, [org, op, base]);
    await _syncChanged(session);
    await _db.customStatement(kind.ack, [
      version,
      revision,
      org,
      id,
      base,
      revision,
    ]);
    await _syncChanged(session);
    await _db.customStatement(syncCloseConfirmedConflict, [_now(), org, op]);
    await _db.customStatement(farmAudit, [
      newId(),
      org,
      actor,
      'local.sync.ack',
      id,
      _now(),
    ]);
    _check(session);
  });
  Future<void> _syncError(
    LocalSession session,
    String org,
    QueryRow row,
    int status,
  ) => _db.transaction(() async {
    final actor = await _syncOwner(session, org),
        op = row.read<String>('operation_id');
    if (status == 0 || status == 408 || status == 429 || status >= 500) {
      final exponent = row.read<int>('retry_count').clamp(0, 8).toInt();
      final delay = (1 << exponent) + Random.secure().nextInt(5);
      await _db.customStatement(syncRetry, [
        DateTime.now().toUtc().add(Duration(seconds: delay)).toIso8601String(),
        org,
        op,
      ]);
      await _syncChanged(session);
    } else {
      final code = status == 409
          ? 'version_conflict'
          : (status == 401 || status == 403
                ? 'authorization_denied'
                : 'request_rejected');
      await _db.customStatement(syncReject, [
        status == 409 ? 'conflict' : 'failed',
        code,
        org,
        op,
      ]);
      await _syncChanged(session);
      if (status == 409) {
        await _db.customStatement(syncConflict, [
          newId(),
          org,
          op,
          row.read<String>('payload'),
          jsonEncode({'code': code}),
          _now(),
        ]);
      }
      await _db.customStatement(farmAudit, [
        newId(),
        org,
        actor,
        'local.sync.rejected',
        row.read<String>('entity_id'),
        _now(),
      ]);
      _check(session);
    }
  });
  Future<void> _syncApplyChange(
    LocalSession session,
    String org,
    String actor,
    Map<String, Object?> change,
  ) async {
    final id = change['entityId'],
        type = change['entityType'],
        archived = change['archived'];
    if (change.length != 6 ||
        !_syncId(id) ||
        type is! String ||
        !_syncKinds.containsKey(type) ||
        archived is! bool) {
      throw const FarmConflict();
    }
    final entity = id as String,
        kind = _syncKinds[type]!,
        version = _syncInt(change['version'], min: 1),
        payload = _syncPayload(type, entity, change['payload']);
    if ((payload['is_deleted'] == 1) != archived) throw const FarmConflict();
    final old = await _syncRow(org, type, entity);
    if (type == 'producer' &&
        (await _select(syncProducerPhone, [org, entity])).isNotEmpty) {
      throw const FarmConflict();
    }
    if (old != null && old.read<int>('server_version') >= version) {
      await _syncPermit(session, org, kind, archived ? 'archive' : 'update');
      if (old.read<int>('server_version') == version &&
          _syncEqual(
            _syncMap(jsonDecode(old.read<String>('payload'))),
            payload,
          )) {
        return;
      }
      final history = await _db
          .customSelect(
            syncReceiptHistory,
            variables: [
              Variable<String>(org),
              Variable<String>(type),
              Variable<String>(entity),
              Variable<int>(version),
            ],
          )
          .get();
      if (history.length == 1 &&
          _syncEqual(
            _syncMap(jsonDecode(history.single.read<String>('payload'))),
            payload,
          )) {
        return;
      }
      throw const FarmConflict();
    }
    await _syncPermit(
      session,
      org,
      kind,
      old == null
          ? 'create'
          : archived
          ? 'archive'
          : 'update',
    );
    if (kind.parentField != null) {
      final parent = await _syncRow(
        org,
        kind.parentKind!,
        payload[kind.parentField] as String,
      );
      if (parent == null ||
          _syncMap(jsonDecode(parent.read<String>('payload')))['is_deleted'] !=
              0) {
        throw const FarmConflict();
      }
      if (type == 'activity' &&
          !const ['planned', 'active'].contains(
            _syncMap(jsonDecode(parent.read<String>('payload')))['status'],
          )) {
        throw const FarmConflict();
      }
    }
    if (archived &&
        kind.children != null &&
        (await _select(kind.children!, [org, entity])).isNotEmpty) {
      throw const FarmConflict();
    }
    if (old == null) {
      if (version != 1 ||
          archived ||
          (type == 'cropBatch' && payload['status'] != 'planned')) {
        throw const FarmConflict();
      }
      await _db.customStatement(kind.insert, [
        entity,
        org,
        ...kind.fields.map((f) => payload[f]),
        payload['created_at'],
        payload['updated_at'],
        payload['is_deleted'],
        version,
      ]);
    } else {
      final previous = _syncMap(jsonDecode(old.read<String>('payload')));
      if (old.read<int>('server_version') != version - 1 ||
          previous['is_deleted'] != 0 ||
          previous['created_at'] != payload['created_at'] ||
          (kind.parentField != null &&
              previous[kind.parentField] != payload[kind.parentField])) {
        throw const FarmConflict();
      }
      if (archived && kind.fields.any((f) => previous[f] != payload[f])) {
        throw const FarmConflict();
      }
      if (type == 'cropBatch' && !archived) {
        final transition = '${previous['status']}:${payload['status']}';
        if (!const [
          'planned:planned',
          'planned:active',
          'active:active',
          'active:harvested',
        ].contains(transition)) {
          throw const FarmConflict();
        }
        if (transition == 'active:harvested' &&
            (await _select(syncCropHasHarvest, [org, entity])).isEmpty) {
          throw const FarmConflict();
        }
      }
      await _db.customStatement(kind.update, [
        ...kind.mutable.map((f) => payload[f]),
        payload['updated_at'],
        payload['is_deleted'],
        version,
        org,
        entity,
        version - 1,
      ]);
    }
    await _syncChanged(session);
    await _db.customStatement(farmAudit, [
      newId(),
      org,
      actor,
      'local.sync.download',
      entity,
      _now(),
    ]);
    _check(session);
  }

  Future<int> _syncApplyPage(
    LocalSession session,
    String org,
    int after,
    Object? response,
  ) => _db.transaction(() async {
    final actor = await _syncOwner(session, org);
    if (response is! List ||
        response.length > 50 ||
        await _syncCheckpoint(org) != after ||
        (await _select(syncPullBlocked, [org])).isNotEmpty) {
      throw const FarmConflict();
    }
    var cursor = after;
    for (final item in response) {
      final c = _syncMap(item);
      if (_syncInt(c['cursor'], min: 1) != cursor + 1) {
        throw const FarmConflict();
      }
      await _syncApplyChange(session, org, actor, c);
      cursor++;
    }
    // Same SQLite transaction as every downloaded row and its audit event.
    if (cursor != after) {
      await _db.customStatement(syncAdvance, [org, cursor.toString()]);
    }
    _check(session);
    return response.length;
  });
  // A user may retry the FIRST blocked exact envelope, only after the saved
  // remote identity has been verified and local/online reauthentication.
  // A paired inventory consumption is reopened atomically, never individually.
  Future<void> _reopenExactConflict(
    LocalSession session,
    String org,
    String requested,
  ) => _db.transaction(() async {
    final actor = await _syncOwner(session, org);
    final farm = await _select(syncNext, [org]);
    final group = <QueryRow>[];
    if (farm.isNotEmpty) {
      final row = farm.single;
      if (row.read<String>('operation_id') != requested ||
          row.read<String>('status') != 'conflict') {
        throw const FarmConflict();
      }
      final type = row.read<String>('entity_type'),
          id = row.read<String>('entity_id'),
          kind = _syncKinds[type]!;
      await _syncPermit(session, org, kind, row.read<String>('operation_type'));
      _syncPayload(type, id, jsonDecode(row.read<String>('payload')));
      if (type == 'producer' &&
          (await _select(syncProducerPhone, [org, id])).isNotEmpty) {
        throw const FarmConflict();
      }
      final current = await _syncRow(org, type, id);
      if (current == null ||
          current.read<int>('server_version') !=
              row.read<int>('base_version') ||
          current.read<int>('local_revision') <
              row.read<int>('local_revision')) {
        throw const FarmConflict();
      }
      group.add(row);
    } else {
      if (!inventoryClientEnabled) throw const AuthDenied();
      final next = await _select(inventoryNext, [org]);
      if (next.length != 1) throw const FarmConflict();
      final first = next.single;
      group.add(first);
      if (first.read<String>('entity_type') == 'activityInput') {
        final pair = await _select(inventoryPair, [
          org,
          first.read<String>('entity_id'),
        ]);
        if (pair.length != 1) throw const FarmConflict();
        group.add(pair.single);
      }
      if (!group.any((r) => r.read<String>('operation_id') == requested)) {
        throw const FarmConflict();
      }
      final envelopes = _inventoryBatch(group.map(_inventoryEnvelope).toList());
      for (final op in envelopes) {
        await _inventoryPermission(session, org, op);
        if (op['entityType'] == 'input') {
          final current = (await _select(farmInputSnapshot, [
            org,
            op['entityId'] as String,
          ])).single;
          if (current.read<int>('server_version') != op['baseVersion'] ||
              current.read<int>('local_revision') <
                  (op['localRevision'] as int)) {
            throw const FarmConflict();
          }
        }
      }
    }
    for (final row in group) {
      if (row.read<String>('status') != 'conflict') throw const FarmConflict();
      final id = row.read<String>('operation_id');
      await _db.customStatement(syncReopenConflict, [org, id]);
      await _syncChanged(session);
      if ((await _select(syncReopenState, [
            org,
            id,
          ])).single.read<String>('status') !=
          'syncing') {
        throw const FarmConflict();
      }
      await _memberAudit(session, org, actor, 'local.sync.exact_retry', id);
      _check(session);
    }
  });
  Future<FarmSyncResult> synchronizeFarm(
    String org, {
    required String localPassword,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required bool consent,
    String? retryConflictId,
  }) => _exclusive(() async {
    final session = _require();
    if (!farmSyncEnabled ||
        !consent ||
        retryConflictId != null && !_syncId(retryConflictId) ||
        localPassword == onlinePassword ||
        onlineUser.trim().isEmpty ||
        onlineOrganization.trim().isEmpty) {
      throw const AuthDenied();
    }
    await _syncOwner(session, org);
    await _portableReauthenticate(session, org, localPassword);
    final transport = FarmSyncTransport(
      server,
      authorized: () => identical(this.session, session),
    );
    var uploaded = 0, downloaded = 0, state = 'limited';
    try {
      await transport.login(onlineUser, onlinePassword);
      _check(session);
      final organizations = await transport.organizations();
      _check(session);
      final owners = organizations
          .map(_syncMap)
          .where(
            (o) =>
                o['role'] == 'Owner' &&
                _syncId(o['id']) &&
                o['name'] == onlineOrganization.trim(),
          )
          .toList();
      final saved = await _select(syncBinding, [org]);
      final binding = saved.isEmpty
          ? null
          : _syncMap(jsonDecode(saved.single.read<String>('cursor')));
      if (retryConflictId != null && binding == null) throw const AuthDenied();
      final eligible = binding == null
          ? owners
          : owners.where((o) => o['id'] == binding['remoteOrg']).toList();
      if (eligible.length != 1) throw const AuthDenied();
      final remote = eligible.single['id'] as String;
      final identity = _syncMap(await transport.identity(remote));
      _check(session);
      if (identity['organizationId'] != remote ||
          identity['role'] != 'Owner' ||
          !_syncId(identity['accountId'])) {
        throw const AuthDenied();
      }
      if (inventoryClientEnabled) {
        await transport.inventoryPull(remote, await _inventoryCheckpoint(org));
        _check(session);
      }
      final proposed = <String, Object?>{
        'origin': transport.origin.origin,
        'remoteOrg': remote,
        'remoteUser': identity['accountId'],
        'localUser': session.userId,
      };
      if (binding != null && !_syncEqual(binding, proposed)) {
        throw const AuthDenied();
      }
      await _db.transaction(() async {
        final actor = await _syncOwner(session, org);
        if (binding == null &&
            ((inventoryClientEnabled &&
                    (await _select(inventoryPreviouslySent, [
                      org,
                    ])).isNotEmpty) ||
                (await _select(syncPreviouslySent, [org])).isNotEmpty ||
                (await _select(syncBindingDuplicate, [
                  org,
                  transport.origin.origin,
                  remote,
                ])).isNotEmpty)) {
          throw const AuthDenied();
        }
        await _db.customStatement(syncBind, [org, jsonEncode(proposed)]);
        final existing = (await _select(syncBinding, [org])).single;
        if (!_syncEqual(
          _syncMap(jsonDecode(existing.read<String>('cursor'))),
          proposed,
        )) {
          throw const AuthDenied();
        }
        await _memberAudit(
          session,
          org,
          actor,
          binding == null ? 'local.sync.bound' : 'local.sync.authorized',
          org,
        );
        _check(session);
      });
      if (retryConflictId != null) {
        await _reopenExactConflict(session, org, retryConflictId);
      }
      for (var i = 0; i < 8; i++) {
        final row = await _syncFreeze(session, org);
        if (row == null) {
          state = 'ready';
          break;
        }
        final status = row.read<String>('status');
        if (status != 'syncing') {
          state = 'conflict';
          break;
        }
        final next = row.readNullable<String>('next_attempt_at');
        if (next != null &&
            DateTime.parse(next).isAfter(DateTime.now().toUtc())) {
          state = 'retry';
          break;
        }
        final envelope = <String, Object?>{
          'operationId': row.read<String>('operation_id'),
          'entityId': row.read<String>('entity_id'),
          'entityType': row.read<String>('entity_type'),
          'operationType': row.read<String>('operation_type'),
          'baseVersion': row.read<int>('base_version'),
          'localRevision': row.read<int>('local_revision'),
          'payload': jsonDecode(row.read<String>('payload')),
        };
        _check(session);
        Object? receipt;
        try {
          receipt = await transport.push(remote, envelope);
        } on FarmSyncHttpError catch (e) {
          await _syncError(session, org, row, e.status);
          state = e.status == 409
              ? 'conflict'
              : (e.status == 401 || e.status == 403
                    ? 'denied'
                    : (e.status == 408 || e.status == 429 || e.status >= 500
                          ? 'retry'
                          : 'rejected'));
          break;
        } on Exception {
          await _syncError(session, org, row, 0);
          state = 'retry';
          break;
        }
        await _syncAckReceipt(session, org, row, receipt);
        uploaded++;
      }
      if (state == 'ready' || state == 'limited') {
        await _syncOwner(session, org);
        if ((await _select(syncPullBlocked, [org])).isEmpty) {
          final after = await _syncCheckpoint(org);
          _check(session);
          final page = await transport.pull(remote, after);
          _check(session);
          downloaded = await _syncApplyPage(session, org, after, page);
          state = downloaded == 50 ? 'limited' : 'complete';
        }
      }
      if (inventoryClientEnabled &&
          (state == 'complete' || state == 'limited') &&
          (await _select(syncPullBlocked, [org])).isEmpty) {
        // First finish the agricultural feed so referenced activities exist.
        // A full page may still contain prerequisites; defer until the next pass.
        if (state == 'complete') {
          for (var i = 0; i < 8; i++) {
            final List<Map<String, Object?>> batch;
            try {
              batch = await _inventoryFreeze(session, org);
            } on AuthDelayed {
              state = 'retry';
              break;
            } on FarmConflict {
              state = 'conflict';
              break;
            }
            if (batch.isEmpty) {
              break;
            }
            Object? receipt;
            try {
              receipt = await transport.inventoryPush(remote, batch);
            } on FarmSyncHttpError catch (e) {
              await _inventoryError(session, org, batch, e.status);
              state = e.status == 409
                  ? 'conflict'
                  : (e.status == 401 || e.status == 403
                        ? 'denied'
                        : (e.status == 408 || e.status == 429 || e.status >= 500
                              ? 'retry'
                              : 'rejected'));
              break;
            } on Exception {
              await _inventoryError(session, org, batch, 0);
              state = 'retry';
              break;
            }
            await _inventoryAck(session, org, batch, receipt);
            uploaded += batch.length;
          }
          if (state == 'complete') {
            if ((await _select(inventoryNext, [org])).isNotEmpty) {
              state = 'limited';
            } else {
              final after = await _inventoryCheckpoint(org);
              final page = await transport.inventoryPull(remote, after);
              _check(session);
              // Failure rolls back every imported movement and the cursor.
              final count = await _inventoryApplyPage(
                session,
                org,
                after,
                page,
              );
              downloaded += count;
              if (count == 20) state = 'limited';
            }
          }
        }
      }
      final localOnly = (await _select(syncLocalOnly, [
        org,
      ])).single.read<int>('n');
      _check(session);
      return FarmSyncResult(uploaded, downloaded, localOnly, state);
    } finally {
      await transport.close();
    }
  });
}

final class FarmSyncReview {
  final String id, kind, operation, status, reason, created, localPayload;
  final String? remoteEvidence, reviewedAt;
  final int baseVersion, localRevision;
  const FarmSyncReview(
    this.id,
    this.kind,
    this.operation,
    this.status,
    this.reason,
    this.created,
    this.localPayload,
    this.remoteEvidence,
    this.reviewedAt,
    this.baseVersion,
    this.localRevision,
  );
}

extension FarmSyncReviewAccess on LocalAuth {
  Future<List<FarmSyncReview>> syncReviews(String org, {String? after}) =>
      _exclusive(() async {
        final session = _require();
        if (!farmSyncEnabled || after != null && !_syncId(after)) {
          throw const AuthDenied();
        }
        final result = await _db.transaction(() async {
          await _portableOwner(session, org);
          final rows = await _select(syncReviewRows, [
            org,
            session.userId,
            after ?? '',
          ]);
          _check(session);
          return List<FarmSyncReview>.unmodifiable(
            rows.map(
              (r) => FarmSyncReview(
                r.read<String>('operation_id'),
                r.read<String>('entity_type'),
                r.read<String>('operation_type'),
                r.read<String>('status'),
                r.readNullable<String>('last_error_code') ?? 'unknown',
                r.read<String>('created_at'),
                r.read<String>('payload'),
                r.readNullable<String>('remote_payload'),
                r.readNullable<String>('reviewed_at'),
                r.read<int>('base_version'),
                r.read<int>('local_revision'),
              ),
            ),
          );
        });
        _check(session);
        return result;
      });
  Future<Map<String, Object?>> previewSyncConflict(
    String org,
    String operation, {
    required String localPassword,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required bool consent,
  }) => _exclusive(() async {
    final session = _require();
    if (!farmSyncEnabled ||
        !consent ||
        !_syncId(operation) ||
        localPassword == onlinePassword ||
        onlineUser.trim().isEmpty ||
        onlineOrganization.trim().isEmpty) {
      throw const AuthDenied();
    }
    await _portableReauthenticate(session, org, localPassword);
    Future<({String kind, String id, String snapshot, String binding})>
    read() async {
      await _syncOwner(session, org);
      final saved = await _select(syncBinding, [org]);
      if (saved.length != 1) throw const AuthDenied();
      final rows = await _select(inventoryOutboxById, [org, operation]);
      if (rows.length != 1 ||
          rows.single.read<String>('status') != 'conflict') {
        throw const FarmConflict();
      }
      final row = rows.single,
          entity = row.read<String>('entity_type'),
          id = row.read<String>('entity_id');
      final envelope = _inventoryEnvelope(row);
      final String kind, target;
      if (_syncKinds.containsKey(entity)) {
        await _syncPermit(
          session,
          org,
          _syncKinds[entity]!,
          row.read<String>('operation_type'),
        );
        _syncPayload(entity, id, envelope['payload']);
        kind = entity;
        target = id;
      } else {
        if (!inventoryClientEnabled) throw const AuthDenied();
        await _inventoryPermission(session, org, envelope);
        final payload = _inventoryPayload(envelope);
        kind = 'input';
        target = entity == 'input' ? id : payload['input_id'] as String;
      }
      _check(session);
      return (
        kind: kind,
        id: target,
        snapshot: jsonEncode(envelope),
        binding: saved.single.read<String>('cursor'),
      );
    }

    final local = await _db.transaction(read),
        binding = _syncMap(jsonDecode(local.binding));
    final transport = FarmSyncTransport(
      server,
      authorized: () => identical(this.session, session),
    );
    try {
      await transport.login(onlineUser, onlinePassword);
      _check(session);
      final organizations = await transport.organizations();
      _check(session);
      final eligible = organizations
          .map(_syncMap)
          .where(
            (o) =>
                o['role'] == 'Owner' &&
                o['id'] == binding['remoteOrg'] &&
                o['name'] == onlineOrganization.trim(),
          )
          .toList();
      if (eligible.length != 1 || !_syncId(eligible.single['id'])) {
        throw const AuthDenied();
      }
      final remote = eligible.single['id'] as String,
          identity = _syncMap(await transport.identity(remote));
      _check(session);
      if (identity['organizationId'] != remote ||
          identity['role'] != 'Owner' ||
          !_syncId(identity['accountId']) ||
          !_syncEqual(binding, {
            'origin': transport.origin.origin,
            'remoteOrg': remote,
            'remoteUser': identity['accountId'],
            'localUser': session.userId,
          })) {
        throw const AuthDenied();
      }
      final result = _syncMap(
        await transport.remoteRecord(remote, local.kind, local.id),
      );
      _check(session);
      if (result.length != 7 ||
          !const [
            'entityId',
            'entityType',
            'exists',
            'version',
            'payload',
            'balanceMilli',
            'archived',
          ].every(result.containsKey) ||
          result['entityId'] != local.id ||
          result['entityType'] != local.kind ||
          result['exists'] is! bool) {
        throw const FarmConflict();
      }
      if (result['exists'] == true) {
        _syncInt(result['version'], min: 1);
        if (result['archived'] is! bool) throw const FarmConflict();
        if (local.kind == 'input') {
          _syncInt(result['balanceMilli']);
          final p = _syncMap(result['payload']);
          _inventoryPayload({
            'operationId': operation,
            'entityId': local.id,
            'entityType': 'input',
            'operationType': 'create',
            'baseVersion': 0,
            'localRevision': 1,
            'payload': p,
          });
          if (result['archived'] != false) throw const FarmConflict();
        } else {
          final p = _syncPayload(local.kind, local.id, result['payload']);
          if ((p['is_deleted'] == 1) != result['archived'] ||
              result['balanceMilli'] != null) {
            throw const FarmConflict();
          }
        }
      } else if (result['version'] != null ||
          result['payload'] != null ||
          result['balanceMilli'] != null ||
          result['archived'] != null) {
        throw const FarmConflict();
      }
      return await _db.transaction(() async {
        final fresh = await read();
        if (fresh != local) throw const FarmConflict();
        _check(session);
        return Map<String, Object?>.unmodifiable(result);
      });
    } finally {
      await transport.close();
    }
  });
  // Explicitly discard only an isolated stale producer metadata update. The
  // server confirms absence of its receipt and a monotonic remote version.
  // The original operation remains failed (never synced) and all downloaded
  // revisions, resolution evidence and cursor commit in one SQLite transaction.
  Future<int> acceptRemoteProducerConflict(
    String org,
    String operation,
    int expectedVersion, {
    required String localPassword,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required bool consent,
    String kind = 'producer',
  }) => _exclusive(() async {
    final session = _require();
    if (!const ['producer', 'plot'].contains(kind) ||
        !farmSyncEnabled ||
        !consent ||
        !_syncId(operation) ||
        expectedVersion < 2 ||
        localPassword == onlinePassword ||
        onlineUser.trim().isEmpty ||
        onlineOrganization.trim().isEmpty) {
      throw const AuthDenied();
    }
    await _portableReauthenticate(session, org, localPassword);
    Future<
      ({
        String binding,
        String envelope,
        int after,
        String payload,
        int revision,
        int base,
        String id,
      })
    >
    read() async {
      await _syncOwner(session, org);
      final pending = await _select(syncDiscardPending, [org]);
      if (pending.length != 1) throw const FarmConflict();
      final row = pending.single;
      if (row.read<String>('operation_id') != operation ||
          row.read<String>('entity_type') != kind ||
          row.read<String>('operation_type') != 'update' ||
          row.read<String>('status') != 'conflict') {
        throw const FarmConflict();
      }
      await _syncPermit(session, org, _syncKinds[kind]!, 'update');
      final id = row.read<String>('entity_id'),
          base = row.read<int>('base_version'),
          revision = row.read<int>('local_revision');
      final payload = row.read<String>('payload');
      final parsed = _syncPayload(kind, id, jsonDecode(payload));
      final current = await _syncRow(org, kind, id);
      if (base < 1 ||
          expectedVersion <= base ||
          current == null ||
          current.read<int>('server_version') != base ||
          current.read<int>('local_revision') != revision ||
          !_syncEqual(
            parsed,
            _syncPayload(kind, id, jsonDecode(current.read<String>('payload'))),
          ) ||
          kind == 'producer' &&
              (await _select(syncProducerPhone, [org, id])).isNotEmpty) {
        throw const FarmConflict();
      }
      final bindings = await _select(syncBinding, [org]);
      if (bindings.length != 1) throw const AuthDenied();
      final after = await _syncCheckpoint(org);
      _check(session);
      return (
        binding: bindings.single.read<String>('cursor'),
        envelope: jsonEncode(_inventoryEnvelope(row)),
        after: after,
        payload: payload,
        revision: revision,
        base: base,
        id: id,
      );
    }

    final local = await _db.transaction(read),
        binding = _syncMap(jsonDecode(local.binding));
    final transport = FarmSyncTransport(
      server,
      authorized: () => identical(this.session, session),
    );
    try {
      await transport.login(onlineUser, onlinePassword);
      _check(session);
      final organizations = await transport.organizations();
      _check(session);
      final eligible = organizations
          .map(_syncMap)
          .where(
            (o) =>
                o['role'] == 'Owner' &&
                o['id'] == binding['remoteOrg'] &&
                o['name'] == onlineOrganization.trim(),
          )
          .toList();
      if (eligible.length != 1 || !_syncId(eligible.single['id'])) {
        throw const AuthDenied();
      }
      final remote = eligible.single['id'] as String,
          identity = _syncMap(await transport.identity(remote));
      _check(session);
      if (identity['organizationId'] != remote ||
          identity['role'] != 'Owner' ||
          !_syncId(identity['accountId']) ||
          !_syncEqual(binding, {
            'origin': transport.origin.origin,
            'remoteOrg': remote,
            'remoteUser': identity['accountId'],
            'localUser': session.userId,
          })) {
        throw const AuthDenied();
      }
      final envelope = _syncMap(jsonDecode(local.envelope));
      final proof = _syncMap(
        kind == 'producer'
            ? await transport.acceptRemoteProducer(
                remote,
                local.after,
                expectedVersion,
                envelope,
              )
            : await transport.acceptRemotePlot(
                remote,
                local.after,
                expectedVersion,
                envelope,
              ),
      );
      _check(session);
      if (proof.length != 6 ||
          proof['operationId'] != operation ||
          proof['entityId'] != local.id ||
          proof['baseVersion'] != local.base ||
          proof['remoteVersion'] != expectedVersion) {
        throw const FarmConflict();
      }
      final base = _syncPayload(kind, local.id, proof['basePayload']),
          original = _syncPayload(kind, local.id, jsonDecode(local.payload));
      if (base['created_at'] != original['created_at'] ||
          base['is_deleted'] != 0 ||
          original['is_deleted'] != 0 ||
          kind == 'plot' && base['producer_id'] != original['producer_id']) {
        throw const FarmConflict();
      }
      final page = proof['page'];
      if (page is! List || page.isEmpty || page.length > 50) {
        throw const FarmConflict();
      }
      var cursor = local.after, version = local.base;
      Map<String, Object?>? last;
      for (final item in page) {
        final change = _syncMap(item);
        if (_syncInt(change['cursor'], min: 1) != ++cursor) {
          throw const FarmConflict();
        }
        if (change['entityId'] == local.id &&
            _syncInt(change['version'], min: 1) > local.base) {
          if (change['entityType'] != kind ||
              change['archived'] != false ||
              change['version'] != ++version) {
            throw const FarmConflict();
          }
          last = _syncPayload(kind, local.id, change['payload']);
          if (kind == 'plot' && last['producer_id'] != base['producer_id']) {
            throw const FarmConflict();
          }
        }
      }
      if (version != expectedVersion ||
          last == null ||
          last['is_deleted'] != 0) {
        throw const FarmConflict();
      }
      return await _db.transaction(() async {
        if (await read() != local) throw const FarmConflict();
        final actor = await _syncOwner(session, org);
        // Verify a retained own ACK if available; imported bases use the trusted
        // server historical version. Never create a fake ACK for the rejected edit.
        final history = await _db
            .customSelect(
              syncReceiptHistory,
              variables: [
                Variable<String>(org),
                Variable<String>(kind),
                Variable<String>(local.id),
                Variable<int>(local.base),
              ],
            )
            .get();
        if (history.length > 1 ||
            history.isNotEmpty &&
                !_syncEqual(
                  _syncPayload(
                    kind,
                    local.id,
                    jsonDecode(history.single.read<String>('payload')),
                  ),
                  base,
                )) {
          throw const FarmConflict();
        }
        if (kind == 'producer') {
          await _db.customStatement(syncDiscardRestoreBase, [
            base['full_name'],
            base['community'],
            base['updated_at'],
            org,
            local.id,
            local.base,
            local.revision,
          ]);
        } else {
          await _db.customStatement(syncDiscardRestorePlot, [
            base['name'],
            base['location'],
            base['area_hectares'],
            base['updated_at'],
            org,
            local.id,
            local.base,
            local.revision,
            base['producer_id'],
          ]);
        }
        await _syncChanged(session);
        final restored = await _syncRow(org, kind, local.id);
        if (restored == null ||
            (await _select(
                  kind == 'producer' ? syncDiscardProducer : syncDiscardPlot,
                  [org, local.id],
                )).single.read<String>('sync_status') !=
                'synced' ||
            !_syncEqual(
              _syncPayload(
                kind,
                local.id,
                jsonDecode(restored.read<String>('payload')),
              ),
              base,
            )) {
          throw const FarmConflict();
        }
        await _db.customStatement(syncDiscardReject, [org, operation]);
        await _syncChanged(session);
        await _db.customStatement(syncDiscardClose, [_now(), org, operation]);
        await _syncChanged(session);
        if ((await _select(syncPullBlocked, [org])).isNotEmpty) {
          throw const FarmConflict();
        }
        for (final item in page) {
          await _syncApplyChange(session, org, actor, _syncMap(item));
        }
        final accepted = await _syncRow(org, kind, local.id);
        if (accepted == null ||
            accepted.read<int>('server_version') != expectedVersion ||
            !_syncEqual(
              _syncPayload(
                kind,
                local.id,
                jsonDecode(accepted.read<String>('payload')),
              ),
              last!,
            )) {
          throw const FarmConflict();
        }
        await _db.customStatement(syncAdvance, [org, cursor.toString()]);
        await _memberAudit(
          session,
          org,
          actor,
          'local.sync.accept_remote_stale_$kind',
          operation,
        );
        _check(session);
        return page.length;
      });
    } finally {
      await transport.close();
    }
  });
  Future<void> acknowledgeSyncReview(
    String org,
    String id,
    String password, {
    required bool consent,
  }) => _exclusive(() async {
    final session = _require();
    if (!farmSyncEnabled || !consent || !_syncId(id)) throw const AuthDenied();
    await _portableReauthenticate(session, org, password);
    await _db.transaction(() async {
      final actor = await _portableOwner(session, org);
      if ((await _select(syncReviewOne, [org, id])).length != 1) {
        throw const FarmConflict();
      }
      // Acknowledgment is not resolution; do not change operation, balance,
      // receipt, checkpoint, conflict status or remote version.
      await _memberAudit(
        session,
        org,
        actor.read<String>('id'),
        'local.sync.reviewed',
        id,
      );
      _check(session);
    });
    _check(session);
  });
}
