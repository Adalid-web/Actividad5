// Identity database only; byte-equivalent statements to migration 004.
const schemaV4 = <String>[
  '''CREATE TABLE resource_assignments (
  organization_id TEXT NOT NULL,
  member_id TEXT NOT NULL,
  role_code TEXT NOT NULL CHECK(role_code IN ('AgriculturalTechnician','Worker','Viewer')),
  scope_kind TEXT NOT NULL CHECK(scope_kind IN ('producer','plot')),
  resource_id TEXT NOT NULL CHECK(length(resource_id)=36),
  producer_id TEXT,
  plot_id TEXT,
  PRIMARY KEY(organization_id,member_id,role_code,scope_kind,resource_id),
  FOREIGN KEY(organization_id,member_id,role_code) REFERENCES member_roles(organization_id,member_id,role_code) ON DELETE CASCADE,
  FOREIGN KEY(organization_id,producer_id) REFERENCES producers(organization_id,id) ON DELETE CASCADE,
  FOREIGN KEY(organization_id,plot_id) REFERENCES plots(organization_id,id) ON DELETE CASCADE,
  CHECK((scope_kind='producer' AND producer_id IS NOT NULL AND producer_id=resource_id AND plot_id IS NULL) OR
        (scope_kind='plot' AND plot_id IS NOT NULL AND plot_id=resource_id AND producer_id IS NULL))
) STRICT''',
  '''CREATE TABLE resource_assignment_audit (
  event_id TEXT PRIMARY KEY NOT NULL REFERENCES audit_events(id) ON DELETE RESTRICT,
  organization_id TEXT NOT NULL,
  target_member_id TEXT NOT NULL,
  role_code TEXT NOT NULL CHECK(role_code IN ('AgriculturalTechnician','Worker','Viewer')),
  scope_kind TEXT NOT NULL CHECK(scope_kind IN ('producer','plot')),
  FOREIGN KEY(organization_id,target_member_id) REFERENCES organization_members(organization_id,id) ON DELETE RESTRICT
) STRICT''',
  '''CREATE INDEX idx_resource_assignments_producer ON resource_assignments(organization_id,producer_id)''',
  '''CREATE INDEX idx_resource_assignments_plot ON resource_assignments(organization_id,plot_id)''',
  '''CREATE TRIGGER resource_assignments_no_update BEFORE UPDATE ON resource_assignments BEGIN SELECT RAISE(ABORT,'Use revoke and grant'); END''',
  '''CREATE TRIGGER resource_assignment_audit_no_update BEFORE UPDATE ON resource_assignment_audit BEGIN SELECT RAISE(ABORT,'Assignment audit immutable'); END''',
  '''CREATE TRIGGER resource_assignment_audit_no_delete BEFORE DELETE ON resource_assignment_audit BEGIN SELECT RAISE(ABORT,'Assignment audit immutable'); END''',
  '''CREATE TRIGGER resource_assignment_audit_no_replace BEFORE INSERT ON resource_assignment_audit WHEN EXISTS(SELECT 1 FROM resource_assignment_audit WHERE event_id=NEW.event_id) BEGIN SELECT RAISE(ABORT,'Assignment audit immutable'); END''',
  '''CREATE TRIGGER resource_assignment_audit_org BEFORE INSERT ON resource_assignment_audit WHEN NOT EXISTS(SELECT 1 FROM audit_events WHERE id=NEW.event_id AND organization_id=NEW.organization_id) BEGIN SELECT RAISE(ABORT,'Assignment audit scope mismatch'); END''',
  '''CREATE TRIGGER resource_assignment_member_revoke AFTER UPDATE OF status ON organization_members WHEN NEW.status='revoked' BEGIN DELETE FROM resource_assignments WHERE organization_id=NEW.organization_id AND member_id=NEW.id; END''',
  '''CREATE TRIGGER resource_assignment_user_disable AFTER UPDATE OF disabled ON users WHEN NEW.disabled=1 BEGIN DELETE FROM resource_assignments WHERE member_id IN (SELECT id FROM organization_members WHERE user_id=NEW.id); END''',
  '''CREATE TRIGGER resource_assignment_producer_archive AFTER UPDATE OF is_deleted ON producers WHEN NEW.is_deleted=1 BEGIN DELETE FROM resource_assignments WHERE organization_id=NEW.organization_id AND (producer_id=NEW.id OR plot_id IN (SELECT id FROM plots WHERE organization_id=NEW.organization_id AND producer_id=NEW.id)); END''',
  '''CREATE TRIGGER resource_assignment_plot_archive AFTER UPDATE OF is_deleted,producer_id ON plots WHEN NEW.is_deleted=1 OR NEW.producer_id<>OLD.producer_id BEGIN DELETE FROM resource_assignments WHERE organization_id=NEW.organization_id AND plot_id=NEW.id; END''',
  '''CREATE TRIGGER resource_assignment_permission_revoke AFTER DELETE ON role_permissions WHEN OLD.permission_code IN ('producer.read','plot.read') BEGIN DELETE FROM resource_assignments WHERE role_code=OLD.role_code AND scope_kind=CASE OLD.permission_code WHEN 'producer.read' THEN 'producer' ELSE 'plot' END; END''',
  '''CREATE VIEW resource_catalog_v4 AS
SELECT p.organization_id,p.id,'producer' AS kind,p.full_name AS label,'producer.read' AS permission_code,'producer' AS scope_kind,p.id AS scope_id FROM producers p WHERE p.is_deleted=0
UNION ALL SELECT q.organization_id,q.id,'plot',q.name,'plot.read','plot',q.id FROM plots q JOIN producers p ON p.organization_id=q.organization_id AND p.id=q.producer_id WHERE q.is_deleted=0 AND p.is_deleted=0
UNION ALL SELECT c.organization_id,c.id,'cropBatch',c.crop_name,'crop.read','plot',q.id FROM crop_batches c JOIN plots q ON q.organization_id=c.organization_id AND q.id=c.plot_id JOIN producers p ON p.organization_id=q.organization_id AND p.id=q.producer_id WHERE c.is_deleted=0 AND c.status<>'archived' AND q.is_deleted=0 AND p.is_deleted=0
UNION ALL SELECT a.organization_id,a.id,'activity',a.activity_type,'activity.read','plot',q.id FROM agricultural_activities a JOIN crop_batches c ON c.organization_id=a.organization_id AND c.id=a.crop_batch_id JOIN plots q ON q.organization_id=c.organization_id AND q.id=c.plot_id JOIN producers p ON p.organization_id=q.organization_id AND p.id=q.producer_id WHERE a.is_deleted=0 AND c.is_deleted=0 AND c.status<>'archived' AND q.is_deleted=0 AND p.is_deleted=0
UNION ALL SELECT ai.organization_id,ai.id,'activityInput','Insumo utilizado','activity.read','plot',q.id FROM activity_inputs ai JOIN agricultural_activities a ON a.organization_id=ai.organization_id AND a.id=ai.activity_id JOIN crop_batches c ON c.organization_id=a.organization_id AND c.id=a.crop_batch_id JOIN plots q ON q.organization_id=c.organization_id AND q.id=c.plot_id JOIN producers p ON p.organization_id=q.organization_id AND p.id=q.producer_id JOIN agricultural_inputs i ON i.organization_id=ai.organization_id AND i.id=ai.input_id WHERE ai.is_deleted=0 AND a.is_deleted=0 AND c.is_deleted=0 AND c.status<>'archived' AND q.is_deleted=0 AND p.is_deleted=0 AND i.is_deleted=0
UNION ALL SELECT i.organization_id,i.id,'input',i.name,'inventory.read','global',i.id FROM agricultural_inputs i WHERE i.is_deleted=0
UNION ALL SELECT m.organization_id,m.id,'inventoryMovement',m.kind,'inventory.read','global',m.id FROM inventory_movements m JOIN agricultural_inputs i ON i.organization_id=m.organization_id AND i.id=m.input_id WHERE i.is_deleted=0''',
  '''CREATE TRIGGER resource_assignment_valid BEFORE INSERT ON resource_assignments WHEN NOT EXISTS(
 SELECT 1 FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id
 JOIN member_roles mr ON mr.organization_id=m.organization_id AND mr.member_id=m.id
 JOIN role_permissions rp ON rp.role_code=mr.role_code
 JOIN resource_catalog_v4 r ON r.organization_id=m.organization_id AND r.kind=NEW.scope_kind AND r.id=NEW.resource_id AND rp.permission_code=r.permission_code
 WHERE m.organization_id=NEW.organization_id AND m.id=NEW.member_id AND mr.role_code=NEW.role_code AND m.status='active' AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local'
) BEGIN SELECT RAISE(ABORT,'Invalid resource assignment'); END''',
];
