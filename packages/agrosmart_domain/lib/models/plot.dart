import '../enums/sync_status.dart';

/// Parcela agrícola. Foreign keys refer to the related model ID.
class Plot {
  final String id;
  final String organizationId;
  // References Producer.id.
  final String producerId;
  String name;
  String location;
  double areaHectares;
  // UTC timestamp; update together with revision and sync status.
  final DateTime createdAt;
  DateTime updatedAt;
  SyncStatus syncStatus;
  int localRevision;
  int serverVersion;
  bool isDeleted;

  Plot({
    required this.id,
    required this.organizationId,
    required this.producerId,
    required this.name,
    required this.location,
    required this.areaHectares,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.pending,
    this.localRevision = 1,
    this.serverVersion = 0,
    this.isDeleted = false,
  });
}
