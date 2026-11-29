#!/usr/bin/env bash
set -e
source .env
cd /tmp

LEADER=$(for p in "5434:18011" "5435:18009" "5436:18010"; do
  PG_P=${p%%:*}; REST_P=${p##*:}
  curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${REST_P}/primary | grep -q 200 && echo "$PG_P"
done)
echo "Lider na porcie: $LEADER"

sudo -u postgres psql -h 127.0.0.1 -p "$LEADER" << EOSQL
CREATE DATABASE shop;
CREATE USER auth_user WITH PASSWORD '${DB_PASS}';
CREATE USER shop_app WITH PASSWORD '${DB_PASS}';
\c shop
CREATE FUNCTION public.user_lookup(text) RETURNS TABLE(uname text, phash text)
AS 'SELECT usename::text, passwd::text FROM pg_shadow WHERE usename = \$1'
LANGUAGE sql SECURITY DEFINER;
GRANT EXECUTE ON FUNCTION public.user_lookup(text) TO auth_user;
GRANT ALL ON SCHEMA public TO shop_app;
EOSQL

sudo -u postgres bash -c "cat << EOH > /tmp/shop_ha/haproxy.cfg
defaults
  mode tcp
  timeout connect 3s
  timeout client 30s
  timeout server 30s
listen rw
  bind 127.0.0.1:5000
  option httpchk GET /primary
  http-check expect status 200
  server n1 127.0.0.1:5434 check port 18011 inter 1s fall 2 rise 1
  server n2 127.0.0.1:5435 check port 18012 inter 1s fall 2 rise 1
  server n3 127.0.0.1:5436 check port 18013 inter 1s fall 2 rise 1
listen ro
  bind 127.0.0.1:5001
  option httpchk GET /replica
  http-check expect status 200
  server n1 127.0.0.1:5434 check port 18011 inter 1s fall 2 rise 1
  server n2 127.0.0.1:5435 check port 18012 inter 1s fall 2 rise 1
  server n3 127.0.0.1:5436 check port 18013 inter 1s fall 2 rise 1
EOH"
sudo -u postgres haproxy -D -f /tmp/shop_ha/haproxy.cfg

AUTH_HASH=$(sudo -u postgres psql -h 127.0.0.1 -p "$LEADER" -tAc "SELECT passwd FROM pg_shadow WHERE usename='auth_user';")
sudo -u postgres bash -c "echo '\"auth_user\" \"$AUTH_HASH\"' > /tmp/shop_ha/userlist.txt"

sudo -u postgres bash -c "cat << EOB > /tmp/shop_ha/pgbouncer.ini
[databases]
shop_rw = host=127.0.0.1 port=5000 dbname=shop
shop_ro = host=127.0.0.1 port=5001 dbname=shop
[pgbouncer]
listen_addr = 127.0.0.1
listen_port = 6432
auth_type = scram-sha-256
auth_file = /tmp/shop_ha/userlist.txt
auth_user = auth_user
auth_query = SELECT uname, phash FROM public.user_lookup(\$1)
pool_mode = transaction
logfile = /tmp/shop_ha/pgbouncer.log
pidfile = /tmp/shop_ha/pgbouncer.pid
EOB"
sudo -u postgres pgbouncer -d /tmp/shop_ha/pgbouncer.ini
echo "GOTOWE!"
