// Closed resource vocabulary. Never use caller strings as table or SQL names.
enum ResourceKind {
  producer('producer.read', 'producer'),
  plot('plot.read', 'plot'),
  cropBatch('crop.read', 'plot'),
  activity('activity.read', 'plot'),
  activityInput('activity.read', 'plot'),
  input('inventory.read', 'global'),
  inventoryMovement('inventory.read', 'global');

  final String permission, scope;
  const ResourceKind(this.permission, this.scope);
}

enum ResourceAssignmentRole {
  technician('AgriculturalTechnician'),
  worker('Worker'),
  viewer('Viewer');

  final String code;
  const ResourceAssignmentRole(this.code);
}

final class ResourceSummary {
  final String id, label;
  const ResourceSummary(this.id, this.label);
}

const resourceListSql =
    "SELECT r.id,r.label FROM resource_catalog_v4 r WHERE r.organization_id=? AND r.kind=? AND r.id>? AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions rp ON rp.role_code=mr.role_code AND rp.permission_code=r.permission_code WHERE m.organization_id=r.organization_id AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions base WHERE base.role_code=mr.role_code AND base.permission_code=CASE r.scope_kind WHEN 'producer' THEN 'producer.read' WHEN 'plot' THEN 'plot.read' ELSE '' END) AND EXISTS(SELECT 1 FROM resource_assignments s WHERE s.organization_id=m.organization_id AND s.member_id=m.id AND s.role_code=mr.role_code AND s.scope_kind=r.scope_kind AND s.resource_id=r.scope_id)))) ORDER BY r.id LIMIT 50";
const resourceDetailSql =
    "SELECT r.id,r.label FROM resource_catalog_v4 r WHERE r.organization_id=? AND r.kind=? AND r.id=? AND EXISTS(SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions rp ON rp.role_code=mr.role_code AND rp.permission_code=r.permission_code WHERE m.organization_id=r.organization_id AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions base WHERE base.role_code=mr.role_code AND base.permission_code=CASE r.scope_kind WHEN 'producer' THEN 'producer.read' WHEN 'plot' THEN 'plot.read' ELSE '' END) AND EXISTS(SELECT 1 FROM resource_assignments s WHERE s.organization_id=m.organization_id AND s.member_id=m.id AND s.role_code=mr.role_code AND s.scope_kind=r.scope_kind AND s.resource_id=r.scope_id))))";
const resourceCapabilitySql =
    "SELECT 1 AS allowed FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions rp ON rp.role_code=mr.role_code WHERE m.organization_id=? AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND rp.permission_code=? AND (mr.role_code IN ('Owner','Administrator') OR (mr.role_code IN ('AgriculturalTechnician','Worker','Viewer') AND EXISTS(SELECT 1 FROM role_permissions base WHERE base.role_code=mr.role_code AND base.permission_code=CASE ? WHEN 'producer' THEN 'producer.read' WHEN 'plot' THEN 'plot.read' ELSE '' END))) LIMIT 1";
const resourceManagerSql =
    "SELECT m.id FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions rp ON rp.role_code=mr.role_code WHERE m.organization_id=? AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND mr.role_code='Owner' AND rp.permission_code='role.assign' AND EXISTS(SELECT 1 FROM role_permissions own_read WHERE own_read.role_code=mr.role_code AND own_read.permission_code='member.read') AND EXISTS(SELECT 1 FROM role_permissions own WHERE own.role_code=mr.role_code AND own.permission_code=?)";
const resourceTargetSql =
    "SELECT m.id FROM organization_members m JOIN users u ON u.id=m.user_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id JOIN role_permissions rp ON rp.role_code=mr.role_code WHERE m.organization_id=? AND m.id=? AND u.id<>? AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND mr.role_code=? AND rp.permission_code=? AND NOT EXISTS(SELECT 1 FROM member_roles own WHERE own.organization_id=m.organization_id AND own.member_id=m.id AND own.role_code='Owner')";
const resourceAssignSql =
    "INSERT INTO resource_assignments(organization_id,member_id,role_code,scope_kind,resource_id,producer_id,plot_id) VALUES(?,?,?,?,?,?,?)";
const resourceRevokeSql =
    "DELETE FROM resource_assignments WHERE organization_id=? AND member_id=? AND role_code=? AND scope_kind=? AND resource_id=?";
const resourceAssignmentExistsSql =
    "SELECT resource_id FROM resource_assignments WHERE organization_id=? AND member_id=? AND role_code=? AND scope_kind=? AND resource_id=?";
const resourceActiveSql =
    "SELECT id FROM resource_catalog_v4 WHERE organization_id=? AND kind=? AND id=?";

// Membership administration is a closed vocabulary; ownership is not delegated.
enum ManagedRole {
  administrator('Administrator'),
  technician('AgriculturalTechnician'),
  worker('Worker'),
  viewer('Viewer');

  final String code;
  const ManagedRole(this.code);
}

final class ManagedMember {
  final String id, name;
  final String role;
  final bool active;
  const ManagedMember(this.id, this.name, this.role, this.active);
}

final class AssignmentState {
  final String id, label;
  final bool assigned;
  const AssignmentState(this.id, this.label, this.assigned);
}

const memberManagerSql =
    "SELECT m.id FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=? AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active' AND mr.role_code='Owner' AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code='member.read') AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code='role.assign') AND EXISTS(SELECT 1 FROM role_permissions p WHERE p.role_code=mr.role_code AND p.permission_code=?)";
const managedMembersSql =
    "SELECT m.id,u.display_name,m.status,CASE WHEN count(mr.role_code)=1 THEN min(mr.role_code) ELSE 'Multiple' END AS role_code FROM organization_members m JOIN users u ON u.id=m.user_id LEFT JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id WHERE m.organization_id=? AND m.id>? AND u.id<>? AND u.identity_kind='local' AND u.disabled=0 AND NOT EXISTS(SELECT 1 FROM member_roles x WHERE x.organization_id=m.organization_id AND x.member_id=m.id AND x.role_code='Owner') GROUP BY m.id,u.display_name,m.status ORDER BY m.id LIMIT 50";
const managedTargetSql =
    "SELECT m.id,m.status FROM organization_members m JOIN users u ON u.id=m.user_id WHERE m.organization_id=? AND m.id=? AND u.id<>? AND u.disabled=0 AND u.identity_kind='local' AND NOT EXISTS(SELECT 1 FROM member_roles x WHERE x.organization_id=m.organization_id AND x.member_id=m.id AND x.role_code='Owner')";
const assignmentStatesSql =
    "SELECT r.id,r.label,EXISTS(SELECT 1 FROM resource_assignments s WHERE s.organization_id=r.organization_id AND s.member_id=? AND s.role_code=? AND s.scope_kind=r.kind AND s.resource_id=r.id) AS assigned FROM resource_catalog_v4 r WHERE r.organization_id=? AND r.kind=? AND r.id>? ORDER BY r.id LIMIT 50";
