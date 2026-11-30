# PostgreSQL

PostgreSQL is a transactional, MVCC-based engine whose default behaviour is correct and whose growth behaviour is not. This document covers what MVCC costs, how vacuum works, what each isolation level actually guarantees, how to read a plan, where the connection ceiling is, and what the application role is not allowed to do.

`skills/database-engineering/references/schema-design.md` covers what the tables are; this document covers how the engine behaves underneath them.

## 1. MVCC: readers never block writers, and that has a cost

PostgreSQL implements multiversion concurrency control. An `UPDATE` does not overwrite a row in place — it writes a **new version** and marks the old one dead for future transactions. Readers see the version that was current when their transaction began, so they never block on a writer and a writer never blocks a reader.

That is the property you want, and it is paid for in three ways:

| Cost | Mechanism | Visible as |
|---|---|---|
| **Table bloat** | Dead versions stay in the table until vacuumed | A table whose file is 10× its live row count |
| **Index bloat** | Every dead version leaves an index entry | Index scans that descend through garbage |
| **Transaction ID wraparound** | `xid` is 32-bit and wraps; old snapshots become ambiguous | Autovacuum panicking, or writes refused at the wraparound horizon |

Two operational consequences follow, and both are routine causes of incidents:

**Long transactions hold back vacuum.** A transaction open for six hours pins every version it could have seen, so nothing that died during those six hours can be reclaimed. One forgotten `BEGIN` in a `psql` session can keep a table's bloat growing for the rest of the day. Check `pg_stat_activity` for `xact_start` ages.

**`DELETE` does not shrink the table; it makes tuples available.** Only `VACUUM` reclaims space for reuse, and only `VACUUM FULL` (or `pg_repack`) returns it to the operating system — which requires an exclusive lock. A workload of insert/update/delete in place grows forever until something vacuums it.

## 2. VACUUM, ANALYZE, and autovacuum

```sql
VACUUM;                    -- reclaim dead tuples for reuse; does not lock readers
VACUUM ANALYZE;            -- also refresh planner statistics
VACUUM (FULL) big_table;   -- rewrites the table, returns space to the OS, ACCESS EXCLUSIVE lock
ANALYZE orders;            -- refresh statistics only
```

- `VACUUM` takes no lock that blocks readers or writers, and it does not shrink the file.
- `VACUUM FULL` (and `CLUSTER`) rewrite the table under an `ACCESS EXCLUSIVE` lock. On a production table that is an outage; use `pg_repack` when you need to reclaim without the lock.
- `ANALYZE` samples the table and updates `pg_statistic`, which is what the planner reads. A stale statistic is a wrong plan, which is the commonest cause of a sudden query regression after a bulk load.

**Autovacuum is on by default, and its defaults are tuned for small tables.** For a hot table under sustained write load, raise the aggressiveness per-table:

```sql
ALTER TABLE orders SET (
  autovacuum_vacuum_scale_factor   = 0.02,   -- vacuum at 2% dead, not 20%
  autovacuum_vacuum_threshold      = 50,
  autovacuum_analyze_scale_factor  = 0.01,
  autovacuum_vacuum_cost_delay     = 0       -- let it work, if the I/O budget allows
);
```

Then verify it is actually running:

```sql
SELECT relname, last_autovacuum, last_autoanalyze, n_dead_tup, autovacuum_count
  FROM pg_stat_user_tables ORDER BY n_dead_tup DESC;
```

`n_dead_tup` in the millions with a `last_autovacuum` from yesterday is the signature of bloat that is already costing you latency. Autovacuum being *enabled* and autovacuum being *keeping up* are different claims, and only the second is evidence.

**Wraparound is the one that ends in an outage.** A table approaching `autovacuum_freeze_max_age` (default 200 million transactions) forces an anti-wraparound vacuum, which is more aggressive and can be slowed by cost limits. Alert on `age(datfrozenxid)` per table before it becomes urgent:

```sql
SELECT relname, age(datfrozenxid) AS xid_age
  FROM pg_class WHERE relkind = 'r' ORDER BY xid_age DESC LIMIT 10;
```

## 3. Isolation levels and what each guarantees

PostgreSQL offers three, and the SQL standard's fourth is not available:

