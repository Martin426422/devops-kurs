#!/usr/bin/env bash
set -e
source .env
cd /tmp

sudo pkill -f "/tmp/shop_ha" 2>/dev/null || true
sleep 1
sudo rm -rf /tmp/shop_ha /var/backups/shop_wal
sudo mkdir -p /tmp/shop_ha/{etcd,pg1,pg2,pg3} /var/backups/shop_wal/{base,wal}
sudo chown -R postgres:postgres /tmp/shop_ha /var/backups/shop_wal
sudo chmod 777 /tmp/shop_ha && sudo chmod 700 /tmp/shop_ha/pg{1,2,3} /var/backups/shop_wal

# 1. Start etcd
sudo -u postgres etcd --data-dir /tmp/shop_ha/etcd \
  --listen-client-urls http://127.0.0.1:12379 \
  --advertise-client-urls http://127.0.0.1:12379 \
  >/tmp/shop_ha/etcd.log 2>&1 &
sleep 2

# 2. Start 3 wezlow Patroni (PG: 5434, 5435, 5436 | REST: 18008, 18009, 18010)
for i in 1 2 3; do
  sudo -u postgres bash -c "cat << EOP > /tmp/shop_ha/node${i}.yml
scope: shop
name: node${i}
restapi: { listen: 127.0.0.1:$((18010+i)), connect_address: 127.0.0.1:$((18010+i)) }
etcd3: { hosts: 127.0.0.1:12379 }
bootstrap:
  dcs:
    ttl: 20
    loop_wait: 5
    retry_timeout: 5
    synchronous_mode: true
    postgresql:
      use_pg_rewind: true
      parameters:
        wal_level: replica
        archive_mode: 'on'
        archive_command: 'cp %p /var/backups/shop_wal/wal/%f'
        archive_timeout: 60
  pg_hba:
    - local all all trust
    - host replication replicator 127.0.0.1/32 scram-sha-256
    - host all all 127.0.0.1/32 scram-sha-256
postgresql:
  listen: 127.0.0.1:$((5433+i))
  connect_address: 127.0.0.1:$((5433+i))
  data_dir: /tmp/shop_ha/pg${i}
  bin_dir: /usr/lib/postgresql/18/bin
  authentication:
    replication: { username: replicator, password: ${DB_PASS} }
    superuser:   { username: postgres,   password: ${DB_PASS} }
EOP"
  sudo chmod 644 /tmp/shop_ha/node${i}.yml
  sudo -u postgres patroni /tmp/shop_ha/node${i}.yml >/tmp/shop_ha/patroni${i}.log 2>&1 &
  sleep 2
done

sleep 10
patronictl -c /tmp/shop_ha/node1.yml list
