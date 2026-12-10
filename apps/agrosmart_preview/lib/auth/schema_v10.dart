// Private generic conversations only. Authorized agricultural projections are
// never persisted as text; they must be re-read under current permissions.
const schemaV10 = <String>[
  '''CREATE TABLE private_assistant_turns (organization_id TEXT NOT NULL,user_id TEXT NOT NULL,conversation_id TEXT NOT NULL CHECK(length(conversation_id)=36),id TEXT NOT NULL CHECK(length(id)=36),question TEXT NOT NULL CHECK(length(trim(question)) BETWEEN 1 AND 1000),answer TEXT NOT NULL CHECK(length(trim(answer)) BETWEEN 1 AND 8000),model TEXT NOT NULL CHECK(length(model) BETWEEN 1 AND 120),created_at TEXT NOT NULL CHECK(length(created_at)=24),PRIMARY KEY(organization_id,user_id,id),FOREIGN KEY(organization_id,user_id) REFERENCES organization_members(organization_id,user_id) ON DELETE RESTRICT) STRICT''',
  '''CREATE INDEX private_assistant_turn_recent ON private_assistant_turns(organization_id,user_id,created_at DESC,id DESC)''',
  '''CREATE TABLE private_plot_coordinates (organization_id TEXT NOT NULL,plot_id TEXT NOT NULL,latitude REAL NOT NULL CHECK(latitude BETWEEN -90.0 AND 90.0),longitude REAL NOT NULL CHECK(longitude BETWEEN -180.0 AND 180.0),updated_at TEXT NOT NULL CHECK(length(updated_at)=24),revision INTEGER NOT NULL CHECK(revision>=1),PRIMARY KEY(organization_id,plot_id),FOREIGN KEY(organization_id,plot_id) REFERENCES plots(organization_id,id) ON DELETE RESTRICT) STRICT''',
];
const conversationDefinitionsSql =
    "SELECT sql FROM sqlite_master WHERE name IN ('private_assistant_turns','private_assistant_turn_recent','private_plot_coordinates')";
bool conversationDefinitionsMatch(Iterable<String?> rows) {
  final s = rows.toSet();
  return s.length == schemaV10.length && s.containsAll(schemaV10);
}
