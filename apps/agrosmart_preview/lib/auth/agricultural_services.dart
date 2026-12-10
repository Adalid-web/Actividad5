part of 'local_auth.dart';

final class IrrigationPlan {
  final String id, cropId, crop, scheduledAt, note, status;
  final int revision;
  const IrrigationPlan(
    this.id,
    this.cropId,
    this.crop,
    this.scheduledAt,
    this.note,
    this.status,
    this.revision,
  );
  factory IrrigationPlan._row(QueryRow r) => IrrigationPlan(
    r.read<String>('id'),
    r.read<String>('crop_batch_id'),
    r.read<String>('crop_name'),
    r.read<String>('scheduled_at'),
    r.read<String>('note'),
    r.read<String>('status'),
    r.read<int>('revision'),
  );
}

final class PlantObservation {
  final String id, cropId, crop, note, observedAt;
  const PlantObservation(
    this.id,
    this.cropId,
    this.crop,
    this.note,
    this.observedAt,
  );
}

extension LocalAgriculturalServices on LocalAuth {
  static String _utc(DateTime date) {
    final d = date.toUtc();
    if (d.year < 1900 || d.year > 2200) throw const AuthDenied();
    return DateTime.utc(
      d.year,
      d.month,
      d.day,
      d.hour,
      d.minute,
      d.second,
      d.millisecond,
    ).toIso8601String();
  }

  static void _scope(String org) {
    if (!servicesEnabled || !LocalAuth._resourceId(org)) {
      throw const AuthDenied();
    }
  }

