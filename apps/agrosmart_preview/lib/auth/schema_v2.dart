// Identity database only. The synthetic probe remains at v1.
const schemaV2 = <String>[
  '''CREATE TABLE local_auth_guard (
    id INTEGER PRIMARY KEY CHECK(id=1),
    failures INTEGER NOT NULL CHECK(failures BETWEEN 0 AND 10),
    blocked_until_ms INTEGER NOT NULL CHECK(blocked_until_ms>=0)
  ) STRICT''',
  'INSERT INTO local_auth_guard VALUES (1,0,0)',
  '''CREATE TABLE local_account_guard (
    user_id TEXT PRIMARY KEY NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    failures INTEGER NOT NULL CHECK(failures BETWEEN 0 AND 10),
    blocked_until_ms INTEGER NOT NULL CHECK(blocked_until_ms>=0)
  ) STRICT''',
];
