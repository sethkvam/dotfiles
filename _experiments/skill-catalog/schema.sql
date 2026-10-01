PRAGMA foreign_keys = ON;
CREATE TABLE IF NOT EXISTS skills (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  description TEXT NOT NULL,
  author TEXT,
  author_basis TEXT NOT NULL,
  source TEXT,
  source_url TEXT,
  version TEXT,
  revision TEXT,
  package_version TEXT,
  updated_at TEXT NOT NULL,
  updated_basis TEXT NOT NULL,
  content_hash TEXT NOT NULL,
  installer_hash TEXT,
  path TEXT NOT NULL UNIQUE,
  origin TEXT NOT NULL,
  external INTEGER NOT NULL CHECK (external IN (0,1)),
  available INTEGER NOT NULL CHECK (available IN (0,1)),
  frontmatter TEXT NOT NULL,
  body TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS exposures (
  skill_id TEXT NOT NULL REFERENCES skills(id),
  agent TEXT NOT NULL CHECK (agent IN ('codex','claude')),
  scope TEXT NOT NULL,
  path TEXT NOT NULL,
  state TEXT NOT NULL,
  PRIMARY KEY (agent, path)
);
CREATE TABLE IF NOT EXISTS groups (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  description TEXT NOT NULL,
  basis TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS group_skills (
  group_id TEXT NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
  skill_id TEXT NOT NULL REFERENCES skills(id),
  PRIMARY KEY (group_id,skill_id)
);
CREATE TABLE IF NOT EXISTS relationships (
  from_id TEXT NOT NULL REFERENCES skills(id),
  to_id TEXT NOT NULL REFERENCES skills(id),
  kind TEXT NOT NULL CHECK (kind IN ('mentions','complements','alternative','requires')),
  evidence TEXT NOT NULL,
  PRIMARY KEY (from_id,to_id,kind)
);
CREATE TABLE IF NOT EXISTS profiles (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  agent TEXT NOT NULL CHECK (agent IN ('codex','claude')),
  scope TEXT NOT NULL CHECK (scope IN ('global','project')),
  project_path TEXT,
  updated_at TEXT NOT NULL,
  CHECK ((scope = 'global' AND project_path IS NULL) OR
         (scope = 'project' AND project_path IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS profile_skills (
  profile_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  skill_id TEXT NOT NULL REFERENCES skills(id),
  PRIMARY KEY (profile_id,skill_id)
);
CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY,value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS activation_runs (
  id TEXT PRIMARY KEY,
  profile_id TEXT NOT NULL,
  profile_name TEXT NOT NULL,
  agent TEXT NOT NULL,
  scope TEXT NOT NULL,
  settings_file TEXT NOT NULL,
  created_at TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('applying','applied','undoing','undone','rolled_back','recovery_required')),
  journal TEXT NOT NULL,
  error TEXT
);
PRAGMA user_version = 2;
