-- KROK 1 (EXPAND): dodanie nowej kolumny i triggera dual-write dla nowych zapisow
ALTER TABLE shop_events ADD COLUMN IF NOT EXISTS amount_grosze bigint;

CREATE OR REPLACE FUNCTION sync_amount_grosze() RETURNS trigger AS $$
BEGIN
    NEW.amount_grosze := COALESCE(NEW.amount_grosze, round(NEW.amount * 100)::bigint);
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_sync_grosze ON shop_events;
CREATE TRIGGER trg_sync_grosze BEFORE INSERT OR UPDATE ON shop_events
FOR EACH ROW EXECUTE FUNCTION sync_amount_grosze();

-- KROK 2 (BACKFILL): uzupelnienie historycznych rekordow
UPDATE shop_events SET amount_grosze = round(amount * 100)::bigint WHERE amount_grosze IS NULL;
ALTER TABLE shop_events ALTER COLUMN amount_grosze SET NOT NULL;

-- KROK 3 (CONTRACT): usuniecie starego triggera i starej kolumny po przepieciu aplikacji
DROP TRIGGER trg_sync_grosze ON shop_events;
DROP FUNCTION sync_amount_grosze();
ALTER TABLE shop_events DROP COLUMN amount;
