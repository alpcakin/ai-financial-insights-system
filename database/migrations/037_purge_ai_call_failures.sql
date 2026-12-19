-- Migration 037: the retention cleanup also deletes old failed AI calls
--
-- ai_call_failures (036) had no retention, so it grew without limit. Its rows
-- carry a user's id and a news address, like the feed and alerts, and now go
-- after the same RETENTION_DAYS. purge_old_data reports how many it deleted.
--
-- A function's result columns cannot change in place, so it is dropped and
-- created again, with the grants of 015. Apply before starting the backend
-- version that logs the new count; the older one works with it too.

BEGIN;

DROP FUNCTION IF EXISTS purge_old_data(TIMESTAMPTZ);

CREATE FUNCTION purge_old_data(cutoff TIMESTAMPTZ)
RETURNS TABLE (deleted_feed_entries INTEGER, deleted_alerts INTEGER, deleted_stories INTEGER, deleted_ai_failures INTEGER)
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
    n_feed INTEGER;
    n_alerts INTEGER;
    n_stories INTEGER;
    n_failures INTEGER;
BEGIN
    DELETE FROM user_news_feed f
    WHERE f.created_at < cutoff;
    GET DIAGNOSTICS n_feed = ROW_COUNT;

    DELETE FROM alerts al
    WHERE al.created_at < cutoff;
    GET DIAGNOSTICS n_alerts = ROW_COUNT;

    DELETE FROM articles a
    WHERE a.duplicate_of IS NULL
      AND a.processed_at < cutoff
      AND NOT EXISTS (SELECT 1 FROM user_news_feed f WHERE f.article_id = a.id);
    GET DIAGNOSTICS n_stories = ROW_COUNT;

    DELETE FROM ai_call_failures af
    WHERE af.created_at < cutoff;
    GET DIAGNOSTICS n_failures = ROW_COUNT;

    RETURN QUERY SELECT n_feed, n_alerts, n_stories, n_failures;
END;
$$;

REVOKE EXECUTE ON FUNCTION purge_old_data(TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION purge_old_data(TIMESTAMPTZ) TO service_role;

INSERT INTO schema_migrations (version, name, applied_at) VALUES (37, '037_purge_ai_call_failures.sql', NOW());

COMMIT;