| Level | Dirty read | Non-repeatable read | Phantom read | Write skew |
|---|---|---|---|---|
| **Read Uncommitted** | — | — | — | Not implemented; behaves as Read Committed |
| **Read Committed** (default) | Prevented | **Possible** | **Possible** | **Possible** |
| **Repeatable Read** | Prevented | Prevented | **Prevented** (in PostgreSQL) | **Possible** |
| **Serializable** | Prevented | Prevented | Prevented | **Prevented** |

Two facts about PostgreSQL specifically, both of which surprise people who learned the standard table:

1. **Repeatable Read in PostgreSQL prevents phantoms**, which the SQL standard does not require. This is because it uses snapshot isolation rather than locking.
2. **Snapshot isolation permits write skew**, and Repeatable Read *is* snapshot isolation. Write skew is the anomaly that matters most in business code: two transactions read the same set, make disjoint writes that are individually valid, and together violate an invariant.

```sql
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT on_call_count FROM staff WHERE name = 'Alice';   -- 2
UPDATE staff SET on_call_count = on_call_count - 1 WHERE name = 'Alice';
COMMIT;
```

Run that concurrently from Alice and Bob, both with `on_call_count = 2`, and both succeed: each read a snapshot where the count was 2, each writes 1, and the table now says one doctor is on call. `SELECT ... FOR UPDATE` on the read fixes it (`transactions.md` §3).

```sql
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT 1 FROM staff WHERE name = 'Alice' FOR UPDATE;   -- lock the row first
UPDATE staff SET on_call_count = on_call_count - 1 WHERE name = 'Alice';
COMMIT;
```

The third transaction then blocks until the first commits, re-reads the row as committed, and aborts on the guard.

**Choose per transaction, not globally.** Read Committed is the right default for most work: it is faster, it fails earlier, and locks are held for less time. Use Repeatable Read when a transaction must see one consistent snapshot across several statements. Use Serializable when the invariant is a business rule that concurrent transactions must not be able to violate — and expect to handle serialization failures (SQLSTATE `40001`) by retrying the transaction.

**Version-dependent:** the exact anomaly guarantees of each level, and the serializable-failure retry ergonomics, have been refined across major versions. Verify the target server's major version rather than a remembered table (`RULEBOOK/PROBLEM-SOLVING.md` §5).

## 4. Row Level Security

`skills/database-engineering/references/schema-design.md` §6 covers policy design. The engine mechanics that determine whether a policy does anything:

```sql
ALTER TABLE invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE invoices FORCE  ROW LEVEL SECURITY;   -- critical, see below

CREATE POLICY tenant_isolation ON invoices
  FOR SELECT
  USING (tenant_id = current_setting('app.current_tenant', true)::uuid);

CREATE POLICY tenant_insert ON invoices
  FOR INSERT
  WITH CHECK (tenant_id = current_setting('app.current_tenant', true)::uuid);
```

- **`ENABLE` without `FORCE` does not apply to the table owner.** The default application role often owns what it created. `FORCE` is what makes the policy apply to the owner too — and the better fix is to not have the application role be the owner at all (§7).
- **`USING` filters existing rows; `WITH CHECK` validates new or changed rows.** An `INSERT` policy with only `USING` does not check the inserted row. A `DELETE` policy uses `USING`.
- **`current_setting('app.current_tenant', true)` must be set per transaction** — by the connection pool's session setup or the transaction's first statement. A missing setting with `true` returns `NULL`, and `NULL::uuid` in a policy comparison denies everything, which is the safe direction.
- **Multiple policies on one table for the same command combine with `OR`.** Two permissive `SELECT` policies are a union, so the more permissive one silently widens access. Restrictive policies combine with `AND`.
- **Superusers and roles with `BYPASSRLS` bypass everything.** That is what a service-role key is, and it is why one must never reach a client (`RULEBOOK/SECURITY.md` §12).
- **Test the denied path with a real session**, per operation, and capture the request and response (`RULEBOOK/SECURITY.md` §15).

## 5. The pooler: `pgbouncer` and connection limits

PostgreSQL forks a process per connection. `max_connections` is therefore a memory and process ceiling, and it is low by default (100). See `skills/backend/references/scalability.md` §4 for the multiplier arithmetic; the engine-side facts are:

