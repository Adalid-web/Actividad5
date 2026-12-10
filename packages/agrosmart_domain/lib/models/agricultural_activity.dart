import '../enums/activity_type.dart';
import '../enums/sync_status.dart';

/// Labor sobre un lote. Foreign keys refer to the related model ID.
class AgriculturalActivity {
  final String id;
  final String organizationId;
  // References CropBatch.id.
  final String cropBatchId;
  ActivityType activityType;
  String? description;
  DateTime performedAt;
  // UTC timestamp; update together with revision and sync status.
  final DateTime createdAt;
  DateTime updatedAt;
  SyncStatus syncStatus;
  int localRevision;
  int serverVersion;
  bool isDeleted;

  AgriculturalActivity({
    required this.id,
    required this.organizationId,
    required this.cropBatchId,
    required this.activityType,
    this.description,
    required this.performedAt,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.pending,
    this.localRevision = 1,
    this.serverVersion = 0,
    this.isDeleted = false,
  });
}
