const schemaV9 = <String>[
  '''CREATE TABLE private_weather_cache (organization_id TEXT NOT NULL,user_id TEXT NOT NULL,latitude TEXT NOT NULL CHECK(length(latitude) BETWEEN 1 AND 8),longitude TEXT NOT NULL CHECK(length(longitude) BETWEEN 1 AND 8),retrieved_at TEXT NOT NULL CHECK(length(retrieved_at)=24),payload TEXT NOT NULL CHECK(length(payload) BETWEEN 2 AND 4096 AND json_valid(payload)),PRIMARY KEY(organization_id,user_id),FOREIGN KEY(organization_id,user_id) REFERENCES organization_members(organization_id,user_id) ON DELETE RESTRICT) STRICT''',
  '''CREATE TABLE private_assistant_queries (organization_id TEXT NOT NULL,user_id TEXT NOT NULL,id TEXT NOT NULL CHECK(length(id)=36),question TEXT NOT NULL CHECK(length(trim(question)) BETWEEN 1 AND 1000),created_at TEXT NOT NULL CHECK(length(created_at)=24),PRIMARY KEY(organization_id,user_id,id),FOREIGN KEY(organization_id,user_id) REFERENCES organization_members(organization_id,user_id) ON DELETE RESTRICT) STRICT''',
  '''CREATE INDEX private_assistant_recent ON private_assistant_queries(organization_id,user_id,created_at DESC,id DESC)''',
];
const insightDefinitionsSql =
    "SELECT sql FROM sqlite_master WHERE name IN ('private_weather_cache','private_assistant_queries','private_assistant_recent')";
bool insightDefinitionsMatch(Iterable<String?> rows) {
  final s = rows.toSet();
  return s.length == schemaV9.length && s.containsAll(schemaV9);
}
