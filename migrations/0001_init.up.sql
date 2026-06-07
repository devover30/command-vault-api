CREATE TABLE IF NOT EXISTS commands (
    id          BIGSERIAL    PRIMARY KEY,
    description TEXT         NOT NULL,
    command     TEXT         NOT NULL,
    tags        TEXT         NOT NULL DEFAULT '',
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_commands_tags         ON commands (tags);
CREATE INDEX IF NOT EXISTS idx_commands_created_at   ON commands (created_at DESC);
