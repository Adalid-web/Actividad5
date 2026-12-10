part of 'local_auth.dart';

Map<String, Object?> _inventoryEnvelope(QueryRow row) => <String, Object?>{
  'operationId': row.read<String>('operation_id'),
  'entityId': row.read<String>('entity_id'),
  'entityType': row.read<String>('entity_type'),
  'operationType': row.read<String>('operation_type'),
  'baseVersion': row.read<int>('base_version'),
  'localRevision': row.read<int>('local_revision'),
  'payload': jsonDecode(row.read<String>('payload')),
};
Map<String, Object?> _inventoryPayload(Map<String, Object?> op) {
  if (op.length != 7 ||
      !_syncId(op['operationId']) ||
      !_syncId(op['entityId'])) {
    throw const FarmConflict();
  }
  final type = op['entityType'],
      action = op['operationType'],
      base = _syncInt(op['baseVersion']),
      rev = _syncInt(op['localRevision'], min: 1),
      p = _syncMap(op['payload']);
  if (p['id'] != op['entityId'] ||
      !AgriculturalQa._valid('unit', p['unit_of_measure'])) {
    throw const FarmConflict();
  }
  final Set<String> keys;
  switch (type) {
    case 'input':
      keys = {
        'id',
        'name',
        'category',
        'unit_of_measure',
        'created_at',
        'updated_at',
        'is_deleted',
      };
      if (!AgriculturalQa._text(p['name']) ||
          !AgriculturalQa._text(p['category']) ||
          !const ['create', 'update'].contains(action)) {
        throw const FarmConflict();
      }
    case 'activityInput':
      keys = {
        'id',
        'activity_id',
        'input_id',
        'quantity_milli',
        'unit_of_measure',
        'created_at',
        'updated_at',
        'is_deleted',
      };
      if (!_syncId(p['activity_id']) ||
          !_syncId(p['input_id']) ||
          action != 'create') {
        throw const FarmConflict();
      }
    case 'inventoryMovement':
      keys = {
        'id',
        'input_id',
        'activity_input_id',
        'kind',
        'quantity_milli',
        'unit_of_measure',
        'performed_at',
        'reverses_id',
        'reason',
      };
      final kind = p['kind'];
      if (!_syncId(p['input_id']) ||
          !const [
            'receive',
            'consume',
            'adjustIn',
            'adjustOut',
            'reverseIn',
            'reverseOut',
          ].contains(kind) ||
          action != 'create' ||
          (kind == 'consume'
              ? !_syncId(p['activity_input_id'])
              : p['activity_input_id'] != null) ||
          ((kind == 'reverseIn' || kind == 'reverseOut')
              ? !_syncId(p['reverses_id'])
              : p['reverses_id'] != null) ||
          !AgriculturalQa._timestamp(p['performed_at']) ||
          p['reason'] != null && !AgriculturalQa._text(p['reason']) ||
          (!const ['receive', 'consume'].contains(kind) &&
              !AgriculturalQa._text(p['reason']))) {
        throw const FarmConflict();
      }
    default:
      throw const FarmConflict();
  }
  if (p.length != keys.length ||
      !p.keys.every(keys.contains) ||
      action == 'create' && (base != 0 || rev != 1) ||
      action == 'update' && (base < 1 || rev < 2)) {
    throw const FarmConflict();
  }
  if (type != 'inventoryMovement' &&
      (p['is_deleted'] != 0 ||
          !AgriculturalQa._timestamp(p['created_at']) ||
          !AgriculturalQa._timestamp(p['updated_at']))) {
    throw const FarmConflict();
  }
  if (type != 'input') {
    final qty = _syncInt(p['quantity_milli'], min: 1);
    AgriculturalQa._quantity(qty, p['unit_of_measure'] as String);
  }
  return p;
}

List<Map<String, Object?>> _inventoryBatch(Object? value) {
  if (value is! List || value.isEmpty || value.length > 2) {
    throw const FarmConflict();
  }
  final ops = value.map(_syncMap).toList();
  final payloads = ops.map(_inventoryPayload).toList();
  if (ops.length == 1) {
    if (!const [
          'input',
          'inventoryMovement',
        ].contains(ops.single['entityType']) ||
        payloads.single['kind'] == 'consume') {
      throw const FarmConflict();
    }
  } else {
    final use = payloads[0], move = payloads[1];
    if (ops[0]['entityType'] != 'activityInput' ||
        ops[1]['entityType'] != 'inventoryMovement' ||
        ops[0]['operationId'] == ops[1]['operationId'] ||
        move['kind'] != 'consume' ||
        move['activity_input_id'] != use['id'] ||
        move['input_id'] != use['input_id'] ||
        move['quantity_milli'] != use['quantity_milli'] ||
        move['unit_of_measure'] != use['unit_of_measure']) {
      throw const FarmConflict();
    }
  }
  return ops;
}

bool _inventorySame(Map<String, Object?> a, Map<String, Object?> b) =>
    a.length == b.length &&
    a.entries.every(
      (e) => e.key == 'payload'
          ? _syncEqual(_syncMap(e.value), _syncMap(b[e.key]))
          : b[e.key] == e.value,
    );

final class InventoryReceiptRecovery {
  final int confirmed;
  final bool blocked;
  const InventoryReceiptRecovery(this.confirmed, this.blocked);
}

final class InventoryMetadataEdit {
  final String localName, localCategory, remoteName, remoteCategory;
  final int baseVersion, remoteVersion, localRevision;
  const InventoryMetadataEdit(
    this.localName,
    this.localCategory,
    this.remoteName,
    this.remoteCategory,
    this.baseVersion,
    this.remoteVersion,
    this.localRevision,
  );
}

