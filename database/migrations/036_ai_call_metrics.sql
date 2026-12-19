-- Migration 036: prompt version and token counts per analysis, a log of failed AI calls
--
-- 1. article_analyses gets prompt_version (the journal entry that last changed
--    the prompt) and the token counts of the call that answered. Existing rows
--    stay NULL: their prompt version and tokens were never recorded.
--    input_tokens counts the whole prompt, cached part included; output_tokens
--    counts thinking too.
-- 2. ai_call_failures: one row per provider whose analysis call failed after
--    its retries. Only the kind, error type and status are kept, never the
--    error text. A manual-mode user's rows carry owner_id and go with the user.
--    Reached only through the service role: RLS is on with no policies.
--
-- Only adds columns and a table. Apply before starting the new backend: it
-- writes the new columns and table.

BEGIN;

ALTER TABLE article_analyses
    ADD COLUMN IF NOT EXISTS prompt_version TEXT,
    ADD COLUMN IF NOT EXISTS input_tokens INTEGER,
    ADD COLUMN IF NOT EXISTS output_tokens INTEGER,
    ADD COLUMN IF NOT EXISTS cached_tokens INTEGER;

CREATE TABLE IF NOT EXISTS ai_call_failures (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    provider TEXT NOT NULL,
    model TEXT,
    owner_id UUID REFERENCES users(id) ON DELETE CASCADE,
    article_url TEXT,
    kind TEXT NOT NULL CHECK (kind IN ('auth', 'quota', 'unreachable', 'article')),
    error_type TEXT NOT NULL,
    status INTEGER,
    prompt_version TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_ai_call_failures_provider_created
    ON ai_call_failures (provider, created_at);

ALTER TABLE ai_call_failures ENABLE ROW LEVEL SECURITY;

INSERT INTO schema_migrations (version, name, applied_at) VALUES (36, '036_ai_call_metrics.sql', NOW());

COMMIT;
