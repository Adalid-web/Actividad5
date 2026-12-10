import '../enums/input_unit.dart';
import '../enums/sync_status.dart';

/// Catálogo de insumos. Foreign keys refer to the related model ID.
class AgriculturalInput {
  final String id;
  final String organizationId;
  String name;
  String category;
  InputUnit unitOfMeasure;
  // UTC timestamp; update together with revision and sync status.
  final DateTime createdAt;
  DateTime updatedAt;
  SyncStatus syncStatus;
  int localRevision;
  int serverVersion;
  bool isDeleted;

  AgriculturalInput({
    required this.id,
    required this.organizationId,
    required this.name,
    required this.category,
    required this.unitOfMeasure,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.pending,
    this.localRevision = 1,
    this.serverVersion = 0,
    this.isDeleted = false,
  });
}
