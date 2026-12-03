CREATE TABLE IF NOT EXISTS api_cache (
  cache_key TEXT PRIMARY KEY,
  payload_json TEXT NOT NULL,
  saved_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_api_cache_expiry ON api_cache(expires_at);

CREATE TABLE IF NOT EXISTS api_usage (
  day TEXT PRIMARY KEY,
  used INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS api_minute_usage (
  minute_key TEXT PRIMARY KEY,
  used INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS api_locks (
  cache_key TEXT PRIMARY KEY,
  until_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS upcoming (
  fixture_id TEXT PRIMARY KEY,
  ts INTEGER NOT NULL,
  team_id INTEGER NOT NULL,
  title TEXT NOT NULL,
  sent_json TEXT NOT NULL DEFAULT '{}'
);
CREATE INDEX IF NOT EXISTS idx_upcoming_ts ON upcoming(ts);

CREATE TABLE IF NOT EXISTS live_state (
  fixture_id TEXT PRIMARY KEY,
  status TEXT NOT NULL,
  event_count INTEGER NOT NULL DEFAULT 0,
  day TEXT
);
