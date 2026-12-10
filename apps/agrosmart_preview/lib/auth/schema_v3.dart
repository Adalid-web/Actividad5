// Identity database only. The original synthetic probe remains v1.
const schemaV3 = <String>[
  "CREATE INDEX idx_members_user_scope ON organization_members(user_id,status,organization_id)",
  "CREATE TRIGGER audit_events_no_update BEFORE UPDATE ON audit_events BEGIN SELECT RAISE(ABORT,'Audit events are append-only'); END",
  "CREATE TRIGGER audit_events_no_delete BEFORE DELETE ON audit_events BEGIN SELECT RAISE(ABORT,'Audit events are append-only'); END",
  "CREATE TRIGGER audit_events_no_replace BEFORE INSERT ON audit_events WHEN EXISTS(SELECT 1 FROM audit_events WHERE id=NEW.id) BEGIN SELECT RAISE(ABORT,'Audit events are append-only'); END",
];
