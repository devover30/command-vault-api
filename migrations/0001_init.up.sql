CREATE TABLE IF NOT EXISTS commands (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    description TEXT    NOT NULL,
    command     TEXT    NOT NULL,
    tags        TEXT    NOT NULL DEFAULT '',   -- comma-separated: "docker,network"
    created_at  TEXT    NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS idx_commands_tags ON commands(tags);
