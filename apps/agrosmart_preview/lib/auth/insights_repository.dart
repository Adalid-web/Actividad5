part of 'local_auth.dart';

extension FarmInsightsRepository on LocalAuth {
  Future<void> _insightMember(LocalSession session, String org) async {
    if (!insightsEnabled || !LocalAuth._resourceId(org)) {
      throw const AuthDenied();
    }
    await _validateSessionCredential(session);
    final actor = await _select(
      "SELECT m.id FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id WHERE m.organization_id=? AND u.id=? AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local'",
      [org, session.userId],
    );
    if (actor.length != 1) throw const AuthDenied();
    _check(session);
  }

  Future<HarvestEstimate> harvestEstimate(String org, String crop) =>
      _exclusive(() async {
        final session = _require();
        if (!LocalAuth._resourceId(crop)) throw const AuthDenied();
        final result = await _db.transaction(() async {
          await _insightMember(session, org);
          final allowed = await _select(resourceDetailSql, [
            org,
            'cropBatch',
            crop,
            session.userId,
          ]);
          if (allowed.length != 1) throw const AuthDenied();
          final rows = await _select(insightHarvestSamples, [
            org,
            session.userId,
            crop,
          ]);
          _check(session);
          return HarvestEstimate.fromMilli(
            rows.map((r) => r.read<int>('milli')),
          );
        });
        _check(session);
        return result;
      });
  Future<SavedFarmForecast?> cachedWeather(String org) => _exclusive(() async {
    final session = _require();
    final result = await _db.transaction(() async {
      await _insightMember(session, org);
      final rows = await _select(insightWeatherRead, [org, session.userId]);
      _check(session);
      if (rows.isEmpty) return null;
      final row = rows.single;
      return SavedFarmForecast(
        row.read<String>('latitude'),
        row.read<String>('longitude'),
        FarmForecast.parse(jsonDecode(row.read<String>('payload'))),
      );
    });
    _check(session);
    return result;
  });
  Future<void> clearWeather(String org) => _exclusive(() async {
    final session = _require();
    await _db.transaction(() async {
      await _insightMember(session, org);
      await _db.customStatement(insightWeatherClear, [org, session.userId]);
      _check(session);
    });
  });
  Future<SavedFarmForecast> refreshWeather(
    String org, {
    required double latitude,
    required double longitude,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required String localPassword,
    required bool consent,
  }) => _exclusive(() async {
    final session = _require();
    if (!consent ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180 ||
        onlinePassword == localPassword ||
        onlineOrganization.trim().isEmpty) {
      throw const AuthDenied();
    }
    await _insightMember(session, org);
    await _portableReauthenticate(session, org, localPassword);
    final lat = latitude.toStringAsFixed(2), lon = longitude.toStringAsFixed(2);
    final transport = FarmSyncTransport(
      server,
      authorized: () => identical(this.session, session),
    );
    try {
      await transport.login(onlineUser, onlinePassword);
      _check(session);
      final orgs = await transport.organizations();
      final matches = orgs
          .where(
            (o) =>
                o is Map &&
                o['role'] == 'Owner' &&
                o['name'] == onlineOrganization.trim() &&
                _syncId(o['id']),
          )
          .toList();
      if (matches.length != 1) throw const AuthDenied();
      final remote = (matches.single as Map)['id'] as String;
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
      await _insightMember(session, org);
      _check(session);
      final forecast = FarmForecast.parse(
        await transport.weather(remote, double.parse(lat), double.parse(lon)),
      );
      _check(session);
      if (!forecast.fresh(DateTime.now())) throw const FarmConflict();
      await _db.transaction(() async {
        await _insightMember(session, org);
        final stamp = LocalAgriculturalServices._utc(forecast.retrievedAt);
        await _db.customStatement(insightWeatherWrite, [
          org,
          session.userId,
          lat,
          lon,
          stamp,
          jsonEncode(forecast.toJson()),
        ]);
        final saved = (await _select(insightWeatherRead, [
          org,
          session.userId,
        ])).single;
        if (saved.read<String>('retrieved_at') != stamp ||
            saved.read<String>('latitude') != lat ||
            saved.read<String>('longitude') != lon) {
          throw const FarmConflict();
        }
        _check(session);
      });
      _check(session);
      return SavedFarmForecast(lat, lon, forecast);
    } finally {
      await transport.close();
    }
  });

