import '../enums/input_unit.dart';
import '../enums/sync_status.dart';

/// Uso de insumo; asociación N:M. Foreign keys refer to the related model ID.
class ActivityInput {
  final String id;
  final String organizationId;
  // References AgriculturalActivity.id.
  final String activityId;
  // References AgriculturalInput.id.
  final String inputId;
  int quantityMilli;
  final InputUnit unitOfMeasure;
  // UTC timestamp; update together with revision and sync status.
  final DateTime createdAt;
  DateTime updatedAt;
  SyncStatus syncStatus;
  int localRevision;
  int serverVersion;
  bool isDeleted;

  ActivityInput({
    required this.id,
    required this.organizationId,
    required this.activityId,
    required this.inputId,
    required this.quantityMilli,
    required this.unitOfMeasure,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.pending,
    this.localRevision = 1,
    this.serverVersion = 0,
    this.isDeleted = false,
  });
}
