import 'dart:math' as math;

final class GeoVertex {
  final double lat, lon;
  const GeoVertex(this.lat, this.lon);
  List<double> toJson() => [lat, lon];
}

final class PlotBoundary {
  final List<GeoVertex> vertices;
  final int? revision;
  final double areaHa;
  PlotBoundary._(this.vertices, this.revision, this.areaHa);
  factory PlotBoundary.parse(Object? value, {int? revision}) {
    if (value is! List || value.length < 3 || value.length > 100) {
      throw const FormatException('Vertices');
    }
    final points = <GeoVertex>[];
    for (final pair in value) {
      if (pair is! List ||
          pair.length != 2 ||
          pair[0] is! num ||
          pair[1] is! num) {
        throw const FormatException('Vertex');
      }
      final lat = (pair[0] as num).toDouble(),
          lon = (pair[1] as num).toDouble();
      if (!lat.isFinite || !lon.isFinite || lat.abs() > 85 || lon.abs() > 180) {
        throw const FormatException('Coordinates');
      }
      points.add(GeoVertex(lat, lon));
    }
    final lats = points.map((p) => p.lat).toList(),
        lons = points.map((p) => p.lon).toList();
    if (lats.reduce(math.max) - lats.reduce(math.min) > 1 ||
        lons.reduce(math.max) - lons.reduce(math.min) > 1) {
      throw const FormatException('Local plot extent');
    }
    final baseLat = lats.reduce((a, b) => a + b) / points.length,
        baseLon = lons.first;
    const r = 6371008.8, rad = math.pi / 180;
    final xy = points
        .map(
          (p) => (
            (p.lon - baseLon) * rad * r * math.cos(baseLat * rad),
            (p.lat - baseLat) * rad * r,
          ),
        )
        .toList();
    double cross((double, double) a, (double, double) b, (double, double) c) =>
        (b.$1 - a.$1) * (c.$2 - a.$2) - (b.$2 - a.$2) * (c.$1 - a.$1);
    bool on((double, double) a, (double, double) b, (double, double) c) =>
        c.$1 >= math.min(a.$1, b.$1) - .0001 &&
        c.$1 <= math.max(a.$1, b.$1) + .0001 &&
        c.$2 >= math.min(a.$2, b.$2) - .0001 &&
        c.$2 <= math.max(a.$2, b.$2) + .0001;
    bool intersects(
      (double, double) a,
      (double, double) b,
      (double, double) c,
      (double, double) d,
    ) {
      final x = cross(a, b, c),
          y = cross(a, b, d),
          z = cross(c, d, a),
          w = cross(c, d, b);
      return ((x > 0 && y < 0 || x < 0 && y > 0) &&
              (z > 0 && w < 0 || z < 0 && w > 0)) ||
          (x.abs() < .0001 && on(a, b, c)) ||
          (y.abs() < .0001 && on(a, b, d)) ||
          (z.abs() < .0001 && on(c, d, a)) ||
          (w.abs() < .0001 && on(c, d, b));
    }

    var twice = 0.0;
    final n = xy.length;
    for (var i = 0; i < n; i++) {
      final a = xy[i], b = xy[(i + 1) % n];
      if ((a.$1 - b.$1).abs() + (a.$2 - b.$2).abs() < .01) {
        throw const FormatException('Repeated vertex');
      }
      // Disallow collinear adjacent edges, including immediate backtracking.
      if (cross(xy[(i + n - 1) % n], a, b).abs() < .0001) {
        throw const FormatException('Collinear vertex');
      }
      twice += a.$1 * b.$2 - b.$1 * a.$2;
      for (var j = i + 1; j < n; j++) {
        if (j == i + 1 || i == 0 && j == n - 1) continue;
        if (intersects(a, b, xy[j], xy[(j + 1) % n])) {
          throw const FormatException('Self-intersecting polygon');
        }
      }
    }
    final area = twice.abs() / 20000;
    if (!area.isFinite || area < .0001 || area > 1000000) {
      throw const FormatException('Area');
    }
    return PlotBoundary._(List.unmodifiable(points), revision, area);
  }
  static PlotBoundary fromText(String text) {
    if (text.length > 10000) throw const FormatException();
    return PlotBoundary.parse(
      text.trim().split(RegExp(r'\r?\n')).map((line) {
        final a = line.trim().split(RegExp(r'\s+'));
        if (a.length != 2) throw const FormatException();
        return [double.parse(a[0]), double.parse(a[1])];
      }).toList(),
    );
  }

  String toText() => vertices.map((p) => '${p.lat} ${p.lon}').join('\n');
}
