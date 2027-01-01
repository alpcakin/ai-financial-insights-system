-- Migration 039: everything the user follows is a filter of the feed
--
-- The feed's filter listed only categories that already had stories, so a
-- followed category without news was missing, and topics users wrote could not
-- be chosen at all (DEVELOPMENT_JOURNAL.md 2.128).
--
-- 1. feed_categories: first everything the user follows, categories and own
--    topics, in the order they were followed, with or without stories. Then
--    the other categories in the feed, by name. followed now means the item
--    itself is followed, as the Interests screen shows it.
-- 2. feed_filter_entries: the feed entries under one name. A sector also gives
--    the stories of its categories, because following a sector delivers them. A
--    topic gives the stories Snap or the user's own model matched to it.
-- 3. feed_category_page and feed_category_unread read feed_filter_entries.
--
-- Signatures do not change, so the backend works before and after it.
-- Only the service role may call them.

BEGIN;

CREATE FUNCTION feed_filter_entries(p_user_id UUID, p_name TEXT)
RETURNS TABLE (entry_id UUID, created_at TIMESTAMPTZ)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
    SELECT e.entry_id, e.created_at
    FROM feed_entry_categories(p_user_id) e
    WHERE e.name = p_name OR e.name IN (
        SELECT child.name
        FROM categories child
        JOIN categories sector ON sector.id = child.parent_id
        WHERE sector.name = p_name
    )
    UNION
    SELECT f.id, f.created_at
    FROM user_news_feed f
    JOIN article_topics t ON t.article_id = f.article_id AND t.matched
    JOIN categories c ON c.id = t.topic_id AND c.kind = 'topic'
    WHERE f.user_id = p_user_id AND c.name = p_name;
$$;

CREATE OR REPLACE FUNCTION feed_categories(p_user_id UUID)
RETURNS TABLE (name TEXT, followed BOOLEAN)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
    WITH follows AS (
        SELECT c.name, ft.created_at
        FROM followed_topics ft
        JOIN categories c ON c.id = ft.category_id
        WHERE ft.user_id = p_user_id
    ),
    listed AS (
        SELECT name, TRUE AS followed, created_at FROM follows
        UNION ALL
        SELECT DISTINCT e.name, FALSE, NULL::TIMESTAMPTZ
        FROM feed_entry_categories(p_user_id) e
        WHERE NOT EXISTS (SELECT 1 FROM follows f WHERE f.name = e.name)
    )
    SELECT name, followed FROM listed
    ORDER BY followed DESC, created_at, name;
$$;

CREATE OR REPLACE FUNCTION feed_category_page(
    p_user_id UUID,
    p_category TEXT,
    p_limit INTEGER,
    p_offset INTEGER
)
RETURNS TABLE (entry_id UUID, total BIGINT)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
    SELECT entry_id, COUNT(*) OVER ()
    FROM feed_filter_entries(p_user_id, p_category)
    ORDER BY created_at DESC, entry_id
    LIMIT p_limit OFFSET p_offset;
$$;

CREATE OR REPLACE FUNCTION feed_category_unread(p_user_id UUID, p_category TEXT)
RETURNS BIGINT
LANGUAGE sql
STABLE
SET search_path = public
AS $$
    SELECT COUNT(*)
    FROM feed_filter_entries(p_user_id, p_category) e
    JOIN user_news_feed f ON f.id = e.entry_id
    WHERE f.read IS NOT TRUE;
$$;

REVOKE EXECUTE ON FUNCTION feed_filter_entries(UUID, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION feed_filter_entries(UUID, TEXT) TO service_role;

INSERT INTO schema_migrations (version, name, applied_at) VALUES (39, '039_followed_filters.sql', NOW());

COMMIT;