```ini
; pgbouncer.ini
[databases]
appdb = host=127.0.0.1 port=5432 dbname=appdb pool_size=40

[pgbouncer]
listen_addr = 127.0.0.1
listen_port = 6432
auth_type = scram-sha-256
pool_mode = transaction          ; or session; see below
max_client_conn = 500            ; clients are cheap; server connections are not
default_pool_size = 40
reserve_pool_size = 5
server_idle_timeout = 60
```

| `pool_mode` | Holds a server connection | Breaks |
|---|---|---|
| `session` | For the client's whole session | Prepared statements, `SET`, advisory locks held across transactions |
| `transaction` | For one transaction | Session-level state: `SET`, `DISCARD ALL`-dependent state, **prepared statements** |
| `statement` | For one statement | Multi-statement transactions — effectively unusable with most drivers |

**`transaction` mode is the normal production choice, and it breaks prepared statements.** Drivers that use named prepared statements (the `node-postgres` default is unnamed; some configurations and several ORMs use named) will fail with `prepared statement "s0" does not exist`. Either disable prepared statements on the client, or use `pgbouncer` 1.21+ with `max_prepared_statements` set (since 1.24.0 it is enabled by default at 200). Verify against the deployed `pgbouncer` version before relying on the newer behaviour — this is version-dependent.

- **Never put a pooler in front of the migration runner** without checking lock semantics; DDL wants a session-mode connection.
- **`server_idle_timeout` discards idle server connections**, which keeps the pool cycling correctly.
- **Alert on `max_client_conn` being reached**, because the failure is at the client's connection, not the server's pool.

## 6. `EXPLAIN` and reading a plan

`EXPLAIN` shows the plan; `EXPLAIN ANALYZE` runs it and shows what actually happened.

```sql
EXPLAIN (ANALYZE, BUFFERS, SETTINGS)
SELECT c.id, sum(oi.qty)
  FROM customers c
  JOIN orders o       ON o.customer_id = c.id
  JOIN order_items oi ON oi.order_id = o.id
 WHERE c.created_at > now() - interval '90 days'
 GROUP BY c.id;
```

Read it **bottom-up**, and read four things in order:

**The node with the largest `actual time`** — that is where the query spends its time, and it is usually not the node at the top.

**`rows` versus `rows removed by filter`** — a Filter step that estimates 1 row and returns 414 means the planner's estimate is wrong by two orders of magnitude. A bad estimate is the cause of most bad plans.

**`loops` on the inner side of a nested loop** — `loops: 414` means that node ran 414 times, and its per-loop cost is multiplied by it. This is what N+1 looks like in a plan.

**`Seq Scan` on a large table** — not always wrong (a query returning 80% of a table should use one), but on a table with a selective predicate it is the finding.

```text
Limit  (cost=... rows=1) (actual time=812.4..812.4 rows=1 loops=1)
  ->  Nested Loop  (actual time=811.9..812.3 rows=414 loops=1)
        ->  Seq Scan on customers c  (actual time=0.02..19.1 rows=3311 loops=1)
              Filter: (created_at > ...)
              Rows Removed by Filter: 66889          ← estimate was wrong here
        ->  Index Scan using orders_customer_id_idx on orders o
              (actual time=0.19..0.21 rows=0 loops=3311)   ← ran 3311 times
```

That plan's cost is `3311 loops × index probe`, and the shape comes from customers returning 3311 rows instead of the 1 estimated.

Two more flags worth knowing:

