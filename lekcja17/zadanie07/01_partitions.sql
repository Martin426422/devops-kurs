CREATE TABLE shop_events (
    id bigserial,
    event_type text NOT NULL,
    amount numeric(10,2) NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (id, created_at)
) PARTITION BY RANGE (created_at);

-- Funkcja automatycznie tworzaca nowa partycje (dzis/jutro) i usuwajaca stare (> 7 dni)
CREATE OR REPLACE FUNCTION manage_event_partitions() RETURNS void AS $$
DECLARE
    p_today text := to_char(CURRENT_DATE, 'YYYY_MM_DD');
    p_tom   text := to_char(CURRENT_DATE + 1, 'YYYY_MM_DD');
    p_old   text := 'shop_events_' || to_char(CURRENT_DATE - 7, 'YYYY_MM_DD');
BEGIN
    EXECUTE format('CREATE TABLE IF NOT EXISTS shop_events_%s PARTITION OF shop_events FOR VALUES FROM (%L) TO (%L)',
        p_today, CURRENT_DATE, CURRENT_DATE + 1);
    EXECUTE format('CREATE TABLE IF NOT EXISTS shop_events_%s PARTITION OF shop_events FOR VALUES FROM (%L) TO (%L)',
        p_tom, CURRENT_DATE + 1, CURRENT_DATE + 2);
    EXECUTE format('DROP TABLE IF EXISTS %I', p_old);
END;
$$ LANGUAGE plpgsql;

SELECT manage_event_partitions();
GRANT ALL ON ALL TABLES IN SCHEMA public TO shop_app;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO shop_app;
