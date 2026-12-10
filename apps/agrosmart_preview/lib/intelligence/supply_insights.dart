/// Descriptive projections of recorded consumption, never recommended purchases.
final class SupplyProjection {
  final String name, unit;
  final int stock, active, low, high, recent, priorActive;
  final double median, priorMedian;
  final int priorHigh;
  final bool eligible;
  const SupplyProjection({
    required this.name,
    required this.unit,
    required this.stock,
    required this.active,
    required this.low,
    required this.high,
    required this.median,
    required this.recent,
    required this.priorActive,
    required this.priorMedian,
    required this.priorHigh,
    required this.eligible,
  });
  double? get expected14Days => eligible ? median * 2 / 1000 : null;
  double? get observedLow14Days => eligible ? low * 2 / 1000 : null;
  double? get observedHigh14Days => eligible ? high * 2 / 1000 : null;
  bool get projectedShortfall => eligible && median > 0 && stock < median * 2;
  bool get unusualConsumption =>
      eligible &&
      priorActive >= 4 &&
      priorMedian > 0 &&
      recent > priorHigh &&
      recent > 2 * priorMedian;
}

final class ActivityReviewFlag {
  final String crop, type, date;
  final int count;
  const ActivityReviewFlag(this.crop, this.type, this.date, this.count);
}
