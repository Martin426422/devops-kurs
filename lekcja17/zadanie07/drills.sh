#!/usr/bin/env bash
set -e
source .env
export PGPASSWORD="$DB_PASS"

# 1. Wgranie partycji + kopia pelna (RPO <= 1 min dzieki WAL + archive_timeout=60)
psql -h 127.0.0.1 -p 6432 -U shop_app -d shop_rw -f 01_partitions.sql
sudo chmod 755 /var/backups/shop_wal && sudo chown -R $USER:$USER /var/backups/shop_wal/base && pg_basebackup -h 127.0.0.1 -p 5000 -U replicator -D /var/backups/shop_wal/base/full -F p -X fetch

# 2. Ruch w tle przez HAProxy->PgBouncer i migracja expand-contract na zywo
(for i in $(seq 1 30); do
  psql -h 127.0.0.1 -p 6432 -U shop_app -d shop_rw -c "INSERT INTO shop_events(event_type, amount) VALUES ('order', 19.99);" >/dev/null 2>&1 || true
  sleep 0.2
done) &
TRAFFIC_PID=$!

sleep 1
psql -h 127.0.0.1 -p 6432 -U shop_app -d shop_rw -f 02_expand_contract.sql
wait $TRAFFIC_PID

# 3. Cwiczenie awaryjne: zabicie lidera i pomiar czasu powrotu zapisow (RTO)
LEADER_NODE=$(patronictl -c /tmp/shop_ha/node1.yml list | awk '/Leader/ {print $2}')
echo "Zabijam lidera: $LEADER_NODE"
START_TS=$(date +%s)
sudo kill -9 $(pgrep -f "${LEADER_NODE}.yml")

until psql -h 127.0.0.1 -p 6432 -U shop_app -d shop_rw -c "INSERT INTO shop_events(event_type, amount_grosze) VALUES ('after_failover', 2500);" >/dev/null 2>&1; do
  sleep 1
done
END_TS=$(date +%s)

echo "PRZERWA W ZAPISACH (RTO): $((END_TS - START_TS)) sek. (limit <= 120s)"
patronictl -c /tmp/shop_ha/node1.yml list
psql -h 127.0.0.1 -p 6432 -U shop_app -d shop_rw -c "SELECT count(*) AS total_events FROM shop_events;"
