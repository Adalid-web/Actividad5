final class PlotMapPoint {
  final String id, label;
  final double? latitude, longitude;
  final int? revision;
  const PlotMapPoint(
    this.id,
    this.label,
    this.latitude,
    this.longitude,
    this.revision,
  );
  bool get located => latitude != null && longitude != null;
}