  static String _note(String text, int max, {bool required = false}) {
    final n = text.trim();
    if (n.length > max ||
        (required && n.isEmpty) ||
        n.contains(
          RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),
        )) {
      throw const AuthDenied();
    }
    return n;
  }

  Future<List<IrrigationPlan>> irrigationPlans(
    String org, {
    String status = 'scheduled',
    IrrigationPlan? after,
  }) => _exclusive(() async {
    final session = _require();
    _scope(org);
    if (!const [
      'scheduled',
      'completed',
      'cancelled',
      'all',
    ].contains(status)) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _validateSessionCredential(session);
      final rows = await _select(serviceAgenda, [
        org,
        session.userId,
        'activity.read',
        status,
        after?.scheduledAt ?? '',
        after?.id ?? '',
      ]);
      _check(session);
      return List<IrrigationPlan>.unmodifiable(rows.map(IrrigationPlan._row));
    });
    _check(session);
    return result;
  });
  Future<String> scheduleIrrigation(
    String org,
    String crop,
    DateTime date,
    String note,
  ) => _exclusive(() async {
    final session = _require();
    _scope(org);
    if (!LocalAuth._resourceId(crop)) throw const AuthDenied();
    final id = newId(), when = _utc(date), text = _note(note, 240);
    if (!date.isAfter(DateTime.now())) throw const AuthDenied();
    await _db.transaction(() async {
      await _validateSessionCredential(session);
      final actor = await _farmActor(
        session,
        org,
        'activity.create',
        'activity.read',
        kind: 'cropBatch',
        resource: crop,
      );
      final now = _now();
      await _db.customStatement(servicePlanCreate, [
        id,
        org,
        crop,
        when,
        text,
        now,
        now,
      ]);
      await _farmChanged(session);
      await _db.customStatement(farmAudit, [
        newId(),
        org,
        actor,
        'local.irrigation.scheduled',
        id,
        now,
      ]);
      _check(session);
    });
    _check(session);
    return id;
  });

  /// Completion writes the existing irrigation activity and outbox atomically.
  /// Agenda itself remains local-only until its remote contract is validated.
  Future<void> changeIrrigation(
    String org,
    String id,
    int revision,
    String action, {
    DateTime? date,
    String? note,
  }) => _exclusive(() async {
    final session = _require();
    _scope(org);
    if (!LocalAuth._resourceId(id) ||
        revision < 1 ||
        !const ['reschedule', 'complete', 'cancel'].contains(action)) {
      throw const AuthDenied();
    }
    if (action == 'reschedule' &&
        (date == null || !date.isAfter(DateTime.now()) || note == null)) {
      throw const AuthDenied();
    }
    await _db.transaction(() async {
      await _validateSessionCredential(session);
      final rows = await _select(servicePlanRow, [org, id]);
      _check(session);
      if (rows.length != 1) throw const AuthDenied();
      final row = rows.single, crop = row.read<String>('crop_batch_id');
      final actor = await _farmActor(
        session,
        org,
        action == 'cancel'
            ? 'activity.cancel'
            : action == 'complete'
            ? 'activity.create'
            : 'activity.update',
        'activity.read',
        kind: 'cropBatch',
        resource: crop,
      );
      if (row.read<int>('revision') != revision ||
          row.read<String>('status') != 'scheduled') {
        throw const FarmConflict();
      }
      final now = _now();
      if (action == 'reschedule') {
        await _db.customStatement(servicePlanReschedule, [
          _utc(date!),
          _note(note!, 240),
          now,
          org,
          id,
          revision,
        ]);
      } else if (action == 'cancel') {
        await _db.customStatement(servicePlanCancel, [now, org, id, revision]);
      } else {
        final performed = date ?? DateTime.now();
        if (performed.isAfter(DateTime.now()) ||
            performed.isBefore(
              DateTime.parse(row.read<String>('created_at')),
            )) {
          throw const AuthDenied();
        }
        final activity = newId();
        await _db.customStatement(farmActivityCreate, [
          activity,
          org,
          crop,
          'irrigation',
          row.read<String>('note'),
          _utc(performed),
          null,
          null,
          now,
          now,
        ]);
        await _farmChanged(session);
        await _farmAuditOutbox(
          session,
          org,
          actor,
          'activity',
          activity,
          'create',
          farmActivitySnapshot,
          now,
        );
        await _db.customStatement(servicePlanComplete, [
          activity,
          now,
          org,
          id,
          revision,
        ]);
      }
      await _farmChanged(session);
      await _db.customStatement(farmAudit, [
        newId(),
        org,
        actor,
        'local.irrigation.$action',
        id,
        now,
      ]);
      _check(session);
    });
    _check(session);
  });
  Future<List<PlantObservation>> plantObservations(
    String org, {
    PlantObservation? after,
  }) => _exclusive(() async {
    final session = _require();
    _scope(org);
    final result = await _db.transaction(() async {
      await _validateSessionCredential(session);
      final rows = await _select(serviceObservationPage, [
        org,
        session.userId,
        'activity.read',
        after?.observedAt ?? '9999',
        after?.id ?? '',
      ]);
      _check(session);
      return List<PlantObservation>.unmodifiable(
        rows.map(
          (r) => PlantObservation(
            r.read<String>('id'),
            r.read<String>('crop_batch_id'),
            r.read<String>('crop_name'),
            r.read<String>('note'),
            r.read<String>('observed_at'),
          ),
        ),
      );
    });
    _check(session);
    return result;
  });
  Future<void> recordPlantObservation(String org, String crop, String note) =>
      _exclusive(() async {
        final session = _require();
        _scope(org);
        if (!LocalAuth._resourceId(crop)) throw const AuthDenied();
        final text = _note(note, 1000, required: true), id = newId();
        await _db.transaction(() async {
          await _validateSessionCredential(session);
          final actor = await _farmActor(
            session,
            org,
            'activity.create',
            'activity.read',
            kind: 'cropBatch',
            resource: crop,
          );
          final now = _now();
          await _db.customStatement(serviceObservationCreate, [
            id,
            org,
            crop,
            text,
            _utc(DateTime.now()),
            now,
          ]);
          await _farmChanged(session);
          await _db.customStatement(farmAudit, [
            newId(),
            org,
            actor,
            'local.plant.observation',
            id,
            now,
          ]);
          _check(session);
        });
        _check(session);
      });
  // Explicit owner-only logical retention removal; the audit contains no note.
  // Historical encrypted checkpoints may still contain the deleted record.
  Future<void> removePlantObservation(String org, String id, String password) =>
      _exclusive(() async {
        final session = _require();
        _scope(org);
        if (!LocalAuth._resourceId(id)) throw const AuthDenied();
        await _portableReauthenticate(session, org, password);
        await _db.transaction(() async {
          await _validateSessionCredential(session);
          final actor = (await _portableOwner(session, org)).read<String>('id');
          final rows = await _select(serviceObservationRow, [org, id]);
          if (rows.length != 1) throw const AuthDenied();
          await _farmActor(
            session,
            org,
            'activity.cancel',
            'activity.read',
            kind: 'cropBatch',
            resource: rows.single.read<String>('crop_batch_id'),
          );
          await _db.customStatement(serviceObservationDelete, [org, id]);
          await _farmChanged(session);
          await _db.customStatement(farmAudit, [
            newId(),
            org,
            actor,
            'local.plant.observation_removed',
            id,
            _now(),
          ]);
          _check(session);
        });
        _check(session);
      });
}

