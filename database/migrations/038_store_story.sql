-- Migration 038: a story is stored whole, and its delivery can be tried again
--
-- The backend wrote a story in separate requests: the lead article, the other
-- reports, the analyses, the topics, then the feed entries and alerts. When one
-- failed after the lead was in, the URL counted as seen and the story was never
-- finished.
--
-- 1. store_story: the lead, its reports, the analyses and the topic matches in
--    one transaction. If any part fails nothing is stored, and the next cycle
--    finds the story as new. Returns the lead's id and the analysis rows.
-- 2. articles.delivery_pending_since: set when a story is stored, cleared once
--    its feed entries and alerts are written. Later cycles finish the marked
--    ones without asking any model again, for up to 24 hours.
--
-- Existing articles stay NULL: they are not delivered again. Only the service
-- role may call the function. Apply before starting the new backend: it stores
-- every story through store_story. The older backend works with it too.

BEGIN;

ALTER TABLE articles ADD COLUMN delivery_pending_since TIMESTAMPTZ;
CREATE INDEX idx_articles_delivery_pending ON articles (delivery_pending_since)
    WHERE delivery_pending_since IS NOT NULL;

CREATE FUNCTION store_story(p_lead JSONB, p_members JSONB, p_analyses JSONB, p_topics JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SET search_path = public, extensions
AS $$
DECLARE
    v_article_id UUID;
    v_analyses JSONB;
BEGIN
    INSERT INTO articles (
        title, url, source, description, published_at, embedding, owner_id, analyzed_report_count,
        topics_pending_since, changes_pending_since, delivery_pending_since
    )
    SELECT
        r.title, r.url, r.source, r.description, r.published_at, r.embedding, r.owner_id, r.analyzed_report_count,
        r.topics_pending_since, r.changes_pending_since, r.delivery_pending_since
    FROM jsonb_populate_record(NULL::articles, p_lead) r
    RETURNING id INTO v_article_id;

    INSERT INTO articles (
        title, url, source, description, published_at, embedding, owner_id, duplicate_of, duplicate_similarity
    )
    SELECT
        r.title, r.url, r.source, r.description, r.published_at, r.embedding,
        (p_lead ->> 'owner_id')::UUID, v_article_id, r.duplicate_similarity
    FROM jsonb_populate_recordset(NULL::articles, p_members) r;

    WITH stored AS (
        INSERT INTO article_analyses (
            article_id, provider, provider_label, model, summary, sentiment_label, severity, related_assets,
            asset_impacts, raw_response, latency_ms, prompt_version, input_tokens, output_tokens, cached_tokens
        )
        SELECT
            v_article_id, r.provider, r.provider_label, r.model, r.summary, r.sentiment_label, r.severity,
            r.related_assets, r.asset_impacts, r.raw_response, r.latency_ms, r.prompt_version, r.input_tokens,
            r.output_tokens, r.cached_tokens
        FROM jsonb_populate_recordset(NULL::article_analyses, p_analyses) r
        RETURNING *
    )
    SELECT COALESCE(jsonb_agg(to_jsonb(stored)), '[]'::JSONB) INTO v_analyses FROM stored;

    INSERT INTO article_topics (article_id, topic_id, probability, matched, matched_by)
    SELECT v_article_id, r.topic_id, r.probability, r.matched, r.matched_by
    FROM jsonb_populate_recordset(NULL::article_topics, p_topics) r;

    RETURN jsonb_build_object('article_id', v_article_id, 'analyses', v_analyses);
END;
$$;

REVOKE EXECUTE ON FUNCTION store_story(JSONB, JSONB, JSONB, JSONB) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION store_story(JSONB, JSONB, JSONB, JSONB) TO service_role;

INSERT INTO schema_migrations (version, name, applied_at) VALUES (38, '038_store_story.sql', NOW());

COMMIT;
