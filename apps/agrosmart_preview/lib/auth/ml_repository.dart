part of 'local_auth.dart';

final class FarmModelRun {
  final String id, createdAt, datasetSha;
  final Map<String, Object?> report;
  const FarmModelRun(this.id, this.createdAt, this.datasetSha, this.report);
}

extension FarmLocalLearning on LocalAuth {
  Future<void> _mlPermit(
    LocalSession session,
    String org,
    String resource,
    bool harvest,
  ) async {
    if (!libraryEnabled || !LocalAuth._resourceId(resource)) {
      throw const AuthDenied();
    }
    await _insightMember(session, org);
    if (harvest) {
      await _farmActor(
        session,
        org,
        'report.read',
        'activity.read',
        kind: 'cropBatch',
        resource: resource,
      );
    } else {
      await _farmActor(
        session,
        org,
        'inventory.read',
        'report.read',
        kind: 'input',
        resource: resource,
      );
    }
    _check(session);
  }

  Future<Map<String, Object?>> _mlRequest(
    LocalSession session,
    String org,
    String resource,
    bool harvest, {
    bool extended = false,
  }) async {
    await _mlPermit(session, org, resource, harvest);
    final now = DateTime.now().toUtc();
    // Complete UTC Monday-to-Monday weeks: do not shift every day. Older
    // rolling-day evaluations safely become stale rather than being reused.
    final end = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - DateTime.monday)).toIso8601String();
    final rows = await _select(
      harvest
          ? (extended ? mlHarvestMonitoringSeries : mlHarvestSeries)
          : (extended ? mlSupplyMonitoringSeries : mlSupplySeries),
      [org, session.userId, resource, if (!harvest) end],
    );
    _check(session);
    final ordered = harvest ? rows.reversed : rows;
    final series = <Map<String, Object?>>[];
    for (final r in ordered) {
      final day = harvest
          ? r.read<String>('finished').substring(0, 10)
          : r.read<String>('day');
      if (series.isNotEmpty &&
          day.compareTo(series.last['date'] as String) <= 0) {
        return <String, Object?>{
          'kind': harvest ? 'harvest_cycles' : 'weekly_consumption',
          'series': [],
          'stock': harvest ? null : 0,
        };
      }
      series.add({'date': day, 'milli': r.read<int>('milli')});
    }
    // Alphabetical key order matches the Python canonical JSON for these ASCII/numeric fields.
    return <String, Object?>{
      'kind': harvest ? 'harvest_cycles' : 'weekly_consumption',
      'series': series,
      'stock': harvest
          ? null
          : rows.isEmpty
          ? 0
          : rows.first.read<int>('stock'),
    };
  }

  Future<String> _mlHash(String value) async => (await Sha256().hash(
    utf8.encode(value),
  )).bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  Future<int> farmTrainingSamples(
    String org,
    String resource, {
    required bool harvest,
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(session, expected)) throw const AuthDenied();
    final request = await _db.transaction(
      () => _mlRequest(session, org, resource, harvest),
    );
    _check(session);
    return (request['series'] as List).length;
  });
  Future<Map<String, Object?>> trainFarmProjection(
    String org,
    String resource, {
    required bool harvest,
    required bool consent,
    required LocalComputeWorker worker,
    required LocalSession expected,
    bool saveEvaluation = false,
  }) => _exclusive(() async {
    final session = _require();
    if (!desktopWorkerSupported ||
        !identical(session, expected) ||
        !consent ||
        saveEvaluation && !modelRegistryEnabled) {
      throw const AuthDenied();
    }
    final request = await _db.transaction(
      () => _mlRequest(session, org, resource, harvest),
    );
    _check(session);
    final fingerprint = await _mlHash(jsonEncode(request));
    final result = await worker.predict(
      request,
      current: () => identical(this.session, session),
    );
    await _db.transaction(() async {
      // A new evaluation cannot be applied if the source records changed while training.
      final fresh = await _mlRequest(session, org, resource, harvest);
      if (await _mlHash(jsonEncode(fresh)) != fingerprint) {
        throw const FarmConflict();
      }
      _check(session);
      if (!const [
        'evaluated',
        'insufficient_history',
      ].contains(result['status'])) {
        throw const FarmConflict();
      }
      if (result['status'] == 'evaluated') {
        if (result['dataset_sha256'] != fingerprint ||
            result['evaluation_protocol'] != 'expanding_v2' ||
            result['model_artifact'] is! Map ||
            !const [
              'median',
              'linear',
              'random_forest',
              'gradient_boosting',
            ].contains(result['selected'])) {
          throw const FarmConflict();
        }
        if (saveEvaluation) {
          final payload = jsonEncode(result);
          if (payload.length > 262144) throw const FarmConflict();
          final hash = await _mlHash(payload);
          _check(session);
          await _db.customStatement(mlRunAdd, [
            org,
            session.userId,
            newId(),
            request['kind'],
            resource,
            fingerprint,
            hash,
            payload,
            LocalAgriculturalServices._utc(DateTime.now()),
          ]);
          await _farmChanged(session);
        }
      }
      _check(session);
    });
    _check(session);
    return result;
  });
  Future<List<FarmModelRun>> farmModelRuns(
    String org,
    String resource, {
    required bool harvest,
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!modelRegistryEnabled || !identical(session, expected)) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _mlPermit(session, org, resource, harvest);
      final rows = await _select(mlRunList, [
        org,
        session.userId,
        harvest ? 'harvest_cycles' : 'weekly_consumption',
        resource,
      ]);
      final runs = <FarmModelRun>[];
      for (final row in rows) {
        final payload = row.read<String>('payload');
        if (await _mlHash(payload) != row.read<String>('report_sha')) {
          throw const FarmConflict();
        }
        final parsed = jsonDecode(payload);
        if (parsed is! Map<String, dynamic> ||
            parsed['dataset_sha256'] != row.read<String>('dataset_sha') ||
            parsed['status'] != 'evaluated') {
          throw const FarmConflict();
        }
        runs.add(
          FarmModelRun(
            row.read<String>('id'),
            row.read<String>('created_at'),
            row.read<String>('dataset_sha'),
            Map<String, Object?>.from(parsed),
          ),
        );
      }
      _check(session);
      return List<FarmModelRun>.unmodifiable(runs);
    });
    _check(session);
    return result;
  });
  // Explicit evaluation or persistent activation after successful replay. Re-read the artifact and current authorized
  // series before AND after the worker. A changed series or stock invalidates
  // the evaluation; a historical report never becomes a live forecast by itself.
  Future<Map<String, Object?>> replayFarmModelRun(
    String org,
    String resource,
    String id, {
    required bool harvest,
    required bool consent,
    required LocalComputeWorker worker,
    required LocalSession expected,
    bool persist = false,
    bool requireActive = false,
  }) => _exclusive(() async {
    final session = _require();
    if (!modelRegistryEnabled ||
        !desktopWorkerSupported ||
        !consent ||
        !identical(session, expected) ||
        !LocalAuth._resourceId(id) ||
        persist && requireActive) {
      throw const AuthDenied();
    }
    final kind = harvest ? 'harvest_cycles' : 'weekly_consumption';
    Future<
      ({
        Map<String, Object?> dataset,
        Map<String, Object?> history,
        Map<String, Object?> report,
        String fingerprint,
        String historyHash,
        String reportHash,
        String scopeHash,
      })
    >
    read() async {
      final dataset = await _mlRequest(session, org, resource, harvest);
      final history = await _mlRequest(
        session,
        org,
        resource,
        harvest,
        extended: true,
      );
      final historyHash = await _mlHash(jsonEncode(history));
      final rows = await _select(mlRunById, [
        org,
        session.userId,
        kind,
        resource,
        id,
      ]);
      _check(session);
      if (rows.length != 1) throw const AuthDenied();
      final row = rows.single,
          payload = row.read<String>('payload'),
          hash = await _mlHash(payload);
      if (hash != row.read<String>('report_sha')) throw const FarmConflict();
      final parsed = jsonDecode(payload);
      if (parsed is! Map<String, dynamic> ||
          parsed['dataset_sha256'] != row.read<String>('dataset_sha') ||
          parsed['status'] != 'evaluated') {
        throw const FarmConflict();
      }
      final fingerprint = await _mlHash(jsonEncode(dataset));
      _check(session);
      final scopeHash = await _mlScopeHash(session, org);
      return (
        dataset: dataset,
        history: history,
        historyHash: historyHash,
        report: Map<String, Object?>.from(parsed),
        fingerprint: fingerprint,
        reportHash: hash,
        scopeHash: scopeHash,
      );
    }

    final before = await _db.transaction(() async {
      final value = await read();
      if (requireActive) {
        final active = await _select(mlActiveGet, [
          org,
          session.userId,
          kind,
          resource,
        ]);
        if (active.length != 1 ||
            active.single.read<String>('run_id') != id ||
            active.single.read<String>('scope_sha') != value.scopeHash) {
          return null;
        }
      }
      return value;
    });
    if (before == null) return {'status': 'stale'};
    final answer = await worker.replay({
      'dataset': before.dataset,
      'history': before.history,
      'report': before.report,
    }, current: () => identical(this.session, session));
    if (answer['status'] == 'stale') {
      return _db.transaction(() async {
        final after = await read();
        _check(session);
        if (requireActive) {
          final rows = await _select(mlActiveGet, [
            org,
            session.userId,
            kind,
            resource,
          ]);
          if (rows.length == 1 && rows.single.read<String>('run_id') == id) {
            await _db.customStatement(mlActiveClear, [
              org,
              session.userId,
              kind,
              resource,
            ]);
            _check(session);
          }
        }
        if (before.fingerprint != after.fingerprint ||
            before.historyHash != after.historyHash ||
            before.scopeHash != after.scopeHash ||
            before.reportHash != after.reportHash) {
          return {'status': 'stale'};
        }
        return answer;
      });
    }
    if (answer['status'] != 'replayed' ||
        answer['dataset_sha256'] != before.fingerprint ||
        answer['model_sha256'] != before.report['model_sha256'] ||
        answer['selected'] != before.report['selected'] ||
        answer['prediction'] is! num ||
        !(answer['prediction'] as num).isFinite) {
      throw const FarmConflict();
    }
    return await _db.transaction(() async {
      final after = await read();
      _check(session);
      if (before.fingerprint != after.fingerprint ||
          before.historyHash != after.historyHash ||
          before.reportHash != after.reportHash ||
          before.scopeHash != after.scopeHash) {
        return {'status': 'stale'};
      }
      if (requireActive) {
        final rows = await _select(mlActiveGet, [
          org,
          session.userId,
          kind,
          resource,
        ]);
        if (rows.length != 1 ||
            rows.single.read<String>('run_id') != id ||
            rows.single.read<String>('scope_sha') != after.scopeHash) {
          return {'status': 'stale'};
        }
      }
      if (persist) {
        await _db.customStatement(mlActiveSet, [
          org,
          session.userId,
          kind,
          resource,
          id,
          after.scopeHash,
          LocalAgriculturalServices._utc(DateTime.now()),
        ]);
        await _farmChanged(session);
      }
      _check(session);
      return {
        ...answer,
        'active_run_id': id,
        'persistent': persist || requireActive,
      };
    });
  });
  Future<String> _mlScopeHash(LocalSession session, String org) async {
    final rows = await _select(mlScopeStamp, [org, session.userId]);
    _check(session);
    return _mlHash(
      jsonEncode(
        rows
            .map(
              (r) => [
                r.read<String>('role_code'),
                r.read<String>('permission_code'),
                r.read<String>('scope_kind'),
                r.read<String>('resource_id'),
              ],
            )
            .toList(),
      ),
    );
  }

  Future<Map<String, Object?>?> activeFarmModel(
    String org,
    String resource, {
    required bool harvest,
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!modelRegistryEnabled || !identical(session, expected)) {
      throw const AuthDenied();
    }
    return _db.transaction(() async {
      final request = await _mlRequest(session, org, resource, harvest);
      final rows = await _select(mlActiveGet, [
        org,
        session.userId,
        request['kind'] as String,
        resource,
      ]);
      _check(session);
      if (rows.isEmpty) return null;
      final row = rows.single;
      final stale =
          row.read<String>('dataset_sha') !=
              await _mlHash(jsonEncode(request)) ||
          row.read<String>('scope_sha') != await _mlScopeHash(session, org);
      if (stale) {
        await _db.customStatement(mlActiveClear, [
          org,
          session.userId,
          request['kind'],
          resource,
        ]);
      }
      _check(session);
      return {
        'id': row.read<String>('run_id'),
        'activated_at': row.read<String>('activated_at'),
        'status': stale ? 'stale' : 'selected',
      };
    });
  });
  // Read the already replay-verified forecast only when the immutable report,
  // exact authorized input, scope and active selection still match. No worker
  // invocation, export, or generative prompt. Called inside the assistant read
  // transaction, not recursively through _exclusive.
  Future<({double prediction, String family, String evaluatedAt})?>
  _assistantActiveForecast(
    LocalSession session,
    String org,
    String resource,
    bool harvest,
  ) async {
    if (!modelRegistryEnabled) return null;
    final kind = harvest ? 'harvest_cycles' : 'weekly_consumption';
    final active = await _select(mlActiveGet, [
      org,
      session.userId,
      kind,
      resource,
    ]);
    if (active.isEmpty) return null;
    final row = active.single;
    final request = await _mlRequest(session, org, resource, harvest);
    if (row.read<String>('dataset_sha') != await _mlHash(jsonEncode(request)) ||
        row.read<String>('scope_sha') != await _mlScopeHash(session, org)) {
      return null;
    }
    final runs = await _select(mlRunById, [
      org,
      session.userId,
      kind,
      resource,
      row.read<String>('run_id'),
    ]);
    if (runs.length != 1) return null;
    final run = runs.single, payload = run.read<String>('payload');
    if (await _mlHash(payload) != row.read<String>('report_sha') ||
        run.read<String>('report_sha') != row.read<String>('report_sha')) {
      return null;
    }
    final report = jsonDecode(payload);
    if (report is! Map<String, dynamic> ||
        report['status'] != 'evaluated' ||
        report['evaluation_protocol'] != 'expanding_v2' ||
        report['dataset_sha256'] != row.read<String>('dataset_sha') ||
        report['horizon'] != (harvest ? 1 : 2) ||
        report['samples'] != (request['series'] as List).length ||
        report['model_artifact'] is! Map ||
        !const [
          'median',
          'linear',
          'random_forest',
          'gradient_boosting',
        ].contains(report['selected'])) {
      return null;
    }
    final prediction = report['prediction'];
    if (prediction is! num || !prediction.isFinite || prediction < 0) {
      return null;
    }
    for (final phase in ['validation', 'holdout']) {
      final scores = report[phase];
      if (scores is! Map ||
          scores['median'] is! Map ||
          scores[report['selected']] is! Map) {
        return null;
      }
      final ref = (scores['median'] as Map)['mae'],
          score = (scores[report['selected']] as Map)['mae'];
      if (ref is! num ||
          score is! num ||
          !ref.isFinite ||
          !score.isFinite ||
          ref < 0 ||
          score < 0 ||
          report['selected'] != 'median' && score >= ref * .95) {
        return null;
      }
    }
    _check(session);
    return (
      prediction: prediction.toDouble(),
      family: report['selected'] as String,
      evaluatedAt: run.read<String>('created_at'),
    );
  }

  Future<void> clearActiveFarmModel(
    String org,
    String resource, {
    required bool harvest,
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!modelRegistryEnabled || !identical(session, expected)) {
      throw const AuthDenied();
    }
    await _db.transaction(() async {
      await _mlPermit(session, org, resource, harvest);
      await _db.customStatement(mlActiveClear, [
        org,
        session.userId,
        harvest ? 'harvest_cycles' : 'weekly_consumption',
        resource,
      ]);
      _check(session);
    });
  });
  Future<void> deleteFarmModelRun(
    String org,
    String resource,
    String id, {
    required bool harvest,
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!modelRegistryEnabled ||
        !identical(session, expected) ||
        !LocalAuth._resourceId(id)) {
      throw const AuthDenied();
    }
    await _db.transaction(() async {
      await _mlPermit(session, org, resource, harvest);
      await _db.customStatement(mlRunDelete, [
        org,
        session.userId,
        harvest ? 'harvest_cycles' : 'weekly_consumption',
        resource,
        id,
      ]);
      await _farmChanged(session);
    });
    _check(session);
  });
}
