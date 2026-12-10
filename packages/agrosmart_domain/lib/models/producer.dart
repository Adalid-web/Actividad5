import '../enums/sync_status.dart';

/// Productor agrícola. Foreign keys refer to the related model ID.
class Producer {
  final String id;
  final String organizationId;
  String fullName;
  String? phone;
  String community;
  // UTC timestamp; update together with revision and sync status.
  final DateTime createdAt;
  DateTime updatedAt;
  SyncStatus syncStatus;
  int localRevision;
  int serverVersion;
  bool isDeleted;

  Producer({
    required this.id,
    required this.organizationId,
    required this.fullName,
    this.phone,
    required this.community,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.pending,
    this.localRevision = 1,
    this.serverVersion = 0,
    this.isDeleted = false,
  });
}
