-- Migration 040: daily closes are stored in dollars
--
-- The closes of assets priced in another currency (OTP.BD in forint) or in cents
-- (corn, wheat and soybeans) were stored as Yahoo gives them. The backend now
-- converts them to dollars before storing (DEVELOPMENT_JOURNAL.md 2.130).
--
-- Deletes the closes that may be in another unit. Run it after the new backend is
-- running, then restart the backend: the refresh at startup fetches them again.
-- Symbols with a dot are listings outside the US.

BEGIN;

DELETE FROM asset_closes
WHERE symbol LIKE '%.%' OR symbol IN ('ZC=F', 'ZW=F', 'ZS=F');

INSERT INTO schema_migrations (version, name, applied_at) VALUES (40, '040_closes_in_dollars.sql', NOW());

COMMIT;
