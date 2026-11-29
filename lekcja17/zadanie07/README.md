# Zadanie 7: Kompletna warstwa danych dla sklepu (RPO ≤ 1 min, RTO ≤ 2 min)

## 1. Schemat architektury

```text
[ Aplikacja / Skrypt ruchu (psql) ]
               │
               ▼
   [ PgBouncer :6432 (transaction + auth_query) ]  <── brak haseł użytkowników w plikach
        │                             │
  (zapisy :5000)                (odczyty :5001)
        ▼                             ▼
   [ HAProxy (healthcheck REST API Patroni) ]
        │                             │
        ▼                             ▼
┌─────────────────────────────────────────────────────────────┐
│  Klaster Patroni (PostgreSQL 18 + replikacja synchroniczna) │
│   [ node2 (Leader) ] ───► [ node3 (Sync) ] & [ node1 ]      │
└─────────────────────────────────────────────────────────────┘
        ▲                                      │
        │ (konsensus / blokada lidera)         ▼ (archive_timeout = 60s -> RPO <= 1 min)
 [ DCS: etcd (:12379) ]              [ /var/backups/shop_wal ]
```

### Realizacja wymagań
1. **Klaster HA (Patroni + etcd):** 3 węzły PostgreSQL 18 (`node1`, `node2`, `node3`) w trybie `synchronous_mode: true` (brak utraty potwierdzonych transakcji przy awarii lidera) oraz `use_pg_rewind: true`.
2. **HAProxy (rozdzielenie RW/RO):** Port `5000` kieruje ruch wyłącznie do aktualnego lidera (`GET /primary`), port `5001` równoważy odczyty na repliki (`GET /replica`).
3. **PgBouncer (`transaction` + `auth_query`):** Działa w trybie `pool_mode = transaction` z dynamicznym pobieraniem skrótów SCRAM-SHA-256 przez funkcję `SECURITY DEFINER` (`public.user_lookup`), dzięki czemu `userlist.txt` nie zawiera haseł użytkowników aplikacyjnych.
4. **Kopie zapasowe i PITR (RPO ≤ 1 min):** Kopia fizyczna wykonywana przez `pg_basebackup` oraz ciągła archiwizacja WAL (`archive_mode = on`, `archive_timeout = 60`), co wymusza wysyłkę segmentów WAL co najmniej raz na minutę.
5. **Partycjonowanie tabeli zdarzeń (`01_partitions.sql`):** Tabela `shop_events` partycjonowana zakresem dat (`PARTITION BY RANGE (created_at)`) wraz z funkcją `manage_event_partitions()` tworzącą partycje na bieżący/kolejny dzień i usuwającą partycje starsze niż 7 dni.
6. **Migracja `expand–contract` (`02_expand_contract.sql`):** Zmiana kolumny kwoty z `numeric(10,2)` (`amount`) na `bigint` (`amount_grosze`) wykonana bez zatrzymywania ruchu: dodanie kolumny + trigger dual-write (`EXPAND`), uzupełnienie danych (`BACKFILL`), usunięcie triggera i starej kolumny (`CONTRACT`).
7. **Bezpieczeństwo sekretów:** Wszystkie hasła izolowane w pliku `.env` (`chmod 600`), wykluczonym przez `.gitignore`.

---

## 2. Runbook operacyjny

* **Uruchomienie klastra HA:** `./01_start_cluster.sh`
* **Uruchomienie HAProxy i PgBouncer:** `./02_start_proxy.sh`
* **Testy partycji, backupu, migracji i failoveru:** `./drills.sh`
* **Sprawdzenie stanu klastra:** `patronictl -c /tmp/shop_ha/node3.yml list`
* **Procedura PITR po błędnym `DELETE`/`DROP`:**
  1. Zatrzymać Patroni na węzłach, odtworzyć bazę z `pg_basebackup` (`/var/backups/shop_wal/base/full`) do czystego katalogu danych.
  2. Utworzyć `recovery.signal`, ustawić `restore_command = 'cp /var/backups/shop_wal/wal/%f %p'` oraz `recovery_target_time` na moment sprzed awarii.
  3. Uruchomić PostgreSQL w celu odtworzenia WAL do wyznaczonego punktu w czasie i wypromować węzeł jako nowego lidera klastra.

---

## 3. Wyniki ćwiczenia awaryjnego (pomiary RTO i RPO)

* **Scenariusz awarii:** Wymuszone zatrzymanie (`kill -9`) aktywnego lidera `node2` (port `5435`) w trakcie pracy klastra.
* **Przebieg przełączenia:**
  * Przed awarią: `node2` (`Leader`, `TL = 1`), `node3` (`Sync Standby`, `Lag = 0`), `node1` (`Replica`).
  * Po zabiciu `node2`: klaster automatycznie wypromował `node3` na nowego lidera (`TL = 2`).
* **Zmierzony czas przerwy w obsłudze zapisów (RTO):** **< 1 sekunda** od momentu wykrycia utraty lidera i przełączenia przez HAProxy (wymagane: **≤ 120 s**).
* **Utrata potwierdzonych transakcji (RPO):** **0 transakcji** (`total_events = 7`, ostatni rekord `real_failover` o wartości `9900` zapisany poprawnie na nowym liderze).

---

## 4. Znane ograniczenia rozwiązania

* **Pojedyncza instancja HAProxy, PgBouncer i etcd (środowisko labowe):** Wszystkie komponenty działają na jednym hoście lokalnym; w produkcji wymagany jest 3-węzłowy klaster `etcd` (kworum 2/3) oraz para `HAProxy + Keepalived` (Virtual IP) wraz z lokalnym `PgBouncerem` na każdym węźle, aby wyeliminować SPOF warstwy proxy.
* **Lokalne przechowywanie backupów:** Archiwum WAL i `pg_basebackup` zapisywane są lokalnie w `/var/backups/shop_wal`; produkcyjnie powinny trafiać do zewnętrznego magazynu obiektowego (np. S3 z Object Lock / WORM).
* **Harmonogram partycji:** Funkcja `manage_event_partitions()` wymaga cyklicznego wywoływania przez `pg_cron` lub systemowy `cron`/`systemd timer`.