final class InventoryMetadataPlan {
  final String digest;
  final List<InventoryMetadataEdit> edits;
  final int batches;
  final bool committed;
  const InventoryMetadataPlan(
    this.digest,
    this.edits,
    this.batches,
    this.committed,
  );
}

final class InventoryDivergenceEntry {
  final String name, kind, localState, remoteState;
  final int operations, baseVersion;
  final int? remoteVersion, remoteBalanceMilli;
  final String? unit;
  final bool recoverable;
  const InventoryDivergenceEntry(
    this.name,
    this.kind,
    this.localState,
    this.remoteState,
    this.operations,
    this.baseVersion,
    this.remoteVersion,
    this.remoteBalanceMilli,
    this.unit,
    this.recoverable,
  );
}

final class InventoryDivergencePlan {
  final String digest;
  final List<InventoryDivergenceEntry> entries;
  final int recoverable, confirmed;
  final bool truncated;
  const InventoryDivergencePlan(
    this.digest,
    this.entries,
    this.recoverable,
    this.confirmed,
    this.truncated,
  );
}

extension InventorySynchronization on LocalAuth {
  // Local optimistic reversal only after the original is confirmed remotely.
  // Any later race is handled by the existing exact outbox and server checks.
  Future<String> compensateConfirmedMovement(
    String org,
    String original,
    String reason, {
    required String localPassword,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required bool consent,
  }) => _exclusive(() async {
    final session = _require();
    if (!inventoryClientEnabled ||
        !consent ||
        !_syncId(org) ||
        !_syncId(original) ||
        !AgriculturalQa._text(reason) ||
        localPassword == onlinePassword ||
        onlineUser.trim().isEmpty ||
        onlineOrganization.trim().isEmpty) {
      throw const AuthDenied();
    }
    await _portableReauthenticate(session, org, localPassword);
    Future<
      ({
        String actor,
        String binding,
        int cursor,
        Map<String, Object?> payload,
        String operation,
        int balance,
      })
    >
    read() async {
      final actor = await _syncOwner(session, org);
      await _farmActor(
        session,
        org,
        'inventory.adjust',
        'inventory.read',
        kind: 'inventoryMovement',
        resource: original,
      );
      final saved = await _select(syncBinding, [org]);
      if (saved.length != 1 ||
          (await _select(syncPullBlocked, [org])).isNotEmpty) {
        throw const AuthDenied();
      }
      final rows = await _select(inventoryCompensationCandidate, [
        org,
        original,
      ]);
      if (rows.length != 1) throw const FarmConflict();
      final row = rows.single,
          snapshot = (await _select(farmMovementSnapshot, [
            org,
            original,
          ])).single;
      _check(session);
      return (
        actor: actor,
        binding: saved.single.read<String>('cursor'),
        cursor: await _inventoryCheckpoint(org),
        payload: _syncMap(jsonDecode(snapshot.read<String>('payload'))),
        operation: row.read<String>('operation_id'),
        balance: row.read<int>('balance_milli'),
      );
    }

    final before = await _db.transaction(read),
        binding = _syncMap(jsonDecode(before.binding));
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
      final proof = _syncMap(
        await transport.compensationProof(remote, original, before.operation),
      );
      _check(session);
      if (proof.length != 5 ||
          proof['entityId'] != original ||
          proof['operationId'] != before.operation ||
          _syncInt(proof['cursor'], min: 1) != before.cursor ||
          _syncInt(proof['balanceMilli']) != before.balance ||
          !_syncEqual(_syncMap(proof['payload']), before.payload)) {
        throw const FarmConflict();
      }
      return await _db.transaction(() async {
        await _validateSessionCredential(session);
        final fresh = await read();
        if (fresh.actor != before.actor ||
            fresh.binding != before.binding ||
            fresh.cursor != before.cursor ||
            fresh.operation != before.operation ||
            fresh.balance != before.balance ||
            !_syncEqual(fresh.payload, before.payload)) {
          throw const FarmConflict();
        }
        final p = fresh.payload;
        final kind = switch (p['kind']) {
          'receive' || 'adjustIn' => 'reverseOut',
          'consume' || 'adjustOut' => 'reverseIn',
          _ => throw const FarmConflict(),
        };
        final id = await _farmMovement(
          session,
          org,
          fresh.actor,
          p['input_id'] as String,
          kind,
          p['quantity_milli'] as int,
          p['unit_of_measure'] as String,
          _now(),
          reverses: original,
          reason: reason,
        );
        _check(session);
        return id;
      });
    } finally {
      await transport.close();
    }
  });

  /// Recover only exact already-confirmed receipts, including dependent
  /// usage/consume pairs. Never sends an operation to the write endpoint.
  Future<InventoryReceiptRecovery> recoverInventoryReceipts(
    String org, {
    required String localPassword,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required bool consent,
  }) => _exclusive(() async {
    final session = _require();
    if (!inventoryClientEnabled ||
        !consent ||
        !_syncId(org) ||
        localPassword == onlinePassword ||
        onlineUser.trim().isEmpty ||
        onlineOrganization.trim().isEmpty) {
      throw const AuthDenied();
    }
    await _portableReauthenticate(session, org, localPassword);
    Future<
      ({
        String binding,
        List<List<Map<String, Object?>>> batches,
        List<List<String>> states,
      })
    >
    read() async {
      await _validateSessionCredential(session);
      await _syncOwner(session, org);
      if ((await _select(syncPullBlocked, [org])).isNotEmpty) {
        throw const FarmConflict();
      }
      final saved = await _select(syncBinding, [org]);
      if (saved.length != 1) throw const AuthDenied();
      final rows = await _select(inventoryMetadataPending, [org]);
      final batches = <List<Map<String, Object?>>>[], states = <List<String>>[];
      var count = 0;
      for (var i = 0; i < rows.length && count < 8; i++) {
        final first = rows[i], state = first.read<String>('status');
        if (!const ['syncing', 'conflict'].contains(state)) break;
        final group = [first];
        if (first.read<String>('entity_type') == 'activityInput') {
          final pair = await _select(inventoryPair, [
            org,
            first.read<String>('entity_id'),
          ]);
          if (pair.length != 1 ||
              i + 1 >= rows.length ||
              pair.single.read<String>('operation_id') !=
                  rows[i + 1].read<String>('operation_id') ||
              pair.single.read<String>('status') != state) {
            throw const FarmConflict();
          }
          if (count + 2 > 8) break;
          group.add(rows[++i]);
        }
        final batch = _inventoryBatch(group.map(_inventoryEnvelope).toList());
        for (final op in batch) {
          await _inventoryPermission(session, org, op);
          final oid = op['operationId'] as String,
              evidence = await _select(inventoryMetadataEvidence, [org, oid]);
          if (state == 'conflict' &&
              (evidence.length != 1 ||
                  evidence.single.readNullable<String>('resolved_at') != null ||
                  !_syncEqual(
                    _syncMap(
                      jsonDecode(evidence.single.read<String>('local_payload')),
                    ),
                    _inventoryPayload(op),
                  ))) {
            throw const FarmConflict();
          }
        }
        batches.add(batch);
        states.add([for (final _ in group) state]);
        count += group.length;
      }
      _check(session);
      return (
        binding: saved.single.read<String>('cursor'),
        batches: batches,
        states: states,
      );
    }

    final local = await _db.transaction(read);
    if (local.batches.isEmpty) throw const FarmConflict();
    final binding = _syncMap(jsonDecode(local.binding));
    final transport = FarmSyncTransport(
      server,
      authorized: () => identical(this.session, session),
    );
    try {
      await transport.login(onlineUser, onlinePassword);
      _check(session);
      final orgs = await transport.organizations();
      final eligible = orgs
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
      final proof = _syncMap(
        await transport.inventoryReceiptProof(remote, local.batches),
      );
      _check(session);
      final raw = proof['receipts'];
      if (proof.length != 2 ||
          raw is! List ||
          raw.length > local.batches.length ||
          proof['blocked'] != (raw.length < local.batches.length)) {
        throw const FarmConflict();
      }
      var previous = 0;
      for (var i = 0; i < raw.length; i++) {
        final receipt = _syncMap(raw[i]),
            ids = local.batches[i].map((op) => op['operationId']).toList();
        if (receipt.length != 3 ||
            receipt['batchId'] != ids.first ||
            jsonEncode(receipt['operationIds']) != jsonEncode(ids)) {
          throw const FarmConflict();
        }
        previous = _syncInt(receipt['cursor'], min: previous + 1);
      }
      return await _db.transaction(() async {
        final fresh = await read();
        if (jsonEncode([fresh.binding, fresh.batches, fresh.states]) !=
            jsonEncode([local.binding, local.batches, local.states])) {
          throw const FarmConflict();
        }
        var confirmed = 0;
        final actor = await _syncOwner(session, org);
        for (var i = 0; i < raw.length; i++) {
          for (var j = 0; j < local.batches[i].length; j++) {
            final op = local.batches[i][j], oid = op['operationId'] as String;
            if (local.states[i][j] == 'conflict') {
              await _db.customStatement(syncReopenConflict, [org, oid]);
              await _farmChanged(session);
            }
            await _memberAudit(
              session,
              org,
              actor,
              'local.inventory.receipt_recovered',
              oid,
            );
          }
          await _inventoryAckBody(session, org, local.batches[i], raw[i]);
          confirmed += local.batches[i].length;
        }
        _check(session);
        return InventoryReceiptRecovery(confirmed, proof['blocked'] == true);
      });
    } finally {
      await transport.close();
    }
  });

  /// Review all mixed operations (bounded), recover only the verified ordered
  /// prefix. No accepted receipt => no ACK, stock correction or compensation.
  Future<InventoryDivergencePlan> reviewInventoryDivergence(
    String org, {
    required String localPassword,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required bool consent,
    String? approvedDigest,
  }) => _exclusive(() async {
    final session = _require();
    if (!inventoryClientEnabled ||
        !consent ||
        !_syncId(org) ||
        localPassword == onlinePassword ||
        onlineUser.trim().isEmpty ||
        onlineOrganization.trim().isEmpty ||
        approvedDigest != null &&
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(approvedDigest)) {
      throw const AuthDenied();
    }
    await _portableReauthenticate(session, org, localPassword);
    Future<
      ({
        String binding,
        int checkpoint,
        List<List<Map<String, Object?>>> batches,
        List<String> states,
        List<String> names,
        bool truncated,
      })
    >
    read() async {
      await _validateSessionCredential(session);
      await _syncOwner(session, org);
      if ((await _select(syncPullBlocked, [org])).isNotEmpty ||
          (await _select(inventoryUntracked, [org])).isNotEmpty) {
        throw const FarmConflict();
      }
      final saved = await _select(syncBinding, [org]);
      if (saved.length != 1) throw const AuthDenied();
      final rows = await _select(inventoryMetadataPending, [org]);
      final batches = <List<Map<String, Object?>>>[],
          states = <String>[],
          names = <String>[];
      var count = 0;
      for (var i = 0; i < rows.length && count < 8; i++) {
        final first = rows[i], state = first.read<String>('status');
        if (!const [
          'pending',
          'syncing',
          'failed',
          'conflict',
        ].contains(state)) {
          throw const FarmConflict();
        }
        final group = [first];
        if (first.read<String>('entity_type') == 'activityInput') {
          if (count + 2 > 8) break;
          final pair = await _select(inventoryPair, [
            org,
            first.read<String>('entity_id'),
          ]);
          if (pair.length != 1 ||
              i + 1 >= rows.length ||
              pair.single.read<String>('operation_id') !=
                  rows[i + 1].read<String>('operation_id') ||
              pair.single.read<String>('status') != state) {
            throw const FarmConflict();
          }
          group.add(rows[++i]);
        }
        final batch = _inventoryBatch(group.map(_inventoryEnvelope).toList());
        for (final op in batch) {
          await _inventoryPermission(session, org, op);
          if (state == 'conflict') {
            final evidence = await _select(inventoryMetadataEvidence, [
              org,
              op['operationId'] as String,
            ]);
            if (evidence.length != 1 ||
                evidence.single.readNullable<String>('resolved_at') != null ||
                !_syncEqual(
                  _syncMap(
                    jsonDecode(evidence.single.read<String>('local_payload')),
                  ),
                  _inventoryPayload(op),
                )) {
              throw const FarmConflict();
            }
          }
        }
        final last = batch.last,
            p = _inventoryPayload(last),
            input = last['entityType'] == 'input'
                ? last['entityId'] as String
                : p['input_id'] as String;
        final snapshot = (await _select(farmInputSnapshot, [
          org,
          input,
        ])).single;
        names.add(
          _syncMap(jsonDecode(snapshot.read<String>('payload')))['name']
              as String,
        );
        batches.add(batch);
        states.add(state);
        count += group.length;
      }
      _check(session);
      return (
        binding: saved.single.read<String>('cursor'),
        checkpoint: await _inventoryCheckpoint(org),
        batches: batches,
        states: states,
        names: names,
        truncated: count < rows.length,
      );
    }

    final local = await _db.transaction(read);
    if (local.batches.isEmpty) throw const FarmConflict();
    final binding = _syncMap(jsonDecode(local.binding));
    final transport = FarmSyncTransport(
      server,
      authorized: () => identical(this.session, session),
    );
    try {
      await transport.login(onlineUser, onlinePassword);
      _check(session);
      final orgs = await transport.organizations();
      final eligible = orgs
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
      final proof = _syncMap(
        await transport.inventoryDivergenceProof(remote, local.batches),
      );
      _check(session);
      final groups = proof['groups'];
      if (proof.length != 2 ||
          groups is! List ||
          groups.length != local.batches.length) {
        throw const FarmConflict();
      }
      final head = _syncInt(proof['head']);
      final entries = <InventoryDivergenceEntry>[],
          receipts = <Map<String, Object?>>[];
      var recoverable = 0, previous = 0;
      var prefix = true;
      for (var i = 0; i < groups.length; i++) {
        final g = _syncMap(groups[i]),
            ops = local.batches[i],
            p = _inventoryPayload(ops.last),
            ids = ops.map((op) => op['operationId']).toList(),
            input = ops.last['entityType'] == 'input'
                ? ops.last['entityId']
                : p['input_id'];
        final state = g['status'],
            cursor = g['cursor'],
            version = g['remoteVersion'],
            balance = g['remoteBalanceMilli'],
            unit = g['remoteUnit'];
        if (g.length != 8 ||
            g['batchId'] != ids.first ||
            jsonEncode(g['operationIds']) != jsonEncode(ids) ||
            g['inputId'] != input ||
            !const ['confirmed', 'not_found', 'mismatch'].contains(state) ||
            ((version == null) != (balance == null)) ||
            ((version == null) != (unit == null))) {
          throw const FarmConflict();
        }
        if (version != null) {
          _syncInt(version, min: 1);
          _syncInt(balance);
          if (!AgriculturalQa._valid('unit', unit)) throw const FarmConflict();
        }
        if (state == 'confirmed') {
          if (_syncInt(cursor, min: 1) > head) throw const FarmConflict();
        } else if (cursor != null) {
          throw const FarmConflict();
        }
        final allowed =
            prefix &&
            state == 'confirmed' &&
            const ['syncing', 'conflict'].contains(local.states[i]) &&
            cursor != null &&
            _syncInt(cursor, min: 1) > previous;
        if (allowed) {
          previous = _syncInt(cursor, min: 1);
          recoverable += ops.length;
          receipts.add({
            'batchId': ids.first,
            'cursor': cursor,
            'operationIds': ids,
          });
        } else {
          prefix = false;
        }
        final kind = ops.length == 2
            ? 'consumo y uso vinculados'
            : ops.last['entityType'] == 'input'
            ? 'catálogo de insumo'
            : '${p['kind']}';
        entries.add(
          InventoryDivergenceEntry(
            local.names[i],
            kind,
            local.states[i],
            state as String,
            ops.length,
            ops.last['baseVersion'] as int,
            version as int?,
            balance as int?,
            unit as String?,
            allowed,
          ),
        );
      }
      String snapshot(Object x) => jsonEncode(x);
      final stamp = snapshot([
        local.binding,
        local.checkpoint,
        local.batches,
        local.states,
        local.names,
        local.truncated,
      ]);
      final pin = (await Sha256().hash(
        utf8.encode(snapshot([stamp, proof])),
      )).bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
      if (approvedDigest == null) {
        return InventoryDivergencePlan(
          pin,
          List.unmodifiable(entries),
          recoverable,
          0,
          local.truncated,
        );
      }
      if (pin != approvedDigest || receipts.isEmpty) throw const FarmConflict();
      final confirmed = await _db.transaction(() async {
        final fresh = await read();
        if (snapshot([
              fresh.binding,
              fresh.checkpoint,
              fresh.batches,
              fresh.states,
              fresh.names,
              fresh.truncated,
            ]) !=
            stamp) {
          throw const FarmConflict();
        }
        final actor = await _syncOwner(session, org);
        var n = 0;
        for (var i = 0; i < receipts.length; i++) {
          final batch = local.batches[i];
          for (final op in batch) {
            final oid = op['operationId'] as String;
            if (local.states[i] == 'conflict') {
              await _db.customStatement(syncReopenConflict, [org, oid]);
              await _farmChanged(session);
            }
            await _memberAudit(
              session,
              org,
              actor,
              'local.inventory.receipt_recovered',
              oid,
            );
          }
          await _inventoryAckBody(session, org, batch, receipts[i]);
          n += batch.length;
        }
        _check(session);
        return n;
      });
      return InventoryDivergencePlan(
        pin,
        List.unmodifiable(entries),
        recoverable,
        confirmed,
        local.truncated,
      );
    } finally {
      await transport.close();
    }
  });

  /// A two-step, exact plan for stale catalog edits. All outstanding inventory
  /// operations must be metadata updates. Never reverse an unconfirmed movement.
  Future<InventoryMetadataPlan> reconcileInventoryMetadata(
    String org, {
    required String localPassword,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required bool consent,
    String? approvedDigest,
  }) => _exclusive(() async {
    final session = _require();
    if (!inventoryClientEnabled ||
        !consent ||
        !_syncId(org) ||
        localPassword == onlinePassword ||
        onlineUser.trim().isEmpty ||
        onlineOrganization.trim().isEmpty ||
        approvedDigest != null &&
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(approvedDigest)) {
      throw const AuthDenied();
    }
    await _portableReauthenticate(session, org, localPassword);
    Future<
      ({
        String binding,
        int after,
        List<Map<String, Object?>> ops,
        List<String> states,
      })
    >
    read() async {
      await _validateSessionCredential(session);
      await _syncOwner(session, org);
      if ((await _select(syncPullBlocked, [org])).isNotEmpty ||
          (await _select(inventoryUntracked, [org])).isNotEmpty) {
        throw const FarmConflict();
      }
      final bindings = await _select(syncBinding, [org]);
      if (bindings.length != 1) throw const AuthDenied();
      final rows = await _select(inventoryMetadataPending, [org]);
      if (rows.isEmpty ||
          rows.length > 8 ||
          rows.first.read<String>('status') != 'conflict') {
        throw const FarmConflict();
      }
      final ops = <Map<String, Object?>>[],
          states = <String>[],
          last = <String, Map<String, Object?>>{};
      for (final row in rows) {
        final op = _inventoryEnvelope(row), state = row.read<String>('status');
        if (op['entityType'] != 'input' ||
            op['operationType'] != 'update' ||
            !const ['pending', 'conflict'].contains(state) ||
            (op['baseVersion'] as int) < 1) {
          throw const FarmConflict();
        }
        final p = _inventoryPayload(op),
            id = op['entityId'] as String,
            oid = op['operationId'] as String,
            previous = last[id];
        if (previous != null &&
            (op['baseVersion'] != previous['baseVersion'] ||
                op['localRevision'] !=
                    (previous['localRevision'] as int) + 1)) {
          throw const FarmConflict();
        }
        await _farmActor(
          session,
          org,
          'inventory.adjust',
          'inventory.read',
          kind: 'input',
          resource: id,
        );
        final evidence = await _select(inventoryMetadataEvidence, [org, oid]);
        if (state == 'conflict'
            ? (evidence.length != 1 ||
                  evidence.single.readNullable<String>('resolved_at') != null ||
                  !_syncEqual(
                    _syncMap(
                      jsonDecode(evidence.single.read<String>('local_payload')),
                    ),
                    p,
                  ))
            : evidence.isNotEmpty) {
          throw const FarmConflict();
        }
        ops.add(op);
        states.add(state);
        last[id] = op;
      }
      for (final entry in last.entries) {
        final row = (await _select(farmInputSnapshot, [org, entry.key])).single;
        final op = entry.value;
        if (row.read<int>('server_version') != op['baseVersion'] ||
            row.read<int>('local_revision') != op['localRevision'] ||
            !_syncEqual(
              _syncMap(jsonDecode(row.read<String>('payload'))),
              _inventoryPayload(op),
            )) {
          throw const FarmConflict();
        }
      }
      _check(session);
      return (
        binding: bindings.single.read<String>('cursor'),
        after: await _inventoryCheckpoint(org),
        ops: ops,
        states: states,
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
      final orgs = await transport.organizations();
      final eligible = orgs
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
      final proof = _syncMap(
        await transport.inventoryMetadataProof(remote, local.after, local.ops),
      );
      _check(session);
      if (proof.length != 3 ||
          jsonEncode(proof['operationIds']) !=
              jsonEncode(local.ops.map((o) => o['operationId']).toList()) ||
          proof['targets'] is! List ||
          proof['page'] is! List) {
        throw const FarmConflict();
      }
      final targets = <String, Map<String, Object?>>{},
          versions = <String, int>{},
          lastPayloads = <String, Map<String, Object?>>{};
      final edits = <InventoryMetadataEdit>[];
      Map<String, Object?> validatePayload(String id, Object? value) =>
          _inventoryPayload({
            'operationId': local.ops.first['operationId'],
            'entityId': id,
            'entityType': 'input',
            'operationType': 'create',
            'baseVersion': 0,
            'localRevision': 1,
            'payload': value,
          });
      bool immutable(Map<String, Object?> a, Map<String, Object?> b) => const [
        'id',
        'created_at',
        'unit_of_measure',
        'is_deleted',
      ].every((key) => a[key] == b[key]);
      for (final raw in proof['targets'] as List) {
        final target = _syncMap(raw), id = target['entityId'];
        if (target.length != 5 || id is! String || targets.containsKey(id)) {
          throw const FarmConflict();
        }
        final matching = local.ops.where((op) => op['entityId'] == id).toList();
        if (matching.isEmpty) throw const FarmConflict();
        final base = _syncInt(target['baseVersion'], min: 1),
            version = _syncInt(target['remoteVersion'], min: base + 1),
            basePayload = validatePayload(id, target['basePayload']),
            remotePayload = validatePayload(id, target['remotePayload']);
        if (!immutable(basePayload, remotePayload) ||
            matching.any(
              (o) =>
                  o['baseVersion'] != base ||
                  !immutable(basePayload, _inventoryPayload(o)),
            )) {
          throw const FarmConflict();
        }
        targets[id] = target;
        versions[id] = base;
        for (final op in matching) {
          final payload = _inventoryPayload(op);
          edits.add(
            InventoryMetadataEdit(
              payload['name'] as String,
              payload['category'] as String,
              remotePayload['name'] as String,
              remotePayload['category'] as String,
              base,
              version,
              op['localRevision'] as int,
            ),
          );
        }
      }
      if (targets.length !=
          local.ops.map((o) => o['entityId']).toSet().length) {
        throw const FarmConflict();
      }
      final page = proof['page'] as List;
      if (page.isEmpty || page.length > 20) throw const FarmConflict();
      var cursor = local.after;
      for (final raw in page) {
        final batch = _syncMap(raw), ops = _inventoryBatch(batch['operations']);
        if (batch.length != 3 ||
            batch['batchId'] != ops.first['operationId'] ||
            _syncInt(batch['cursor'], min: 1) != ++cursor) {
          throw const FarmConflict();
        }
        for (final op in ops) {
          if (local.ops.any((o) => o['operationId'] == op['operationId'])) {
            throw const FarmConflict();
          }
          final id = op['entityId'] as String;
          if (op['entityType'] == 'input' &&
              targets.containsKey(id) &&
              (op['baseVersion'] as int) >= versions[id]!) {
            if (op['baseVersion'] != versions[id]) throw const FarmConflict();
            final p = _inventoryPayload(op);
            if (!immutable(_syncMap(targets[id]!['basePayload']), p)) {
              throw const FarmConflict();
            }
            versions[id] = versions[id]! + 1;
            lastPayloads[id] = p;
          }
        }
      }
      for (final id in targets.keys) {
        if (versions[id] != targets[id]!['remoteVersion'] ||
            lastPayloads[id] == null ||
            !_syncEqual(
              lastPayloads[id]!,
              _syncMap(targets[id]!['remotePayload']),
            )) {
          throw const FarmConflict();
        }
      }
      final exact = jsonEncode([
        local.binding,
        local.after,
        local.ops,
        local.states,
        proof,
      ]);
      final pin = (await Sha256().hash(
        utf8.encode(exact),
      )).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final committed = await _db.transaction(() async {
        final fresh = await read();
        if (jsonEncode([fresh.binding, fresh.after, fresh.ops, fresh.states]) !=
            jsonEncode([local.binding, local.after, local.ops, local.states])) {
          throw const FarmConflict();
        }
        if (approvedDigest == null) return false;
        if (approvedDigest != pin) throw const FarmConflict();
        final actor = await _syncOwner(session, org);
        for (final id in targets.keys) {
          final base = _syncMap(targets[id]!['basePayload']),
              last = local.ops.lastWhere((o) => o['entityId'] == id);
          await _db.customStatement(inventoryMetadataRestore, [
            base['name'],
            base['category'],
            base['updated_at'],
            org,
            id,
            last['baseVersion'],
            last['localRevision'],
          ]);
          await _farmChanged(session);
        }
        for (var i = 0; i < local.ops.length; i++) {
          final op = local.ops[i], oid = op['operationId'] as String;
          if (local.states[i] == 'pending') {
            final row = (await _select(inventoryOutboxById, [org, oid])).single;
            await _db.customStatement(syncConflict, [
              newId(),
              org,
              oid,
              row.read<String>('payload'),
              jsonEncode({
                'code': 'abandoned_stale_metadata',
                'version': targets[op['entityId']]!['remoteVersion'],
              }),
              _now(),
            ]);
            await _farmChanged(session);
          }
          await _db.customStatement(inventoryMetadataReject, [org, oid]);
          await _farmChanged(session);
          await _db.customStatement(inventoryMetadataClose, [_now(), org, oid]);
          await _farmChanged(session);
          await _memberAudit(
            session,
            org,
            actor,
            'local.inventory.accept_remote_stale_input',
            oid,
          );
        }
        // Same outer transaction as restore, evidence and terminal rejection.
        await _inventoryApplyPageBody(session, org, local.after, page);
        for (final id in targets.keys) {
          final row = (await _select(farmInputSnapshot, [org, id])).single;
          if (row.read<int>('server_version') != versions[id] ||
              !_syncEqual(
                _syncMap(jsonDecode(row.read<String>('payload'))),
                lastPayloads[id]!,
              )) {
            throw const FarmConflict();
          }
        }
        _check(session);
        return true;
      });
      return InventoryMetadataPlan(
        pin,
        List.unmodifiable(edits),
        page.length,
        committed,
      );
    } finally {
      await transport.close();
    }
  });
  Future<Map<String, int>> inventorySyncStatus(String org) => _exclusive(
    () async {
      final session = _require();
      await _insightMember(session, org);
      await _farmActor(session, org, 'inventory.read', 'inventory.read');
      final rows = await _select(inventorySyncSummary, [org]);
      _check(session);
      return {for (final r in rows) r.read<String>('status'): r.read<int>('n')};
    },
  );
  Future<void> _inventoryPermission(
    LocalSession session,
    String org,
    Map<String, Object?> op,
  ) async {
    final p = _inventoryPayload(op), type = op['entityType'];
    if (type == 'input') {
      await _farmActor(
        session,
        org,
        op['operationType'] == 'create'
            ? 'inventory.receive'
            : 'inventory.adjust',
        'inventory.read',
      );
    } else if (type == 'activityInput') {
      final rows = await _select(farmConsumeActor, [
        org,
        session.userId,
        p['input_id'] as String,
        p['activity_id'] as String,
      ]);
      if (rows.length != 1) throw const AuthDenied();
    } else {
      final kind = p['kind'];
      await _farmActor(
        session,
        org,
        kind == 'receive'
            ? 'inventory.receive'
            : kind == 'consume'
            ? 'inventory.consume'
            : 'inventory.adjust',
        'inventory.read',
        kind: 'input',
        resource: p['input_id'] as String,
      );
    }
    _check(session);
  }

  Future<List<Map<String, Object?>>> _inventoryFreeze(
    LocalSession session,
    String org,
  ) => _db.transaction(() async {
    await _syncOwner(session, org);
    final rows = await _select(inventoryNext, [org]);
    if (rows.isEmpty) return <Map<String, Object?>>[];
    final first = rows.single,
        type = first.read<String>('entity_type'),
        status = first.read<String>('status');
    if (status != 'pending' && status != 'syncing') throw const FarmConflict();
    final group = [first];
    if (type == 'activityInput') {
      final pair = await _select(inventoryPair, [
        org,
        first.read<String>('entity_id'),
      ]);
      if (pair.length != 1 || pair.single.read<String>('status') != status) {
        throw const FarmConflict();
      }
      group.add(pair.single);
    }
    for (final row in group) {
      final next = row.readNullable<String>('next_attempt_at');
      if (next != null &&
          DateTime.parse(next).isAfter(DateTime.now().toUtc())) {
        throw const AuthDelayed();
      }
    }
    // Freeze both rows or neither. Rebase mutable input only on the acknowledged
    // immediately preceding local revision, never on an unrelated remote change.
    final envelopes = <Map<String, Object?>>[];
    for (final row in group) {
      final envelope = _inventoryEnvelope(row);
      final base = row.read<int>('base_version'),
          rev = row.read<int>('local_revision');
      var actual = base;
      if (type == 'input') {
        final id = row.read<String>('entity_id'),
            current = (await _select(farmInputSnapshot, [org, id])).single;
        actual = current.read<int>('server_version');
        if (current.read<int>('local_revision') < rev) {
          throw const FarmConflict();
        }
        if (status == 'syncing' && actual != base) throw const FarmConflict();
        if (actual != base) {
          final previous = await _db
              .customSelect(
                syncPrevious,
                variables: [
                  Variable<String>(org),
                  Variable<String>('input'),
                  Variable<String>(id),
                  Variable<int>(rev - 1),
                ],
              )
              .get();
          if (previous.length != 1 ||
              previous.single.read<int>('base_version') + 1 != actual ||
              base > actual) {
            throw const FarmConflict();
          }
        }
      }
      envelope['baseVersion'] = actual;
      await _inventoryPermission(session, org, envelope);
      envelopes.add(envelope);
      if (status == 'pending') {
        await _db.customStatement(syncPrepare, [
          actual,
          org,
          row.read<String>('operation_id'),
        ]);
        await _farmChanged(session);
      }
    }
    return _inventoryBatch(envelopes);
  });
  Future<void> _inventoryAck(
    LocalSession session,
    String org,
    List<Map<String, Object?>> batch,
    Object? raw,
  ) => _db.transaction(() => _inventoryAckBody(session, org, batch, raw));
  Future<void> _inventoryAckBody(
    LocalSession session,
    String org,
    List<Map<String, Object?>> batch,
    Object? raw,
  ) async {
    final actor = await _syncOwner(session, org),
        r = _syncMap(raw),
        ids = batch.map((o) => o['operationId']).toList();
    if (r.length != 3 ||
        r['batchId'] != ids.first ||
        r['operationIds'] is! List ||
        jsonEncode(r['operationIds']) != jsonEncode(ids)) {
      throw const FarmConflict();
    }
    _syncInt(r['cursor'], min: 1);
    for (final op in batch) {
      await _inventoryPermission(session, org, op);
      final id = op['entityId'],
          base = op['baseVersion'] as int,
          rev = op['localRevision'] as int,
          oid = op['operationId'];
      await _db.customStatement(syncAck, [org, oid, base]);
      await _farmChanged(session);
      if (op['entityType'] == 'input') {
        await _db.customStatement(inventoryInputAck, [
          base + 1,
          rev,
          org,
          id,
          base,
          rev,
        ]);
      } else if (op['entityType'] == 'activityInput') {
        await _db.customStatement(inventoryUsageAck, [org, id]);
      } else {
        await _db.customStatement(inventoryMovementAck, [org, id, oid]);
      }
      await _farmChanged(session);
      await _db.customStatement(syncCloseConfirmedConflict, [_now(), org, oid]);
      await _db.customStatement(farmAudit, [
        newId(),
        org,
        actor,
        'local.inventory.sync_ack',
        id,
        _now(),
      ]);
      _check(session);
    }
  }

  Future<void> _inventoryError(
    LocalSession session,
    String org,
    List<Map<String, Object?>> batch,
    int status,
  ) => _db.transaction(() async {
    final actor = await _syncOwner(session, org);
    for (final op in batch) {
      final id = op['operationId'] as String;
      if (status == 0 || status == 408 || status == 429 || status >= 500) {
        final row = (await _select(inventoryOutboxById, [org, id])).single;
        final n = row.read<int>('retry_count').clamp(0, 8).toInt();
        await _db.customStatement(syncRetry, [
          DateTime.now()
              .toUtc()
              .add(Duration(seconds: (1 << n) + Random.secure().nextInt(5)))
              .toIso8601String(),
          org,
          id,
        ]);
      } else {
        final conflict = status == 409;
        await _db.customStatement(syncReject, [
          conflict ? 'conflict' : 'failed',
          conflict
              ? 'inventory_version_or_stock_conflict'
              : 'inventory_request_rejected',
          org,
          id,
        ]);
        if (conflict) {
          final exact = (await _select(inventoryOutboxById, [
            org,
            id,
          ])).single.read<String>('payload');
          if (!_syncEqual(_syncMap(jsonDecode(exact)), _inventoryPayload(op))) {
            throw const FarmConflict();
          }
          await _db.customStatement(syncConflict, [
            newId(),
            org,
            id,
            exact,
            jsonEncode({'code': 'inventory_version_or_stock_conflict'}),
            _now(),
          ]);
        }
      }
      _check(session);
      await _db.customStatement(farmAudit, [
        newId(),
        org,
        actor,
        'local.inventory.sync_deferred',
        op['entityId'],
        _now(),
      ]);
    }
    _check(session);
  });
  Future<int> _inventoryCheckpoint(String org) async {
    final rows = await _select(inventoryCursor, [org]);
    return rows.isEmpty
        ? 0
        : _syncInt(int.tryParse(rows.single.read<String>('cursor')));
  }

  Future<int> _inventoryApplyPage(
    LocalSession session,
    String org,
    int after,
    Object? raw,
  ) => _db.transaction(() => _inventoryApplyPageBody(session, org, after, raw));
  Future<int> _inventoryApplyPageBody(
    LocalSession session,
    String org,
    int after,
    Object? raw,
  ) async {
    final actor = await _syncOwner(session, org);
    if (raw is! List ||
        raw.length > 20 ||
        await _inventoryCheckpoint(org) != after ||
        (await _select(inventoryNext, [org])).isNotEmpty) {
      throw const FarmConflict();
    }
    var cursor = after;
    for (final item in raw) {
      final b = _syncMap(item);
      final ops = _inventoryBatch(b['operations']);
      if (b.length != 3 ||
          b['batchId'] != ops.first['operationId'] ||
          _syncInt(b['cursor'], min: 1) != cursor + 1) {
        throw const FarmConflict();
      }
      // Entire batch replay or entire new batch; mixed state is corruption/conflict.
      final previous = <QueryRow>[];
      for (final op in ops) {
        previous.addAll(
          await _select(inventoryOutboxById, [
            org,
            op['operationId'] as String,
          ]),
        );
      }
      if (previous.isNotEmpty) {
        if (previous.length != ops.length) throw const FarmConflict();
        for (var i = 0; i < ops.length; i++) {
          if (previous[i].read<String>('status') != 'synced' ||
              !_inventorySame(_inventoryEnvelope(previous[i]), ops[i])) {
            throw const FarmConflict();
          }
        }
      } else {
        for (final op in ops) {
          await _inventoryPermission(session, org, op);
          final p = _inventoryPayload(op),
              id = op['entityId'] as String,
              oid = op['operationId'],
              base = op['baseVersion'];
          if (op['entityType'] == 'input') {
            if (op['operationType'] == 'create') {
              await _db.customStatement(inventoryInputInsert, [
                id,
                org,
                p['name'],
                p['category'],
                p['unit_of_measure'],
                p['created_at'],
                p['updated_at'],
              ]);
            } else {
              final old = _syncMap(
                jsonDecode(
                  (await _select(farmInputSnapshot, [
                    org,
                    id,
                  ])).single.read<String>('payload'),
                ),
              );
              if (old['created_at'] != p['created_at'] ||
                  old['unit_of_measure'] != p['unit_of_measure']) {
                throw const FarmConflict();
              }
              await _db.customStatement(inventoryInputUpdate, [
                p['name'],
                p['category'],
                p['updated_at'],
                org,
                id,
                base,
              ]);
            }
          } else if (op['entityType'] == 'activityInput') {
            await _db.customStatement(inventoryUsageInsert, [
              id,
              org,
              p['activity_id'],
              p['input_id'],
              p['quantity_milli'],
              p['unit_of_measure'],
              p['created_at'],
              p['updated_at'],
            ]);
          } else {
            await _db.customStatement(inventoryMovementInsert, [
              id,
              org,
              p['input_id'],
              actor,
              p['activity_input_id'],
              p['kind'],
              p['quantity_milli'],
              p['unit_of_measure'],
              p['performed_at'],
              oid,
              p['reverses_id'],
              p['reason'],
            ]);
          }
          await _farmChanged(session);
          await _db.customStatement(farmAudit, [
            newId(),
            org,
            actor,
            'local.inventory.remote_import',
            id,
            _now(),
          ]);
          _check(session);
        }
      }
      cursor++;
    }
    if (cursor != after) {
      await _db.customStatement(inventoryAdvance, [org, cursor.toString()]);
    }
    _check(session);
    return raw.length;
  }
}
