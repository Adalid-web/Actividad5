// QA-only schema; not part of production migration v5.
const qaRotationDdl =
    'CREATE TABLE qa_credential_rotation(user_id TEXT PRIMARY KEY REFERENCES users(id), previous TEXT NOT NULL, replacement TEXT NOT NULL, operation TEXT NOT NULL UNIQUE, event TEXT NOT NULL CHECK(event IN(\'local.account.password_changed\',\'local.account.password_recovered\'))) STRICT';
