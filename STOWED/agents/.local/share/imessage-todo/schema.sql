CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
INSERT INTO metadata VALUES ('schema_version','1');
CREATE TABLE items (
 id TEXT PRIMARY KEY, title TEXT NOT NULL, notes TEXT NOT NULL,
 urls TEXT NOT NULL, source_date TEXT NOT NULL, captured_at TEXT NOT NULL,
 updated_at TEXT NOT NULL, revision INTEGER NOT NULL CHECK(revision>0),
 workflow TEXT NOT NULL CHECK(workflow IN ('inbox','explore','implement')),
 labels TEXT NOT NULL, state TEXT NOT NULL CHECK(state IN ('active','done','archived','promoted')),
 external_url TEXT UNIQUE
);
CREATE TABLE source_receipts (
 source_key TEXT PRIMARY KEY, candidate_hash TEXT, source_hash TEXT,
 occurrence_hash TEXT, source_marker TEXT,
 decision TEXT NOT NULL CHECK(decision IN ('captured','dismissed','approved')),
 item_id TEXT REFERENCES items(id), legacy_url TEXT, decided_at TEXT NOT NULL
);
CREATE INDEX receipts_occurrence ON source_receipts(occurrence_hash);
CREATE TABLE deliveries (
 operation_id TEXT PRIMARY KEY, item_id TEXT NOT NULL REFERENCES items(id),
 repository TEXT NOT NULL, revision INTEGER NOT NULL,
 title TEXT NOT NULL, body TEXT NOT NULL, labels TEXT NOT NULL,
 status TEXT NOT NULL CHECK(status IN ('queued','sending','succeeded','failed','needs-reconciliation')),
 attempts INTEGER NOT NULL DEFAULT 0, error_category TEXT, external_url TEXT,
 created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
 UNIQUE(item_id,repository)
);
CREATE TABLE imports (
 external_url TEXT PRIMARY KEY, item_id TEXT REFERENCES items(id),
 source_digest TEXT NOT NULL, imported_at TEXT NOT NULL
);
