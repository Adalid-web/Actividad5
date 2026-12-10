// QA candidate: data-only versions of private model evaluations.
const schemaV12 = <String>[
  r'''CREATE TABLE private_ml_runs (organization_id TEXT NOT NULL,user_id TEXT NOT NULL,id TEXT NOT NULL CHECK(length(id)=36),kind TEXT NOT NULL CHECK(kind IN ('weekly_consumption','harvest_cycles')),resource_id TEXT NOT NULL CHECK(length(resource_id)=36),dataset_sha TEXT NOT NULL CHECK(length(dataset_sha)=64 AND dataset_sha NOT GLOB '*[^0-9a-f]*'),report_sha TEXT NOT NULL CHECK(length(report_sha)=64 AND report_sha NOT GLOB '*[^0-9a-f]*'),payload TEXT NOT NULL CHECK(length(payload) BETWEEN 2 AND 262144 AND json_valid(payload) AND json_type(payload)='object' AND coalesce(json_extract(payload,'$.dataset_sha256'),'')=dataset_sha AND coalesce(json_extract(payload,'$.status'),'')='evaluated'),created_at TEXT NOT NULL CHECK(length(created_at)=24),PRIMARY KEY(organization_id,user_id,id),FOREIGN KEY(organization_id,user_id) REFERENCES organization_members(organization_id,user_id) ON DELETE RESTRICT) STRICT''',
  '''CREATE INDEX private_ml_run_lookup ON private_ml_runs(organization_id,user_id,kind,resource_id,created_at,id)''',
  '''CREATE TRIGGER private_ml_run_quota BEFORE INSERT ON private_ml_runs WHEN (SELECT count(*) FROM private_ml_runs WHERE organization_id=NEW.organization_id AND user_id=NEW.user_id)>=50 OR (SELECT count(*) FROM private_ml_runs WHERE organization_id=NEW.organization_id AND user_id=NEW.user_id AND kind=NEW.kind AND resource_id=NEW.resource_id)>=10 BEGIN SELECT RAISE(ABORT,'Private model evaluation quota'); END''',
  '''CREATE TRIGGER private_ml_run_immutable BEFORE UPDATE ON private_ml_runs BEGIN SELECT RAISE(ABORT,'Model evaluation immutable'); END''',
];
const mlDefinitionsSql =
    "SELECT sql FROM sqlite_master WHERE name IN ('private_ml_runs','private_ml_run_lookup','private_ml_run_quota','private_ml_run_immutable')";
bool mlDefinitionsMatch(Iterable<String?> rows) {
  final s = rows.toSet();
  return s.length == schemaV12.length && s.containsAll(schemaV12);
}
