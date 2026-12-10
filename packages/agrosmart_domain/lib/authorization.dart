/// Policy primitive: grants must come from a trusted repository, never a form.
/// Does not authenticate, load roles or verify resource assignments itself.
class AccessContext {
  final String organizationId;
  final bool active;
  final DateTime expiresAt;
  final Set<String> permissions;
  AccessContext({required this.organizationId, required this.active,
    required this.expiresAt, required Set<String> permissions})
      : permissions = Set.unmodifiable(permissions);
}

bool canAccess({required AccessContext? context, required String resourceOrganizationId,
    required String permission, required DateTime now, required bool resourceAssigned,
    required bool online, required bool requiresOnline}) {
  return context != null && context.active && resourceAssigned &&
      context.organizationId == resourceOrganizationId && now.isBefore(context.expiresAt) &&
      (!requiresOnline || online) && context.permissions.contains(permission);
}
