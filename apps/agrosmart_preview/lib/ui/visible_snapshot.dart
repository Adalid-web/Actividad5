import 'package:flutter/foundation.dart' show listEquals, setEquals;
import '../auth/local_auth.dart';
import '../auth/resource_access.dart';

bool sameWorkspaces(List<LocalWorkspace> a, List<LocalWorkspace> b) =>
    listEquals(
      a.map((v) => (v.id, v.name)).toList(),
      b.map((v) => (v.id, v.name)).toList(),
    );

bool sameResources(List<ResourceSummary> a, List<ResourceSummary> b) =>
    listEquals(
      a.map((v) => (v.id, v.label)).toList(),
      b.map((v) => (v.id, v.label)).toList(),
    );

bool sameWorkspaceAccess(WorkspaceAccess? a, WorkspaceAccess b) {
  if (a == null ||
      a.name != b.name ||
      a.producerCount != b.producerCount ||
      a.canManageMembers != b.canManageMembers ||
      a.canCreateMember != b.canCreateMember ||
      a.canRevokeMember != b.canRevokeMember ||
      a.canPortableArchive != b.canPortableArchive ||
      a.auditHasOlder != b.auditHasOlder ||
      a.farmVisibilityStamp != b.farmVisibilityStamp ||
      !setEquals(a.roles, b.roles) ||
      !setEquals(a.permissions, b.permissions) ||
      !setEquals(a.resourceKinds, b.resourceKinds)) {
    return false;
  }
  return listEquals(
        a.members?.map((m) => (m.name, m.role, m.status)).toList(),
        b.members?.map((m) => (m.name, m.role, m.status)).toList(),
      ) &&
      listEquals(
        a.events
            ?.map(
              (e) => (
                e.code,
                e.occurredAt,
                e.sequence,
                e.legacy,
                e.associatedName,
                e.targetName,
                e.targetRole,
                e.targetScope,
              ),
            )
            .toList(),
        b.events
            ?.map(
              (e) => (
                e.code,
                e.occurredAt,
                e.sequence,
                e.legacy,
                e.associatedName,
                e.targetName,
                e.targetRole,
                e.targetScope,
              ),
            )
            .toList(),
      );
}
