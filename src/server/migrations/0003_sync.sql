CREATE TABLE sync_state (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  revision INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE sync_habits (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  updated_by TEXT NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  data TEXT,
  revision INTEGER NOT NULL,
  PRIMARY KEY (user_id, id)
);

CREATE INDEX sync_habits_user_revision_idx ON sync_habits(user_id, revision);

CREATE TABLE sync_entries (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  updated_by TEXT NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  data TEXT,
  revision INTEGER NOT NULL,
  PRIMARY KEY (user_id, id)
);

CREATE INDEX sync_entries_user_revision_idx ON sync_entries(user_id, revision);