  /// General guidance only. No record contents, credentials or prior messages
  /// are included in the model prompt. A canceled UI may discard a late result.
  Future<String> askGeneralAssistant(
    String org, {
    required String question,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required String localPassword,
    required bool consent,
    required bool Function() current,
  }) => _exclusive(() async {
    final session = _require();
    final text = LocalAgriculturalServices._note(
      question,
      1000,
      required: true,
    );
    if (!consent ||
        !current() ||
        onlinePassword == localPassword ||
        onlineOrganization.trim().isEmpty) {
      throw const AuthDenied();
    }
    await _insightMember(session, org);
    await _portableReauthenticate(session, org, localPassword);
    final transport = FarmSyncTransport(
      server,
      authorized: () => identical(this.session, session) && current(),
    );
    try {
      await transport.login(onlineUser, onlinePassword);
      _check(session);
      final orgs = await transport.organizations();
      final matches = orgs
          .where(
            (o) =>
                o is Map &&
                o['role'] == 'Owner' &&
                o['name'] == onlineOrganization.trim() &&
                _syncId(o['id']),
          )
          .toList();
      if (matches.length != 1) throw const AuthDenied();
      final remote = (matches.single as Map)['id'] as String;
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
      await _insightMember(session, org);
      if (!current()) throw const AuthDenied();
      final response = _syncMap(await transport.generalAssistant(remote, text));
      _check(session);
      await _insightMember(session, org);
      if (!current()) throw const AuthDenied();
      if (response.length != 3 ||
          response['answer'] is! String ||
          response['model'] is! String ||
          response['disclaimer'] is! String) {
        throw const FarmConflict();
      }
      return '${LocalAgriculturalServices._note(response['answer'] as String, 8000, required: true)}\n\nOrientación generativa, no datos de finca ni diagnóstico. Verifica con un agrónomo.';
    } finally {
      await transport.close();
    }
  });
  Future<GeneralReply> askGeneralConversation(
    String org, {
    required String question,
    required String server,
    required String onlineUser,
    required String onlinePassword,
    required String onlineOrganization,
    required String localPassword,
    required bool consent,
    required bool Function() current,
    required List<GeneralContextTurn> context,
    required void Function(String) progress,
  }) => _exclusive(() async {
    final session = _require();
    final text = LocalAgriculturalServices._note(
      question,
      1000,
      required: true,
    );
    if (!conversationsEnabled ||
        context.length > 2 ||
        !consent ||
        !current() ||
        onlinePassword == localPassword ||
        onlineOrganization.trim().isEmpty) {
      throw const AuthDenied();
    }
    await _insightMember(session, org);
    await _portableReauthenticate(session, org, localPassword);
    final transport = FarmSyncTransport(
      server,
      authorized: () => identical(this.session, session) && current(),
    );
    try {
      await transport.login(onlineUser, onlinePassword);
      _check(session);
      final orgs = await transport.organizations();
      final matches = orgs
          .where(
            (o) =>
                o is Map &&
                o['role'] == 'Owner' &&
                o['name'] == onlineOrganization.trim() &&
                _syncId(o['id']),
          )
          .toList();
      if (matches.length != 1) throw const AuthDenied();
      final remote = (matches.single as Map)['id'] as String;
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
      await _insightMember(session, org);
      if (!current()) throw const AuthDenied();
      for (final turn in context) {
        LocalAgriculturalServices._note(turn.question, 1000, required: true);
        LocalAgriculturalServices._note(turn.answer, 1500, required: true);
      }
      final response = await transport.streamAssistant(remote, text, context, (
        partial,
      ) {
        _check(session);
        if (!current()) throw const AuthDenied();
        progress(partial);
      });
      _check(session);
      await _insightMember(session, org);
      if (!current()) throw const AuthDenied();
      return response;
    } finally {
      await transport.close();
    }
  });
  Future<List<SavedAssistantQuery>> savedAssistantQueries(String org) =>
      _exclusive(() async {
        final session = _require();
        final result = await _db.transaction(() async {
          await _insightMember(session, org);
          await _db.customStatement(insightQueryTrim, [
            org,
            session.userId,
            LocalAgriculturalServices._utc(
              DateTime.now().subtract(const Duration(days: 30)),
            ),
          ]);
          final rows = await _select(insightQueryPage, [org, session.userId]);
          _check(session);
          return List<SavedAssistantQuery>.unmodifiable(
            rows.map(
              (r) => SavedAssistantQuery(
                r.read<String>('id'),
                r.read<String>('question'),
                r.read<String>('created_at'),
              ),
            ),
          );
        });
        _check(session);
        return result;
      });
  Future<void> saveAssistantQuery(String org, String question) =>
      _exclusive(() async {
        final session = _require(),
            text = LocalAgriculturalServices._note(
              question,
              1000,
              required: true,
            );
        await _db.transaction(() async {
          await _insightMember(session, org);
          await _db.customStatement(insightQueryAdd, [
            org,
            session.userId,
            newId(),
            text,
            LocalAgriculturalServices._utc(DateTime.now()),
          ]);
          await _db.customStatement(insightQueryTrim, [
            org,
            session.userId,
            LocalAgriculturalServices._utc(
              DateTime.now().subtract(const Duration(days: 30)),
            ),
          ]);
          _check(session);
        });
      });
  Future<void> clearAssistantQueries(String org) => _exclusive(() async {
    final session = _require();
    await _db.transaction(() async {
      await _insightMember(session, org);
      await _db.customStatement(insightQueryClear, [org, session.userId]);
      _check(session);
    });
  });
}
