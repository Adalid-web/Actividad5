part of 'local_auth.dart';

extension AdvancedFarmInsights on LocalAuth {
  Future<SupplyProjection> supplyProjection(String org, String input) =>
      _exclusive(() async {
        final session = _require();
        if (!LocalAuth._resourceId(input)) throw const AuthDenied();
        final now = DateTime.now().toUtc();
        final end = DateTime.utc(
          now.year,
          now.month,
          now.day,
        ).toIso8601String();
        final result = await _db.transaction(() async {
          await _insightMember(session, org);
          final rows = await _select(advancedSupplyProjection, [
            org,
            session.userId,
            input,
            end,
          ]);
          _check(session);
          if (rows.length != 1) throw const AuthDenied();
          final r = rows.single;
          return SupplyProjection(
            name: r.read<String>('name'),
            unit: r.read<String>('unit_of_measure'),
            stock: r.read<int>('stock'),
            active: r.read<int>('active'),
            low: r.read<int>('low'),
            high: r.read<int>('high'),
            median: r.read<double>('median'),
            recent: r.read<int>('recent'),
            priorActive: r.read<int>('prior_active'),
            priorMedian: r.read<int>('prior_median').toDouble(),
            priorHigh: r.read<int>('prior_high'),
            eligible: r.read<int>('eligible') == 1,
          );
        });
        _check(session);
        return result;
      });
  Future<List<ActivityReviewFlag>> activityReviewFlags(String org) =>
      _exclusive(() async {
        final session = _require(), now = DateTime.now().toUtc();
        final result = await _db.transaction(() async {
          await _insightMember(session, org);
          final rows = await _select(advancedDuplicateActivities, [
            org,
            session.userId,
            now.subtract(const Duration(days: 30)).toIso8601String(),
            now.toIso8601String(),
          ]);
          _check(session);
          return List<ActivityReviewFlag>.unmodifiable(
            rows.map(
              (r) => ActivityReviewFlag(
                r.read<String>('crop_name'),
                r.read<String>('activity_type'),
                r.read<String>('performed_at'),
                r.read<int>('n'),
              ),
            ),
          );
        });
        _check(session);
        return result;
      });
  Future<List<String>> farmUpcomingHarvestAlerts(
    String org,
  ) => _exclusive(() async {
    final session = _require(), now = DateTime.now();
    String day(DateTime d) => d.toIso8601String().substring(0, 10);
    final result = await _db.transaction(() async {
      await _insightMember(session, org);
      final rows = await _select(advancedUpcomingHarvest, [
        org,
        session.userId,
        'crop.read',
        day(now),
        day(now.add(const Duration(days: 7))),
      ]);
      _check(session);
      return List<String>.unmodifiable(
        rows.map(
          (r) =>
              'Cosecha prevista: ${r.read<String>('crop_name')} · ${r.read<String>('estimated_harvest_date')}',
        ),
      );
    });
    _check(session);
    return result;
  });
}
