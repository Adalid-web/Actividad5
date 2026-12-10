part of 'local_auth.dart';

extension FarmPlotMap on LocalAuth {
  Future<List<PlotMapPoint>> farmPlotMap(String org, {String? after}) =>
      _exclusive(() async {
        final session = _require();
        if (!conversationsEnabled ||
            (after != null && !LocalAuth._resourceId(after))) {
          throw const AuthDenied();
        }
        final result = await _db.transaction(() async {
          await _insightMember(session, org);
          final rows = await _select(plotMapPage, [
            org,
            session.userId,
            after ?? '',
          ]);
          _check(session);
          return List<PlotMapPoint>.unmodifiable(
            rows.map(
              (r) => PlotMapPoint(
                r.read<String>('id'),
                r.read<String>('label'),
                r.readNullable<double>('latitude'),
                r.readNullable<double>('longitude'),
                r.readNullable<int>('revision'),
              ),
            ),
          );
        });
        _check(session);
        return result;
      });
  Future<void> setPlotCoordinates(
    String org,
    String plot,
    double? lat,
    double? lon, {
    required int? revision,
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!conversationsEnabled ||
        !identical(session, expected) ||
        !LocalAuth._resourceId(plot) ||
        (lat == null) != (lon == null) ||
        revision != null && revision < 1) {
      throw const AuthDenied();
    }
    if (lat != null &&
        (!lat.isFinite ||
            lon == null ||
            !lon.isFinite ||
            lat.abs() > 90 ||
            lon.abs() > 180)) {
      throw const FormatException('Coordinates');
    }
    await _db.transaction(() async {
      await _insightMember(session, org);
      final actor = await _farmActor(
        session,
        org,
        'plot.update',
        'plot.read',
        kind: 'plot',
        resource: plot,
      );
      final now = LocalAgriculturalServices._utc(DateTime.now());
      if (lat == null) {
        if (revision == null) throw const FarmConflict();
        await _db.customStatement(plotMapDelete, [org, plot, revision]);
      } else if (revision == null) {
        await _db.customStatement(plotMapInsert, [org, plot, lat, lon, now]);
      } else {
        await _db.customStatement(plotMapUpdate, [
          lat,
          lon,
          now,
          org,
          plot,
          revision,
        ]);
      }
      await _farmChanged(session);
      await _db.customStatement(farmAudit, [
        newId(),
        org,
        actor,
        lat == null
            ? 'local.plot.coordinates_removed'
            : 'local.plot.coordinates_saved',
        plot,
        now,
      ]);
      _check(session);
    });
    _check(session);
  });
}

extension FarmPlotBoundaries on LocalAuth {
  Future<PlotBoundary?> farmPlotBoundary(
    String org,
    String plot, {
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!libraryEnabled ||
        !identical(session, expected) ||
        !LocalAuth._resourceId(plot)) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _insightMember(session, org);
      final allowed = await _select(resourceDetailSql, [
        org,
        'plot',
        plot,
        session.userId,
      ]);
      if (allowed.length != 1) throw const AuthDenied();
      final rows = await _select(plotBoundaryRead, [org, session.userId, plot]);
      _check(session);
      return rows.isEmpty
          ? null
          : PlotBoundary.parse(
              jsonDecode(rows.single.read<String>('vertices')),
              revision: rows.single.read<int>('revision'),
            );
    });
    _check(session);
    return result;
  });
  Future<void> setPlotBoundary(
    String org,
    String plot,
    PlotBoundary? boundary, {
    required int? revision,
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!libraryEnabled ||
        !identical(session, expected) ||
        !LocalAuth._resourceId(plot) ||
        (revision != null && revision < 1)) {
      throw const AuthDenied();
    }
    final serialized = boundary == null
        ? null
        : jsonEncode(
            PlotBoundary.parse(
              boundary.vertices.map((p) => p.toJson()).toList(),
            ).vertices.map((p) => p.toJson()).toList(),
          );
    await _db.transaction(() async {
      await _insightMember(session, org);
      final actor = await _farmActor(
        session,
        org,
        'plot.update',
        'plot.read',
        kind: 'plot',
        resource: plot,
      );
      final now = LocalAgriculturalServices._utc(DateTime.now());
      if (serialized == null) {
        if (revision == null) throw const FarmConflict();
        await _db.customStatement(plotBoundaryDelete, [org, plot, revision]);
      } else if (revision == null) {
        await _db.customStatement(plotBoundaryInsert, [
          org,
          plot,
          serialized,
          now,
        ]);
      } else {
        await _db.customStatement(plotBoundaryUpdate, [
          serialized,
          now,
          org,
          plot,
          revision,
        ]);
      }
      await _farmChanged(session);
      await _db.customStatement(farmAudit, [
        newId(),
        org,
        actor,
        serialized == null
            ? 'local.plot.boundary_removed'
            : 'local.plot.boundary_saved',
        plot,
        now,
      ]);
      _check(session);
    });
    _check(session);
  });
}
