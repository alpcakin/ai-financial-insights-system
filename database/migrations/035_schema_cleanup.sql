-- Migration 035: report content as JSONB, asset keys, a log of applied migrations
--
-- 1. reports.content held JSON as TEXT, and report_type still allowed 'daily',
--    which nothing writes since the weekly report replaced it. The column
--    becomes JSONB and only 'weekly' is allowed.
-- 2. portfolio, watchlist and asset_alert_settings named an asset only by its
--    symbol, and rename_asset had to move each of them by hand. They now point
--    to assets(symbol) with ON UPDATE CASCADE, like asset_closes and
--    company_changes, so a rename carries them along and an asset that someone
--    holds or watches cannot be deleted.
-- 3. schema_migrations records which files were applied. 001-034 are entered
--    without a date; every later file ends by adding its own row.
--
-- The checks at the top stop the whole file, and change nothing, if 020 or 021
-- was never applied, if a daily report is left, or if a user holds, watches or
-- has an alert setting for a symbol that is not in the catalog.
--
-- Apply before starting the new backend: it reads and writes report content as
-- JSON, not as text.

BEGIN;

DO $$
DECLARE
    v_daily INTEGER;
    v_orphans TEXT;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'alerts' AND column_name = 'session_date'
    ) THEN
        RAISE EXCEPTION 'alerts.session_date is missing: apply migration 020 first';
    END IF;

    IF to_regclass('public.asset_alert_settings') IS NULL THEN
        RAISE EXCEPTION 'asset_alert_settings is missing: apply migration 021 first';
    END IF;

    SELECT COUNT(*) INTO v_daily FROM reports WHERE report_type <> 'weekly';
    IF v_daily > 0 THEN
        RAISE EXCEPTION '% reports are not weekly; delete them before this migration', v_daily;
    END IF;

    SELECT string_agg(DISTINCT s.asset_symbol, ', ') INTO v_orphans
    FROM (
        SELECT asset_symbol FROM portfolio
        UNION ALL SELECT asset_symbol FROM watchlist
        UNION ALL SELECT asset_symbol FROM asset_alert_settings
    ) s
    WHERE NOT EXISTS (SELECT 1 FROM assets a WHERE a.symbol = s.asset_symbol);
    IF v_orphans IS NOT NULL THEN
        RAISE EXCEPTION 'symbols not in the catalog: %', v_orphans;
    END IF;
END;
$$;

-- 1. Reports
ALTER TABLE reports DROP CONSTRAINT IF EXISTS reports_report_type_check;
ALTER TABLE reports ADD CONSTRAINT reports_report_type_check CHECK (report_type = 'weekly');
ALTER TABLE reports ALTER COLUMN content TYPE JSONB USING content::jsonb;

-- 2. Asset keys
ALTER TABLE portfolio
    ADD CONSTRAINT portfolio_asset_symbol_fkey
    FOREIGN KEY (asset_symbol) REFERENCES assets(symbol) ON UPDATE CASCADE;
ALTER TABLE watchlist
    ADD CONSTRAINT watchlist_asset_symbol_fkey
    FOREIGN KEY (asset_symbol) REFERENCES assets(symbol) ON UPDATE CASCADE;
ALTER TABLE asset_alert_settings
    ADD CONSTRAINT asset_alert_settings_asset_symbol_fkey
    FOREIGN KEY (asset_symbol) REFERENCES assets(symbol) ON UPDATE CASCADE;

CREATE INDEX idx_portfolio_asset_symbol ON portfolio (asset_symbol);
CREATE INDEX idx_watchlist_asset_symbol ON watchlist (asset_symbol);
CREATE INDEX idx_asset_alert_settings_asset_symbol ON asset_alert_settings (asset_symbol);

CREATE OR REPLACE FUNCTION rename_asset(p_old TEXT, p_new TEXT, p_name TEXT, p_yahoo_name TEXT)
RETURNS VOID
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM assets WHERE symbol = p_new OR p_new = ANY (previous_symbols)) THEN
        RAISE EXCEPTION 'asset % is already in the catalog', p_new;
    END IF;

    -- The foreign keys carry the new symbol into the portfolio, the watchlist,
    -- the alert settings, the daily closes and the company changes.
    UPDATE assets
    SET symbol = p_new,
        name = p_name,
        yahoo_name = p_yahoo_name,
        previous_symbols = array_append(previous_symbols, p_old),
        status = 'active',
        review_note = NULL,
        missed_checks = 0,
        checked_at = NOW()
    WHERE symbol = p_old;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'asset % is not in the catalog', p_old;
    END IF;
END;
$$;

-- 3. Applied migrations
CREATE TABLE schema_migrations (
    version INTEGER PRIMARY KEY,
    name TEXT NOT NULL UNIQUE,
    applied_at TIMESTAMPTZ
);
ALTER TABLE schema_migrations ENABLE ROW LEVEL SECURITY;

INSERT INTO schema_migrations (version, name) VALUES
    (1, '001_initial_schema.sql'),
    (2, '002_seed_categories.sql'),
    (3, '003_watchlist.sql'),
    (4, '004_new_categories.sql'),
    (5, '005_asset_category_column.sql'),
    (6, '006_add_category_columns.sql'),
    (7, '007_add_article_asset_impacts.sql'),
    (8, '008_email_verification.sql'),
    (9, '009_performance_indexes.sql'),
    (10, '010_add_alerts_is_read.sql'),
    (11, '011_add_refresh_tokens.sql'),
    (12, '012_ai_providers.sql'),
    (13, '013_security_and_index_review.sql'),
    (14, '014_rss_stories.sql'),
    (15, '015_retention.sql'),
    (16, '016_hash_one_time_tokens.sql'),
    (17, '017_feed_fallback_flag.sql'),
    (18, '018_story_leads_published_at.sql'),
    (19, '019_remove_bookmarks.sql'),
    (20, '020_volatility_alert_session.sql'),
    (21, '021_asset_alert_settings.sql'),
    (22, '022_importance_levels.sql'),
    (23, '023_snap_candidates.sql'),
    (24, '024_asset_news.sql'),
    (25, '025_manual_mode.sql'),
    (26, '026_asset_catalog.sql'),
    (27, '027_asset_added_by.sql'),
    (28, '028_topics.sql'),
    (29, '029_company_changes.sql'),
    (30, '030_follow_app_feeds.sql'),
    (31, '031_one_minute_feeds.sql'),
    (32, '032_feed_categories.sql'),
    (33, '033_asset_closes.sql'),
    (34, '034_feed_category_unread.sql');

INSERT INTO schema_migrations (version, name, applied_at) VALUES (35, '035_schema_cleanup.sql', NOW());

COMMIT;