- **`BUFFERS`** separates shared buffers hit from disk read. High `read` counts mean the working set does not fit in memory.
- **`SETTINGS`** (12+) prints the non-default settings in effect, which is how you discover that `work_mem` or `enable_seqscan` differs from what you assumed. (Absent from PostgreSQL 11's option list; present from 12 — do not assume it on older servers.)

**Run `EXPLAIN ANALYZE` on production-shaped data with production-shaped statistics, or do not draw conclusions.** A plan on a 200-row development table tells you nothing about the 40 M row one. `ANALYZE` the table first.

## 7. Planner estimates

The planner is cost-based and its estimates come from `pg_statistic` — sampled, generalized, and maintained by `ANALYZE`. When an estimate is wrong, the plan is wrong.

| Cause | Symptom | Fix |
|---|---|---|
| **Stale statistics** | Estimate 1 row, actual 414 | `ANALYZE`; raise `autovacuum_analyze_scale_factor` for the table |
| **Correlated columns** | Estimates two predicates independently, assumes independence | Extended statistics: `CREATE STATISTICS ... (dependencies, ndistinct)` or `(mcv)` |
| **A function on an indexed column** | `WHERE lower(email) = $1` does not use the index on `email` | An expression index: `CREATE INDEX ON users (lower(email))` |
| **A type mismatch** | `WHERE varchar_col = 5` forces a cast and an index scan off | Match the parameter type to the column |
| **A small `work_mem`** | A sort spills to disk, or the planner prefers a nested loop over a hash join | Raise `work_mem` for the query (carefully — it is per sort node) |
| **An `OFFSET 10000`** | The engine scans and discards 10000 rows | Keyset/cursor pagination (`api-design.md` §6) |

Extended statistics are the one most often missing:

```sql
CREATE STATISTICS stat_city_country (dependencies, ndistinct) ON city, country FROM addresses;
ANALYZE addresses;
```

This is version-dependent in its available options: only `dependencies`, `ndistinct`, and `mcv` exist (`dependencies`/`ndistinct` since 10, `mcv` since 12). Verify the server version before using a specific statistic kind.

## 8. Roles and least privilege

`RULEBOOK/SECURITY.md` §12 requires it. In practice:

```sql
-- Migration role: owns the schema, used only by the migration runner
CREATE ROLE app_owner  LOGIN PASSWORD '...' NOSUPERUSER;

-- Application role: the one the service connects as, every day
CREATE ROLE app_rw     LOGIN PASSWORD '...' NOSUPERUSER NOBYPASSRLS;

-- Read-only role: reporting and the admin console
CREATE ROLE app_ro     LOGIN PASSWORD '...' NOSUPERUSER NOBYPASSRLS;

GRANT USAGE ON SCHEMA public TO app_rw, app_ro;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO app_rw;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO app_ro;

-- The service that owns the tables is not the service that runs every day.
ALTER TABLE invoices OWNER TO app_owner;
```

The rules:

- **The application connects as `app_rw`, which does not own the tables.** `app_rw` therefore cannot `ALTER`, `DROP`, or `TRUNCATE` them, and RLS applies to it without `FORCE`.
- **No DDL at runtime.** Migrations run as `app_owner`, as a separate step, not as part of the service's startup.
- **Grant on new tables explicitly** (or set `ALTER DEFAULT PRIVILEGES` for the migration role), or the next table is invisible to the application.
- **No `SUPERUSER`, no `BYPASSRLS` for the application role.** Ever.
- **Credentials from the secret store**, with a rotation story (`RULEBOOK/SECURITY.md` §7, §13).

## 9. Backups with a tested restore

A backup is a hypothesis until it has been restored. The rulebook requires the restore path be tested, not written down (`RULEBOOK/SECURITY.md` §12, `RULEBOOK/DELIVERY-STANDARDS.md` §5).

```bash
# Logical backup — portable, slow, can restore a single table
pg_dump -Fc -d "$DATABASE_URL" -f backup_$(date +%Y%m%d).dump

# Restore, verified, on a scratch instance
pg_restore -d "$RESTORE_TARGET" backup_20261201.dump
psql "$RESTORE_TARGET" -c "SELECT count(*) FROM orders;"      # the number you expected
```

| Method | Recovers to | Cost | Use |
|---|---|---|---|
| `pg_dump` / `pg_dumpall` | Any point you took one | Slow on large databases; blocks nothing | Portability, single-table restore |
| WAL archiving + PITR | Any second within retention | Continuous archiving; a recovery target config | Real recovery-point objectives |
| Filesystem snapshot | Any moment | Fast; must be consistent | Base backup + WAL for replay |

What "tested" means concretely:

1. **A restore is run, on a schedule, to a scratch instance.** Quarterly is not a restore path; it is a plan to discover a problem later.
2. **The restored data is verified** — row counts on the critical tables, a known row present, a checksum.
3. **The recovery time is measured**, because the number you quote to the Owner is the one you measured.
4. **Backups are encrypted and access-controlled.** An unencrypted backup in a bucket is the whole database in a bucket (`RULEBOOK/SECURITY.md` §12).
5. **A migration's down path is exercised against a restored copy** before it runs in production (`migrations.md` §2).

## 10. Reference URLs

| Technology | Reference |
|---|---|
| MVCC introduction | https://www.postgresql.org/docs/current/mvcc.html |
| Routine vacuuming | https://www.postgresql.org/docs/current/routine-vacuuming.html |
| Transaction isolation | https://www.postgresql.org/docs/current/transaction-iso.html |
| `EXPLAIN` | https://www.postgresql.org/docs/current/using-explain.html |
| Statistics and planner | https://www.postgresql.org/docs/current/planner-stats.html |
| Row Level Security | https://www.postgresql.org/docs/current/ddl-rowsecurity.html |
| Roles and privileges | https://www.postgresql.org/docs/current/user-manag.html |
| Backup and restore | https://www.postgresql.org/docs/current/backup.html |
| pgBouncer | https://www.pgbouncer.org/config.html |

## 11. Review checklist

- [ ] Dead-tuple bloat is measured per table (`n_dead_tup`, `last_autovacuum`) on every table under sustained write load.
- [ ] `xid` age is alerted on before anti-wraparound becomes urgent.
- [ ] No transaction is open for longer than a request needs; long-running transactions are caught in review.
- [ ] The isolation level is chosen per transaction and stated, not inherited.
- [ ] Any invariant that concurrent transactions could violate is protected by `FOR UPDATE`, a constraint, or Serializable.
- [ ] `EXPLAIN (ANALYZE, BUFFERS, SETTINGS)` was run before and after any index or query change, on production-shaped data.
- [ ] Planner estimates were checked against actuals wherever a plan looked wrong.
- [ ] RLS policies are `FORCE`d or the application role is not the owner, and the denied path is tested per operation.
- [ ] The connection count across every process fits inside `max_connections`, with a pooler sized for it.
- [ ] `transaction`-mode pooler breakage (prepared statements, `SET`) has been checked against the driver and the pooler version.
- [ ] The application role has no DDL rights and is not the table owner.
- [ ] A restore has been run to a scratch instance, verified by row count, and timed.

## Related documents

| Document | Relationship |
|---|---|
| `skills/database-engineering/references/schema-design.md` | The tables, the constraints, the access patterns, RLS policy design |
| `skills/database-engineering/references/transactions.md` | §3 isolation anomalies and write skew in application code |
| `skills/database-engineering/references/indexing.md` | Reading a plan to choose an index; the write cost of adding one |
| `skills/database-engineering/references/migrations.md` | §7 roles — the migration role is the DDL role |
| `skills/backend/references/scalability.md` | §4 the pool multiplier this document's connection ceiling sits in |
| `RULEBOOK/SECURITY.md` | §12 least privilege, parameterization, RLS, backups |

## Failure modes

- **A `psql` session with an `BEGIN` left open for hours**, pinning every dead version and growing the table's bloat all afternoon.
- **`VACUUM FULL` on a production table**, taking an `ACCESS EXCLUSIVE` lock for the duration of the rewrite.
- **Autovacuum assumed to be working** because it is enabled, while `n_dead_tup` is in the millions.
- **Anti-wraparound vacuum arriving unannounced**, because nobody alerted on `age(datfrozenxid)`.
- **Read Committed assumed to prevent phantoms**, so an invariant is violated by a concurrent insert.
- **Repeatable Read assumed to prevent write skew** — it is snapshot isolation, and snapshot isolation permits it.
- **Serializable used with no retry handler**, so SQLSTATE `40001` surfaces as a 500 to the user.
- **`ENABLE ROW LEVEL SECURITY` without `FORCE`, on tables the application role owns**, so the policy applies to nobody.
- **Two permissive `SELECT` policies**, unioned, silently widening access to the more permissive one.
- **A pooler in transaction mode with named prepared statements**, failing only under concurrency.
- **A plan read top-down**, so the 3311-loop inner node is never noticed.
- **`EXPLAIN` on a 200-row development table** used to justify a production index decision.
- **A query changed on intuition**, with no plan before and no plan after.
- **The application role owning the tables**, so it can `DROP` them at runtime and RLS needs `FORCE`.
- **A backup nobody has restored**, discovered during the one recovery that mattered.