import 'package:agrosmart_domain/agrosmart_domain.dart';

List<({String name, bool passed})> validateDomain() {
  final results = <({String name, bool passed})>[];
  void check(bool value, String name) =>
      results.add((name: name, passed: value));
  final now = DateTime.utc(2026, 12, 3);
  final producer = Producer(
    id: 'p',
    organizationId: 'org',
    fullName: 'Demo',
    community: 'Demo',
    createdAt: now,
    updatedAt: now,
  );
  final plot = Plot(
    id: 'q',
    organizationId: 'org',
    producerId: producer.id,
    name: 'Demo',
    location: 'Demo',
    areaHectares: 1,
    createdAt: now,
    updatedAt: now,
  );
  final batch = CropBatch(
    id: 'b',
    organizationId: 'org',
    plotId: plot.id,
    cropName: 'Uva',
    plantingDate: '2026-12-03',
    createdAt: now,
    updatedAt: now,
  );
  final activity = AgriculturalActivity(
    id: 'a',
    organizationId: 'org',
    cropBatchId: batch.id,
    activityType: ActivityType.other,
    performedAt: now,
    createdAt: now,
    updatedAt: now,
  );
  final input = AgriculturalInput(
    id: 'i',
    organizationId: 'org',
    name: 'Demo',
    category: 'Demo',
    unitOfMeasure: InputUnit.kg,
    createdAt: now,
    updatedAt: now,
  );
  final usage = ActivityInput(
    id: 'u',
    organizationId: 'org',
    activityId: activity.id,
    inputId: input.id,
    quantityMilli: 1500,
    unitOfMeasure: InputUnit.kg,
    createdAt: now,
    updatedAt: now,
  );
  check(
    usage.activityId == activity.id &&
        usage.inputId == input.id &&
        batch.plotId == plot.id &&
        plot.producerId == producer.id,
    'model relations',
  );
  check(
    producer.syncStatus == SyncStatus.pending && usage.quantityMilli == 1500,
    'defaults',
  );
  final context = AccessContext(
    organizationId: 'org',
    active: true,
    expiresAt: now.add(Duration(hours: 1)),
    permissions: {'producer.read'},
  );
  bool access(
    AccessContext? ctx,
    String org,
    String permission, {
    bool online = false,
    bool requiresOnline = false,
    bool assigned = true,
    DateTime? time,
  }) => canAccess(
    context: ctx,
    resourceOrganizationId: org,
    permission: permission,
    now: time ?? now,
    resourceAssigned: assigned,
    online: online,
    requiresOnline: requiresOnline,
  );
  check(access(context, 'org', 'producer.read'), 'authorized');
  check(!access(null, 'org', 'producer.read'), 'anonymous denied');
  check(
    !access(context, 'other', 'producer.read'),
    'other organization denied',
  );
  check(
    !access(context, 'org', 'producer.create'),
    'missing permission denied',
  );
  check(
    !access(context, 'org', 'producer.read', assigned: false),
    'unassigned denied',
  );
  check(
    !access(context, 'org', 'producer.read', time: now.add(Duration(hours: 1))),
    'expired denied',
  );
  check(
    !access(context, 'org', 'producer.read', requiresOnline: true),
    'offline privileged denied',
  );
  return results;
}
