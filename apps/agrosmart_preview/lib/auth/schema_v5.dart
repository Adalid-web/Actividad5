// Identity database only. Canonical migration 005.
const schemaV5 = <String>[
  '''CREATE TABLE audit_chain (
 organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
 seq INTEGER NOT NULL CHECK(seq>0),
 event_id TEXT NOT NULL UNIQUE REFERENCES audit_events(id) ON DELETE RESTRICT,
 origin TEXT NOT NULL CHECK(origin IN ('legacy','live')),
 prev_mac TEXT NOT NULL CHECK(length(prev_mac)=64 AND prev_mac NOT GLOB '*[^0-9a-f]*'),
 mac TEXT NOT NULL CHECK(length(mac)=64 AND mac NOT GLOB '*[^0-9a-f]*'),
 PRIMARY KEY(organization_id,seq)
) STRICT''',
  '''CREATE TABLE audit_heads (
 organization_id TEXT PRIMARY KEY NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
 seq INTEGER NOT NULL CHECK(seq>0),
 mac TEXT NOT NULL CHECK(length(mac)=64 AND mac NOT GLOB '*[^0-9a-f]*')
) STRICT''',
  '''CREATE TABLE audit_assignment_seals (
 event_id TEXT PRIMARY KEY NOT NULL REFERENCES resource_assignment_audit(event_id) ON DELETE RESTRICT,
 mac TEXT NOT NULL CHECK(length(mac)=64 AND mac NOT GLOB '*[^0-9a-f]*')
) STRICT''',
  '''WITH RECURSIVE ordered AS (
 SELECT *, row_number() OVER(PARTITION BY organization_id ORDER BY occurred_at,id) AS seq FROM audit_events
), chain(organization_id,seq,event_id,prev_mac,mac) AS (
 SELECT organization_id,seq,id,'0000000000000000000000000000000000000000000000000000000000000000',agro_audit_mac('event',organization_id,seq,id,member_id,event_code,resource_id,occurred_at,'legacy','0000000000000000000000000000000000000000000000000000000000000000') FROM ordered WHERE seq=1
 UNION ALL
 SELECT e.organization_id,e.seq,e.id,c.mac,agro_audit_mac('event',e.organization_id,e.seq,e.id,e.member_id,e.event_code,e.resource_id,e.occurred_at,'legacy',c.mac)
 FROM chain c JOIN ordered e ON e.organization_id=c.organization_id AND e.seq=c.seq+1
)
INSERT INTO audit_chain(organization_id,seq,event_id,origin,prev_mac,mac)
 SELECT organization_id,seq,event_id,'legacy',prev_mac,mac FROM chain''',
  '''INSERT INTO audit_heads(organization_id,seq,mac) SELECT c.organization_id,c.seq,c.mac FROM audit_chain c WHERE NOT EXISTS(SELECT 1 FROM audit_chain n WHERE n.organization_id=c.organization_id AND n.seq>c.seq)''',
  '''INSERT INTO audit_assignment_seals(event_id,mac) SELECT s.event_id,agro_audit_mac('assignment',s.organization_id,s.event_id,s.target_member_id,s.role_code,s.scope_kind,c.mac) FROM resource_assignment_audit s JOIN audit_chain c ON c.event_id=s.event_id''',
  '''CREATE TRIGGER audit_chain_no_update BEFORE UPDATE ON audit_chain BEGIN SELECT RAISE(ABORT,'Audit seal immutable'); END''',
  '''CREATE TRIGGER audit_chain_no_delete BEFORE DELETE ON audit_chain BEGIN SELECT RAISE(ABORT,'Audit seal immutable'); END''',
  '''CREATE TRIGGER audit_assignment_seals_no_update BEFORE UPDATE ON audit_assignment_seals BEGIN SELECT RAISE(ABORT,'Audit seal immutable'); END''',
  '''CREATE TRIGGER audit_assignment_seals_no_delete BEFORE DELETE ON audit_assignment_seals BEGIN SELECT RAISE(ABORT,'Audit seal immutable'); END''',
  '''CREATE TRIGGER audit_chain_no_replace BEFORE INSERT ON audit_chain WHEN EXISTS(SELECT 1 FROM audit_chain WHERE event_id=NEW.event_id OR (organization_id=NEW.organization_id AND seq=NEW.seq)) BEGIN SELECT RAISE(ABORT,'Audit seal immutable'); END''',
  '''CREATE TRIGGER audit_assignment_seals_no_replace BEFORE INSERT ON audit_assignment_seals WHEN EXISTS(SELECT 1 FROM audit_assignment_seals WHERE event_id=NEW.event_id) BEGIN SELECT RAISE(ABORT,'Audit seal immutable'); END''',
  '''CREATE TRIGGER audit_chain_valid BEFORE INSERT ON audit_chain WHEN NEW.origin<>'live' OR NEW.seq<>COALESCE((SELECT seq FROM audit_heads WHERE organization_id=NEW.organization_id),0)+1 OR NEW.prev_mac<>COALESCE((SELECT mac FROM audit_heads WHERE organization_id=NEW.organization_id),'0000000000000000000000000000000000000000000000000000000000000000') OR NOT EXISTS(SELECT 1 FROM audit_events e WHERE e.id=NEW.event_id AND e.organization_id=NEW.organization_id AND NEW.mac=agro_audit_mac('event',e.organization_id,NEW.seq,e.id,e.member_id,e.event_code,e.resource_id,e.occurred_at,NEW.origin,NEW.prev_mac)) BEGIN SELECT RAISE(ABORT,'Invalid audit seal'); END''',
  '''CREATE TRIGGER audit_heads_no_delete BEFORE DELETE ON audit_heads BEGIN SELECT RAISE(ABORT,'Audit head immutable'); END''',
  '''CREATE TRIGGER audit_heads_no_replace BEFORE INSERT ON audit_heads WHEN EXISTS(SELECT 1 FROM audit_heads WHERE organization_id=NEW.organization_id) BEGIN SELECT RAISE(ABORT,'Audit head immutable'); END''',
  '''CREATE TRIGGER audit_heads_valid_insert BEFORE INSERT ON audit_heads WHEN NEW.seq<>1 OR NOT EXISTS(SELECT 1 FROM audit_chain WHERE organization_id=NEW.organization_id AND seq=NEW.seq AND mac=NEW.mac) BEGIN SELECT RAISE(ABORT,'Invalid audit head'); END''',
  '''CREATE TRIGGER audit_heads_valid_update BEFORE UPDATE ON audit_heads WHEN NEW.organization_id<>OLD.organization_id OR NEW.seq<>OLD.seq+1 OR NOT EXISTS(SELECT 1 FROM audit_chain WHERE organization_id=NEW.organization_id AND seq=NEW.seq AND mac=NEW.mac AND prev_mac=OLD.mac) BEGIN SELECT RAISE(ABORT,'Invalid audit head'); END''',
  '''CREATE TRIGGER audit_chain_advance AFTER INSERT ON audit_chain BEGIN
 UPDATE audit_heads SET seq=NEW.seq,mac=NEW.mac WHERE organization_id=NEW.organization_id;
 INSERT INTO audit_heads(organization_id,seq,mac) SELECT NEW.organization_id,NEW.seq,NEW.mac WHERE NOT EXISTS(SELECT 1 FROM audit_heads WHERE organization_id=NEW.organization_id);
 END''',
  '''CREATE TRIGGER audit_events_seal AFTER INSERT ON audit_events BEGIN
 INSERT INTO audit_chain(organization_id,seq,event_id,origin,prev_mac,mac) VALUES(NEW.organization_id,COALESCE((SELECT seq FROM audit_heads WHERE organization_id=NEW.organization_id),0)+1,NEW.id,'live',COALESCE((SELECT mac FROM audit_heads WHERE organization_id=NEW.organization_id),'0000000000000000000000000000000000000000000000000000000000000000'),agro_audit_mac('event',NEW.organization_id,COALESCE((SELECT seq FROM audit_heads WHERE organization_id=NEW.organization_id),0)+1,NEW.id,NEW.member_id,NEW.event_code,NEW.resource_id,NEW.occurred_at,'live',COALESCE((SELECT mac FROM audit_heads WHERE organization_id=NEW.organization_id),'0000000000000000000000000000000000000000000000000000000000000000')));
 END''',
  '''CREATE TRIGGER audit_assignment_seals_valid BEFORE INSERT ON audit_assignment_seals WHEN NOT EXISTS(SELECT 1 FROM resource_assignment_audit s JOIN audit_chain c ON c.event_id=s.event_id WHERE s.event_id=NEW.event_id AND NEW.mac=agro_audit_mac('assignment',s.organization_id,s.event_id,s.target_member_id,s.role_code,s.scope_kind,c.mac)) BEGIN SELECT RAISE(ABORT,'Invalid assignment seal'); END''',
  '''CREATE TRIGGER audit_assignment_seal AFTER INSERT ON resource_assignment_audit BEGIN
 INSERT INTO audit_assignment_seals(event_id,mac) SELECT NEW.event_id,agro_audit_mac('assignment',NEW.organization_id,NEW.event_id,NEW.target_member_id,NEW.role_code,NEW.scope_kind,c.mac) FROM audit_chain c WHERE c.event_id=NEW.event_id;
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM audit_assignment_seals WHERE event_id=NEW.event_id) THEN RAISE(ABORT,'Missing assignment seal') END;
 END''',
  '''CREATE TRIGGER audit_assignment_removed AFTER DELETE ON resource_assignments BEGIN
 INSERT INTO audit_events(id,organization_id,member_id,event_code,resource_id,occurred_at)
 VALUES(lower(hex(randomblob(4))||'-'||hex(randomblob(2))||'-4'||substr(hex(randomblob(2)),2)||'-8'||substr(hex(randomblob(2)),2)||'-'||hex(randomblob(6))),OLD.organization_id,OLD.member_id,'local.resource.assignment_removed',OLD.resource_id,strftime('%Y-%m-%dT%H:%M:%fZ','now'));
 INSERT INTO resource_assignment_audit(event_id,organization_id,target_member_id,role_code,scope_kind)
 SELECT c.event_id,OLD.organization_id,OLD.member_id,OLD.role_code,OLD.scope_kind FROM audit_heads h JOIN audit_chain c ON c.organization_id=h.organization_id AND c.seq=h.seq WHERE h.organization_id=OLD.organization_id;
 END''',
];

