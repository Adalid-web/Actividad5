/// Statistical summaries of recorded harvests, not a trained agronomic model.
final class HarvestEstimate {
  final int samples;
  final double? medianKg, minKg, maxKg;
  const HarvestEstimate(this.samples, this.medianKg, this.minKg, this.maxKg);
  factory HarvestEstimate.fromMilli(Iterable<int> measurements) {
    final values = measurements.toList()..sort();
    if (values.length > 20 ||
        values.any((v) => v <= 0 || v > 9007199254740991)) {
      throw const FormatException('Invalid harvest history');
    }
    final n = values.length;
    if (n < 3) return HarvestEstimate(n, null, null, null);
    final median = n.isOdd
        ? values[n ~/ 2] / 1000
        : (values[n ~/ 2 - 1] / 2000 + values[n ~/ 2] / 2000);
    return HarvestEstimate(n, median, values.first / 1000, values.last / 1000);
  }
}

final class FarmForecastDay {
  final String day;
  final double? minC, maxC, rainMm;
  const FarmForecastDay(this.day, this.minC, this.maxC, this.rainMm);
  List<String> screening() {
    // Transparent review thresholds; not a crop-specific warning or recommendation.
    return [
      if (minC != null && minC! <= 0) 'Posible helada',
      if (maxC != null && maxC! >= 35) 'Calor elevado',
      if (rainMm != null && rainMm! >= 20) 'Lluvia relevante',
    ];
  }
}

final class FarmForecast {
  final DateTime retrievedAt;
  final List<FarmForecastDay> days;
  final String source;
  FarmForecast._(this.retrievedAt, this.days, this.source);
  static double? _num(Object? v, double lo, double hi) {
    if (v == null) return null;
    if (v is! num || !v.isFinite || v < lo || v > hi) {
      throw const FormatException('Forecast range');
    }
    return v.toDouble();
  }

  factory FarmForecast.parse(Object? value, {DateTime? now}) {
    final clock = (now ?? DateTime.now()).toUtc();
    if (value is! Map ||
        value.length != 3 ||
        value['source'] != 'Open-Meteo' ||
        value['retrievedAt'] is! String ||
        value['days'] is! List) {
      throw const FormatException('Forecast contract');
    }
    final date = DateTime.tryParse(value['retrievedAt'] as String);
    if (date == null ||
        !date.isUtc ||
        date.isAfter(clock.add(const Duration(minutes: 2)))) {
      throw const FormatException('Forecast time');
    }
    final raw = value['days'] as List;
    if (raw.isEmpty || raw.length > 7) {
      throw const FormatException('Forecast days');
    }
    final days = <FarmForecastDay>[];
    String? previous;
    for (final item in raw) {
      if (item is! Map ||
          item.length != 4 ||
          item['day'] is! String ||
          !item.containsKey('minC') ||
          !item.containsKey('maxC') ||
          !item.containsKey('rainMm')) {
        throw const FormatException('Forecast day');
      }
      final day = item['day'] as String,
          d = DateTime.tryParse('${item['day']}T00:00:00Z');
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day) ||
          d == null ||
          !d.toIso8601String().startsWith('${day}T') ||
          (previous != null && day.compareTo(previous) <= 0)) {
        throw const FormatException('Forecast day order');
      }
      final min = _num(item['minC'], -100, 100),
          max = _num(item['maxC'], -100, 100),
          rain = _num(item['rainMm'], 0, 3000);
      if (min != null && max != null && min > max) {
        throw const FormatException('Forecast temperature order');
      }
      days.add(FarmForecastDay(day, min, max, rain));
      previous = day;
    }
    return FarmForecast._(date.toUtc(), List.unmodifiable(days), 'Open-Meteo');
  }
  bool fresh(DateTime now) =>
      !retrievedAt.isAfter(now.toUtc().add(const Duration(minutes: 2))) &&
      now.toUtc().difference(retrievedAt) <= const Duration(hours: 24);
  Map<String, Object?> toJson() => {
    'retrievedAt': retrievedAt.toIso8601String(),
    'source': source,
    'days': [
      for (final d in days)
        {'day': d.day, 'minC': d.minC, 'maxC': d.maxC, 'rainMm': d.rainMm},
    ],
  };
}

final class SavedFarmForecast {
  final String latitude, longitude;
  final FarmForecast forecast;
  const SavedFarmForecast(this.latitude, this.longitude, this.forecast);
}

final class SavedAssistantQuery {
  final String id, question, createdAt;
  const SavedAssistantQuery(this.id, this.question, this.createdAt);
}
