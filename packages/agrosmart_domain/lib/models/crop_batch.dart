import '../enums/crop_status.dart';
import '../enums/sync_status.dart';

/// Lote de cultivo. Foreign keys refer to the related model ID.
class CropBatch {
  final String id;
  final String organizationId;
  // References Plot.id.
  final String plotId;
  String cropName;
  String? variety;
  String plantingDate;
  String? estimatedHarvestDate;
  CropStatus status;
  // UTC timestamp; update together with revision and sync status.
  final DateTime createdAt;
  DateTime updatedAt;
  SyncStatus syncStatus;
  int localRevision;
  int serverVersion;
  bool isDeleted;

  CropBatch({
    required this.id,
    required this.organizationId,
    required this.plotId,
    required this.cropName,
    this.variety,
    required this.plantingDate,
    this.estimatedHarvestDate,
    this.status = CropStatus.planned,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.pending,
    this.localRevision = 1,
    this.serverVersion = 0,
    this.isDeleted = false,
  });
}