const auditShapeSql =
    "SELECT count(*) AS n FROM sqlite_master WHERE name IN ('audit_chain','audit_heads','audit_assignment_seals','audit_chain_no_update','audit_chain_no_delete','audit_assignment_seals_no_update','audit_assignment_seals_no_delete','audit_chain_no_replace','audit_assignment_seals_no_replace','audit_chain_valid','audit_heads_no_delete','audit_heads_no_replace','audit_heads_valid_insert','audit_heads_valid_update','audit_chain_advance','audit_events_seal','audit_assignment_seals_valid','audit_assignment_seal','audit_assignment_removed')";
const auditShapeCount = 19;
const auditVerifySql = '''SELECT 1 AS invalid FROM (
SELECT e.organization_id FROM audit_events e LEFT JOIN audit_chain c ON c.event_id=e.id WHERE (c.event_id IS NULL OR c.organization_id<>e.organization_id)
UNION ALL
SELECT c.organization_id FROM audit_chain c LEFT JOIN audit_events e ON e.id=c.event_id LEFT JOIN audit_chain p ON p.organization_id=c.organization_id AND p.seq=c.seq-1 WHERE (e.id IS NULL OR e.organization_id<>c.organization_id OR (c.seq>1 AND p.seq IS NULL) OR c.prev_mac<>coalesce(p.mac,'0000000000000000000000000000000000000000000000000000000000000000') OR c.mac<>agro_audit_mac('event',e.organization_id,c.seq,e.id,e.member_id,e.event_code,e.resource_id,e.occurred_at,c.origin,c.prev_mac))
UNION ALL
SELECT c.organization_id FROM audit_chain c LEFT JOIN audit_heads h ON h.organization_id=c.organization_id WHERE h.organization_id IS NULL OR c.seq>h.seq
UNION ALL
SELECT h.organization_id FROM audit_heads h LEFT JOIN audit_chain c ON c.organization_id=h.organization_id AND c.seq=h.seq WHERE c.seq IS NULL OR c.mac<>h.mac
UNION ALL
SELECT s.organization_id FROM resource_assignment_audit s LEFT JOIN audit_assignment_seals a ON a.event_id=s.event_id LEFT JOIN audit_chain c ON c.event_id=s.event_id LEFT JOIN audit_events e ON e.id=s.event_id WHERE a.event_id IS NULL OR c.event_id IS NULL OR e.organization_id<>s.organization_id OR e.event_code NOT IN ('local.resource.assignment_granted','local.resource.assignment_revoked','local.resource.assignment_removed') OR a.mac<>agro_audit_mac('assignment',s.organization_id,s.event_id,s.target_member_id,s.role_code,s.scope_kind,c.mac)
UNION ALL
SELECT e.organization_id FROM audit_events e LEFT JOIN resource_assignment_audit s ON s.event_id=e.id WHERE e.event_code IN ('local.resource.assignment_granted','local.resource.assignment_revoked','local.resource.assignment_removed') AND s.event_id IS NULL
) WHERE (?1 IS NULL OR organization_id=?1) LIMIT 1''';
const auditPageSql = '''SELECT c.seq,c.origin,e.event_code,e.occurred_at,
 CASE WHEN ?4=1 THEN u.display_name ELSE NULL END AS associated_name,
 CASE WHEN ?4=1 THEN tu.display_name ELSE NULL END AS target_name,
 d.role_code AS target_role,d.scope_kind AS target_scope,
 CASE WHEN c.mac=agro_audit_mac('event',e.organization_id,c.seq,e.id,e.member_id,e.event_code,e.resource_id,e.occurred_at,c.origin,c.prev_mac) AND c.prev_mac=coalesce(p.mac,'0000000000000000000000000000000000000000000000000000000000000000') AND (c.seq=1 OR p.seq IS NOT NULL) AND c.organization_id=e.organization_id AND h.seq>=c.seq AND tail.mac=h.mac AND
 ((e.event_code IN ('local.resource.assignment_granted','local.resource.assignment_revoked','local.resource.assignment_removed') AND d.event_id IS NOT NULL AND d.organization_id=e.organization_id AND seal.mac=agro_audit_mac('assignment',d.organization_id,d.event_id,d.target_member_id,d.role_code,d.scope_kind,c.mac)) OR (e.event_code NOT IN ('local.resource.assignment_granted','local.resource.assignment_revoked','local.resource.assignment_removed') AND d.event_id IS NULL)) THEN 1 ELSE 0 END AS verified
 FROM audit_chain c JOIN audit_events e ON e.id=c.event_id JOIN audit_heads h ON h.organization_id=c.organization_id LEFT JOIN audit_chain p ON p.organization_id=c.organization_id AND p.seq=c.seq-1
 LEFT JOIN audit_chain tail ON tail.organization_id=h.organization_id AND tail.seq=h.seq
 LEFT JOIN resource_assignment_audit d ON d.event_id=e.id LEFT JOIN audit_assignment_seals seal ON seal.event_id=d.event_id
 JOIN organization_members m ON m.organization_id=e.organization_id AND m.id=e.member_id JOIN users u ON u.id=m.user_id
 LEFT JOIN organization_members tm ON tm.organization_id=e.organization_id AND tm.id=CASE WHEN d.event_id IS NOT NULL THEN d.target_member_id WHEN e.event_code LIKE 'local.member.%' THEN e.resource_id ELSE NULL END LEFT JOIN users tu ON tu.id=tm.user_id
 WHERE c.organization_id=?1 AND (?2=0 OR c.seq<?2) AND (?3='all' OR (?3='account' AND e.event_code LIKE 'local.account.%') OR (?3='access' AND (e.event_code LIKE 'local.member.%' OR e.event_code LIKE 'local.resource.%')) OR (?3='backup' AND (e.event_code LIKE 'local.portable.%' OR e.event_code LIKE 'local.identity.%')))
 ORDER BY c.seq DESC LIMIT 51''';

// Compare actual definitions as well as their names; no secret or SQL exposed to UI.
final auditDefinitionsSql = auditShapeSql.replaceFirst('count(*) AS n', 'sql');
bool auditDefinitionsMatch(Iterable<String?> actual) {
  final expected = schemaV5
      .where((statement) => statement.startsWith('CREATE '))
      .toSet();
  final seen = actual.toSet();
  return seen.length == expected.length && seen.containsAll(expected);
}