final class PlantAnalysisRecord {
  final String id, crop, cropId, status, modelSha, imageSha, observedAt;
  final String? label, reason;
  final double? score;
  const PlantAnalysisRecord(
    this.id,
    this.crop,
    this.cropId,
    this.status,
    this.modelSha,
    this.imageSha,
    this.observedAt,
    this.label,
    this.reason,
    this.score,
  );
}

extension LocalPlantAnalysis on LocalAuth {
  Future<void> authorizePlantCapture(String org, String crop) =>
      _exclusive(() async {
        final session = _require();
        LocalAgriculturalServices._scope(org);
        if (!LocalAuth._resourceId(crop)) throw const AuthDenied();
        await _db.transaction(() async {
          await _validateSessionCredential(session);
          await _farmActor(
            session,
            org,
            'activity.create',
            'activity.read',
            kind: 'cropBatch',
            resource: crop,
          );
          _check(session);
        });
        _check(session);
      });
  Future<PlantAnalysisRecord> analyzePlantPhoto(
    String org,
    String crop,
    Uint8List image, {
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required String localPassword,
    required bool consent,
    required bool retain,
    bool retainImage = false,
    PlantPhotoOrigin origin = const PlantPhotoOrigin('unspecified'),
    bool Function()? current,
  }) => _exclusive(() async {
    final session = _require();
    LocalAgriculturalServices._scope(org);
    bool allowed() =>
        identical(this.session, session) && (current?.call() ?? true);
    void checkAllowed() {
      _check(session);
      if (!allowed()) throw const AuthDenied();
    }

    if (!consent ||
        !LocalAuth._resourceId(crop) ||
        image.length < 4 ||
        image.length > 2 * 1024 * 1024 ||
        image[0] != 255 ||
        image[1] != 216 ||
        onlinePassword == localPassword ||
        onlineOrganization.trim().isEmpty) {
      throw const AuthDenied();
    }
    if (retainImage && (!retain || !modelRegistryEnabled)) {
      throw const AuthDenied();
    }
    origin.validate();
    await _portableReauthenticate(session, org, localPassword);
    String? cropFamily;
    Future<void> permit() async {
      checkAllowed();
      await _validateSessionCredential(session);
      await _farmActor(
        session,
        org,
        'activity.create',
        'activity.read',
        kind: 'cropBatch',
        resource: crop,
      );
      final snapshot = (await _select(farmCropSnapshot, [org, crop])).single;
      final family = reviewedPlantCrop(
        _syncMap(jsonDecode(snapshot.read<String>('payload')))['crop_name']
            as String,
      );
      if (family == null || cropFamily != null && cropFamily != family) {
        throw const AuthDenied();
      }
      cropFamily = family;
      checkAllowed();
    }

    await _db.transaction(permit);
    final transport = FarmSyncTransport(server, authorized: allowed);
    final bytes = Uint8List.fromList(image);
    try {
      final digest = (await Sha256().hash(
        bytes,
      )).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      await transport.login(onlineUser, onlinePassword);
      checkAllowed();
      final orgs = await transport.organizations();
      final match = orgs
          .where(
            (o) =>
                o is Map &&
                o['role'] == 'Owner' &&
                o['name'] == onlineOrganization.trim() &&
                _syncId(o['id']),
          )
          .toList();
      if (match.length != 1) throw const AuthDenied();
      final remote = (match.single as Map)['id'] as String;
      final identity = _syncMap(await transport.identity(remote));
      if (identity['organizationId'] != remote ||
          identity['role'] != 'Owner' ||
          !_syncId(identity['accountId'])) {
        throw const AuthDenied();
      }
      final saved = await _select(syncBinding, [org]);
      if (saved.isNotEmpty) {
        final b = _syncMap(jsonDecode(saved.single.read<String>('cursor')));
        if (b['origin'] != transport.origin.origin ||
            b['remoteOrg'] != remote ||
            b['remoteUser'] != identity['accountId'] ||
            b['localUser'] != session.userId) {
          throw const AuthDenied();
        }
      }
      // Explicit separate QA account; never send local credentials, crop IDs, or notes.
      await _db.transaction(permit);
      checkAllowed();
      final result = _syncMap(await transport.analyzePlant(remote, bytes));
      checkAllowed();
      final status = result['status'],
          label = result['label'],
          score = result['score'],
          reason = result['reason'],
          model = result['modelSha256'];
      if (result.length != 6 ||
          !const [
            'hypothesis',
            'uncertain',
            'quality_rejected',
          ].contains(status) ||
          model is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(model) ||
          result['notice'] is! String) {
        throw const FarmConflict();
      }
      if (status == 'hypothesis') {
        if (label is! String ||
            label == 'unknown' ||
            !RegExp(r'^[a-z][a-z0-9_]{1,63}$').hasMatch(label) ||
            score is! num ||
            !score.isFinite ||
            score < 0 ||
            score > 1 ||
            reason != null) {
          throw const FarmConflict();
        }
      } else if (label != null ||
          score != null ||
          (status == 'uncertain'
              ? reason != null
              : !const [
                  'small_image',
                  'exposure',
                  'low_detail',
                ].contains(reason))) {
        throw const FarmConflict();
      }
      return await _db.transaction(() async {
        await permit();
        final row = (await _select(farmCropSnapshot, [org, crop])).single;
        final name =
            (_syncMap(jsonDecode(row.read<String>('payload')))['crop_name']
                as String);
        final id = newId(),
            now = LocalAgriculturalServices._utc(DateTime.now());
        final mismatch =
            status == 'hypothesis' &&
            !compatiblePlantHypothesis(name, label as String);
        final safeStatus = mismatch ? 'uncertain' : status as String;
        final safeLabel = mismatch ? null : label as String?,
            safeScore = mismatch ? null : (score as num?)?.toDouble(),
            safeReason = mismatch ? null : reason as String?;
        if (retain) {
          final actor = await _farmActor(
            session,
            org,
            'activity.create',
            'activity.read',
            kind: 'cropBatch',
            resource: crop,
          );
          await _db.customStatement(serviceAnalysisCreate, [
            id,
            org,
            crop,
            digest,
            model,
            safeStatus,
            safeLabel,
            safeScore,
            safeReason,
            now,
          ]);
          await _farmChanged(session);
          if (modelRegistryEnabled) {
            final asset = retainImage
                ? await _storeAsset(
                    session,
                    org,
                    crop,
                    'jpeg',
                    bytes,
                    active: allowed,
                  )
                : null;
            await _retainPlantProvenance(
              session,
              org,
              crop,
              id,
              asset?.id,
              origin,
              'remote_qa',
              mismatch
                  ? 'crop_mismatch'
                  : safeStatus == 'uncertain'
                  ? 'uncertain'
                  : safeStatus == 'quality_rejected'
                  ? 'quality_rejected'
                  : null,
            );
          }
          await _db.customStatement(farmAudit, [
            newId(),
            org,
            actor,
            'local.plant.analysis_retained',
            id,
            now,
          ]);
        }
        checkAllowed();
        return PlantAnalysisRecord(
          id,
          name,
          crop,
          safeStatus,
          model,
          digest,
          now,
          safeLabel,
          safeReason,
          safeScore,
        );
      });
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      await transport.close();
    }
  });
  Future<PlantAnalysisRecord> analyzePlantOffline(
    String org,
    String crop,
    Uint8List image, {
    required String localPassword,
    required bool consent,
    required bool retain,
    bool retainImage = false,
    PlantPhotoOrigin origin = const PlantPhotoOrigin('unspecified'),
    LocalComputeWorker? desktopWorker,
    bool Function()? current,
  }) => _exclusive(() async {
    final session = _require();
    LocalAgriculturalServices._scope(org);
    bool allowed() =>
        identical(this.session, session) && (current?.call() ?? true);
    void checkAllowed() {
      _check(session);
      if (!allowed()) throw const AuthDenied();
    }

    if (!(nativeVisionEnabled ||
            desktopWorkerSupported && desktopWorker != null) ||
        !consent ||
        !LocalAuth._resourceId(crop) ||
        image.length < 4 ||
        image.length > 2 * 1024 * 1024 ||
        image[0] != 255 ||
        image[1] != 216) {
      throw const AuthDenied();
    }
    if (retainImage && (!retain || !modelRegistryEnabled)) {
      throw const AuthDenied();
    }
    origin.validate();
    await _portableReauthenticate(session, org, localPassword);
    String? cropFamily;
    Future<void> permit() async {
      checkAllowed();
      await _validateSessionCredential(session);
      await _farmActor(
        session,
        org,
        'activity.create',
        'activity.read',
        kind: 'cropBatch',
        resource: crop,
      );
      final snapshot = (await _select(farmCropSnapshot, [org, crop])).single;
      final family = reviewedPlantCrop(
        _syncMap(jsonDecode(snapshot.read<String>('payload')))['crop_name']
            as String,
      );
      if (family == null || cropFamily != null && cropFamily != family) {
        throw const AuthDenied();
      }
      cropFamily = family;
      checkAllowed();
    }

    await _db.transaction(permit);
    final bytes = Uint8List.fromList(image);
    try {
      final digest = (await Sha256().hash(
        bytes,
      )).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      checkAllowed();
      final Object? raw;
      if (desktopWorker != null && desktopWorkerSupported) {
        final response = await desktopWorker.vision(bytes, current: allowed);
        raw = <String, Object?>{
          'status': response['status'],
          'label': response['label'],
          'score': response['score'],
          'reason': response['reason'],
          'modelSha256': response['model_sha256'],
          'notice': 'Orientative local result',
        };
      } else {
        raw = await const MethodChannel(
          'com.agrosmart/plant_local_v1',
        ).invokeMethod<Object?>('analyze', bytes);
      }
      checkAllowed();
      if (raw is! Map) throw const FarmConflict();
      final result = Map<String, Object?>.from(raw);
      final status = result['status'],
          label = result['label'],
          score = result['score'],
          reason = result['reason'],
          model = result['modelSha256'];
      if (result.length != 6 ||
          !const [
            'hypothesis',
            'uncertain',
            'quality_rejected',
          ].contains(status) ||
          model is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(model) ||
          result['notice'] is! String) {
        throw const FarmConflict();
      }
      if (status == 'hypothesis') {
        if (label is! String ||
            label == 'unknown' ||
            !RegExp(r'^[a-z][a-z0-9_]{1,63}$').hasMatch(label) ||
            score is! num ||
            !score.isFinite ||
            score < 0 ||
            score > 1 ||
            reason != null) {
          throw const FarmConflict();
        }
      } else if (label != null ||
          score != null ||
          (status == 'uncertain'
              ? reason != null
              : !const [
                  'small_image',
                  'exposure',
                  'low_detail',
                ].contains(reason))) {
        throw const FarmConflict();
      }
      return await _db.transaction(() async {
        await permit();
        final row = (await _select(farmCropSnapshot, [org, crop])).single;
        final name =
            (_syncMap(jsonDecode(row.read<String>('payload')))['crop_name']
                as String);
        final id = newId(),
            now = LocalAgriculturalServices._utc(DateTime.now());
        final mismatch =
            status == 'hypothesis' &&
            !compatiblePlantHypothesis(name, label as String);
        final safeStatus = mismatch ? 'uncertain' : status as String;
        final safeLabel = mismatch ? null : label as String?,
            safeScore = mismatch ? null : (score as num?)?.toDouble(),
            safeReason = mismatch ? null : reason as String?;
        if (retain) {
          final actor = await _farmActor(
            session,
            org,
            'activity.create',
            'activity.read',
            kind: 'cropBatch',
            resource: crop,
          );
          await _db.customStatement(serviceAnalysisCreate, [
            id,
            org,
            crop,
            digest,
            model,
            safeStatus,
            safeLabel,
            safeScore,
            safeReason,
            now,
          ]);
          await _farmChanged(session);
          if (modelRegistryEnabled) {
            final asset = retainImage
                ? await _storeAsset(
                    session,
                    org,
                    crop,
                    'jpeg',
                    bytes,
                    active: allowed,
                  )
                : null;
            await _retainPlantProvenance(
              session,
              org,
              crop,
              id,
              asset?.id,
              origin,
              desktopWorker != null && desktopWorkerSupported
                  ? 'desktop_local'
                  : 'native_local',
              mismatch
                  ? 'crop_mismatch'
                  : safeStatus == 'uncertain'
                  ? 'uncertain'
                  : safeStatus == 'quality_rejected'
                  ? 'quality_rejected'
                  : null,
            );
          }
          await _db.customStatement(farmAudit, [
            newId(),
            org,
            actor,
            'local.plant.analysis_retained',
            id,
            now,
          ]);
        }
        checkAllowed();
        return PlantAnalysisRecord(
          id,
          name,
          crop,
          safeStatus,
          model,
          digest,
          now,
          safeLabel,
          safeReason,
          safeScore,
        );
      });
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  });
  Future<List<PlantAnalysisRecord>> plantAnalyses(
    String org, {
    PlantAnalysisRecord? after,
  }) => _exclusive(() async {
    final session = _require();
    LocalAgriculturalServices._scope(org);
    final result = await _db.transaction(() async {
      await _validateSessionCredential(session);
      final rows = await _select(serviceAnalysisPage, [
        org,
        session.userId,
        'activity.read',
        after?.observedAt ?? '9999',
        after?.id ?? '',
      ]);
      _check(session);
      return List<PlantAnalysisRecord>.unmodifiable(
        rows.map(
          (r) => PlantAnalysisRecord(
            r.read<String>('id'),
            r.read<String>('crop_name'),
            r.read<String>('crop_batch_id'),
            r.read<String>('status'),
            r.read<String>('model_sha256'),
            r.read<String>('image_sha256'),
            r.read<String>('observed_at'),
            r.readNullable<String>('label'),
            r.readNullable<String>('reason'),
            r.readNullable<double>('score'),
          ),
        ),
      );
    });
    _check(session);
    return result;
  });
  Future<void> removePlantAnalysis(String org, String id, String password) =>
      _exclusive(() async {
        final session = _require();
        LocalAgriculturalServices._scope(org);
        if (!LocalAuth._resourceId(id)) throw const AuthDenied();
        await _portableReauthenticate(session, org, password);
        await _db.transaction(() async {
          await _validateSessionCredential(session);
          final actor = (await _portableOwner(session, org)).read<String>('id');
          final rows = await _select(serviceAnalysisRow, [org, id]);
          if (rows.length != 1) throw const AuthDenied();
          await _farmActor(
            session,
            org,
            'activity.cancel',
            'activity.read',
            kind: 'cropBatch',
            resource: rows.single.read<String>('crop_batch_id'),
          );
          await _db.customStatement(serviceAnalysisDelete, [org, id]);
          await _farmChanged(session);
          await _db.customStatement(farmAudit, [
            newId(),
            org,
            actor,
            'local.plant.analysis_removed',
            id,
            _now(),
          ]);
          _check(session);
        });
        _check(session);
      });
}
