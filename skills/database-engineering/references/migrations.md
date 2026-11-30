# Migrations

A migration is a change to a live system's data and structure. Almost everything that makes it dangerous comes from one fact: **the running application and the new schema must coexist for the length of the deploy.** A migration is not a script you run; it is a transition you sequence.

`skills/database-engineering/references/schema-design.md` §3 step 8 requires every schema change to have a forward and reverse path. This document is how.

## 1. Two properties, always

| Property | Meaning | Test |
|---|---|---|
| **Reversible** | A `down` path exists and has been executed | It was run, not written |
| **Compatible** | Compatible with the code that is *currently running* and the code that is *about to* | Both versions were exercised against it |

A migration that is reversible but not compatible causes an outage. A migration that is compatible but irreversible is a one-way door. Both are required, and neither substitutes for the other.

## 2. Expand / contract

The core technique. Never change a column's meaning in one step; change it in three, with the running code working at every point.

```text
Goal: rename users.name → users.display_name

Expand:
  A. ADD COLUMN display_name text;                     (nullable, old code unaffected)

Backfill:
  B. UPDATE users SET display_name = name WHERE display_name IS NULL;
     -- in batches, with the data migration review (§6)

Contract:
  C. dual-write in code, then stop writing name, then NOT NULL, then
     DROP COLUMN name
```

**The rename sequence in full, in order:**

```sql
-- 1. Add the new column. Old code ignores it; new code can read it.
ALTER TABLE users ADD COLUMN display_name text;

-- 2. Dual-write: the application writes BOTH columns for one release.
--    Old readers read name; new readers read display_name. Both are correct.
--    (This is application code, not DDL.)

-- 3. Backfill. Batched, so it does not hold one transaction open for an hour
--    and so it does not bloat the table beyond what autovacuum can keep up with.
UPDATE users SET display_name = name
  WHERE display_name IS NULL AND id BETWEEN $1 AND $1 + 4999;

-- 4. Backfill the stragglers, and confirm none remain.
UPDATE users SET display_name = name
  WHERE display_name IS NULL AND name IS NOT NULL;
-- SELECT count(*) FROM users WHERE display_name IS NULL AND name IS NOT NULL;  -- must be 0

-- 5. Set NOT NULL as a VALIDATED constraint, not a table rewrite (see §5).
ALTER TABLE users ALTER COLUMN display_name SET NOT NULL;

-- 6. Deploy code that reads and writes only display_name.

-- 7. Contract: drop the old column — only after nothing reads it.
ALTER TABLE users DROP COLUMN name;
```

Each numbered step is a separate deploy. The commonest failure is collapsing 1–4 into one migration, which is exactly the case `skills/backend/references/python-backends.md` §7 shows as an outage.

**The reverse path is the inverse, in reverse order** — and steps 1–4 have a cheap reverse (drop the new column), while step 7 has an expensive one (restoring the dropped data). Decide before you drop.

## 3. Forward and reverse, every time

The migration framework's `up`/`down` pair is not a formality:

- **A `down` that is a no-op is not a reverse path.** `down: async () => {}` is a lie the tool lets you tell.
- **A reverse that loses data is irreversible in practice.** Dropping a column's `down` cannot restore data that was in it. Say so, in the migration, where the next engineer reads it.
- **Run the `down` in a rehearsal environment before running the `up` in production.** The delivery evidence for a migration is forward *and* reverse executed, with timing (`RULEBOOK/DELIVERY-STANDARDS.md` §5).
- **A reverse that itself takes locks** (a `DROP COLUMN` reverses only by `ADD COLUMN`, which is instant and loses data) — know which direction is cheap.

## 4. Lock risk and long DDL

DDL takes locks. The ones that matter:

| Statement | Lock | Blocks reads/writes? | Note |
|---|---|---|---|
| `ADD COLUMN` (nullable, no default) | `ACCESS EXCLUSIVE`, momentary | Briefly — waits for existing queries, then held briefly | Safe on a live table; the metadata-only change is fast |
| `ADD COLUMN ... DEFAULT <non-volatile>` | momentary since PG 11 | Briefly | PG 11+ avoids the rewrite for constant defaults — **version-dependent**, verify |
| `CREATE INDEX` (not `CONCURRENTLY`) | `SHARE` | **Blocks all writes** for the index duration | Use `CONCURRENTLY` on any live table (§5) |
| `CREATE INDEX CONCURRENTLY` | weaker, takes twice | No | Slower, can fail and leave an `INVALID` index |
| `ALTER COLUMN TYPE` | `ACCESS EXCLUSIVE` + **full table rewrite** | Yes, for the rewrite | The add/dual-write/drop sequence avoids this entirely |
| `DROP COLUMN` | `ACCESS EXCLUSIVE` | Briefly; drops the column from every query referencing it | Breaks running code that selects it |
| `ADD CONSTRAINT ... CHECK` without `NOT VALID` | `SHARE ROW EXCLUSIVE` + **full table scan under `ACCESS EXCLUSIVE`** | Yes | Use the two-step form (§5) |
| `ALTER TABLE ... SET NOT NULL` (pre-PG 12) | full scan / rewrite | Yes | PG 12+ can use a validated `CHECK ... NOT VALID` — **version-dependent** |

The rule behind the table: **an `ACCESS EXCLUSIVE` lock is only safe when the operation is metadata-only and fast.** Anything that scans, rewrites, or builds waits behind long-running queries and then holds them out. Set `lock_timeout` and `statement_timeout` before running DDL on a live database:

```sql
SET lock_timeout = '3s';       -- fail fast rather than queue behind a long query
SET statement_timeout = '30s';
-- ... DDL ...
```

Failing fast is better: a migration that fails to acquire the lock can be retried; one that queues for ten minutes behind a report has already blocked the reports' readers.

## 5. The three live-table operations to get right

### Index creation

```sql
CREATE INDEX CONCURRENTLY idx_orders_customer_id ON orders (customer_id);
```

- It does not block writes.
- It takes longer and does more I/O than a plain `CREATE INDEX`.
- **It can fail** and leave an invalid index behind: `SELECT * FROM pg_index WHERE NOT indisvalid;` and `DROP INDEX CONCURRENTLY` the invalid ones, then retry.
- **It cannot run inside a transaction.** The migration framework must not wrap it in one — in Drizzle/Prisma/Alembic/Django, split it into its own non-transactional migration.

### Constraint validation on existing rows

```sql
-- Bad: one step, holds ACCESS EXCLUSIVE while scanning the whole table
ALTER TABLE orders ADD CONSTRAINT orders_total_positive CHECK (total >= 0);

-- Good: two steps. The first is metadata-only; the second scans under a
-- weaker lock and does not block reads or writes of existing rows.
ALTER TABLE orders ADD CONSTRAINT orders_total_positive
  CHECK (total >= 0) NOT VALID;                    -- existing rows not checked
ALTER TABLE orders VALIDATE CONSTRAINT orders_total_positive;   -- SHARE UPDATE EXCLUSIVE
```

`NOT VALID` applies the constraint to new and updated rows immediately and defers the scan. `VALIDATE CONSTRAINT` then checks the existing rows under a lock that does not block `INSERT`, `UPDATE`, or `DELETE`.

This is also the safe way to add `NOT NULL`, and it is how you add a foreign key on a large table:

```sql
ALTER TABLE order_items ADD CONSTRAINT order_items_order_fk
  FOREIGN KEY (order_id) REFERENCES orders (id) NOT VALID;
ALTER TABLE order_items VALIDATE CONSTRAINT order_items_order_fk;
```

### Adding a column to a large table

```sql
ALTER TABLE big_table ADD COLUMN status text;                       -- safe, nullable
ALTER TABLE big_table ADD COLUMN status text DEFAULT 'pending';     -- PG 11+: metadata-only
ALTER TABLE big_table ADD COLUMN status text DEFAULT gen_random_uuid();  -- volatile: rewrite!
```

**A volatile default forces a table rewrite.** `gen_random_uuid()`, `now()`, and `nextval` are volatile in this sense; a constant is not. Version-dependent — the "constant default avoids the rewrite" behaviour arrived in PG 11. Verify the server version before relying on it.

## 6. Schema migration versus data migration

They fail differently and must be treated differently.

| | Schema migration | Data migration (backfill) |
|---|---|---|
| **Duration** | Milliseconds to seconds | Minutes to hours |
| **Failure mode** | Lock timeout, blocked queries | Partial completion, then what? |
| **Idempotency** | Usually inherent (`ADD COLUMN` twice fails loudly) | **Must be designed** — a re-run must not double-apply |
| **Concurrency with writes** | Lock-based | Must tolerate concurrent writes to the rows it touches |
| **Rehearsal** | On a copy of the schema | On a copy of the **data**, with the volume |

A backfill that is not idempotent is the single most expensive migration defect, because the natural response to "it failed halfway" is "run it again", and the second run double-applies.

```sql
-- Bad: not idempotent. A re-run increments twice.
UPDATE accounts SET balance = balance + 100 WHERE origin = 'legacy';

-- Good: idempotent by construction. The guard is the uniqueness of the work.
INSERT INTO backfill_log (entity_id, step)
SELECT id, 'grant_100' FROM accounts WHERE origin = 'legacy'
ON CONFLICT (entity_id, step) DO NOTHING;          -- the re-run does nothing

UPDATE accounts SET balance = balance + 100
 WHERE origin = 'legacy'
   AND EXISTS (SELECT 1 FROM backfill_log l
                WHERE l.entity_id = accounts.id AND l.step = 'grant_100');
```

**Batch it.** A single `UPDATE` over 40 M rows is one transaction, one lock, one WAL burst, and one bloat event that autovacuum will be chasing for a day. Batch by primary key range, with a pause, and commit per batch:

```sql
-- Each batch is its own transaction; progress is durable.
UPDATE accounts SET normalized_email = lower(email)
  WHERE id BETWEEN $1 AND $1 + 4999
    AND normalized_email IS DISTINCT FROM lower(email);
```

And **run it as a separate step from the schema change**, with its own deploy, its own monitoring, and its own rollback semantics — a backfill cannot be rolled back by dropping a column.

## 7. Multi-instance ordering

With more than one application instance there is no single "deploy":

```text
t0      Migration runs                 (schema is now v2)
t0+2s   Instance A restarts on v2 code
t0+8s   Instance B still serving v1 code   ← v1 code against a v2 schema
t0+20s  Instance B restarts on v2 code
```

So the migration must be compatible with **v1 and v2 simultaneously** — which is exactly the expand/contract discipline of §2, and exactly why the single-step rename fails. The database is not versioned with the code; it is versioned with the *set* of code versions that are live.

Two further consequences:

- **The migration runner must be a single instance.** Two runners executing the same migration concurrently is a lock-wait or a duplicate-application, and the frameworks' advisory locks help only if you do not disable them.
- **Roll back the code, not the database, when you can.** Reverting a deploy is one command; reverting a migration that has accepted writes is a data reconstruction. Prefer: deploy new code, discover it is wrong, revert code, leave the compatible schema in place, remove the schema later.

## 8. The authority gate

`RULEBOOK/CORE.md` §4.2 lists these as Level 3 — **explicit human approval before execution**:

> Significant database restructuring — schema changes with data migration, table splits, or anything requiring a backfill.
> Irreversible operations — destructive migrations, credential rotation that can break live clients, deletions...

So any migration that:

- **moves, transforms, or backfills existing rows**,
- **drops a column or a table**,
- **adds a constraint that existing data might violate**,
- **changes a column's type**, or
- **cannot be cleanly reversed**,

is a Level 3 decision. Present the plan, the timing on a production-sized copy, the rollback and what it loses, and the rehearsal result. Then execute.

The Level 1 case is real and common: `ADD COLUMN nullable text` on a small table, with a `down` that drops it, on code that ignores it. That is autonomous. The test from `RULEBOOK/CORE.md` §4.3: *if this is wrong, is it wrong in a way I can fix in minutes, days, or never?* A dropped column is "never". A nullable column is "minutes".

## 9. Review checklist

- [ ] The forward and reverse paths both exist, and the reverse has been **executed** on a copy.
- [ ] The migration is compatible with the code version currently running and the one being deployed.
- [ ] Any rename went through add → dual-write → backfill → switch → drop, as separate deploys.
- [ ] Indexes on live tables are `CONCURRENTLY` and outside a transaction.
- [ ] Constraints and foreign keys on existing data are `NOT VALID` then `VALIDATE CONSTRAINT`.
- [ ] No volatile column default on a large table; the version's rewrite behaviour was checked.
- [ ] `lock_timeout` and `statement_timeout` are set before any DDL on a live database.
- [ ] Any data migration is batched, idempotent by construction, and tolerant of concurrent writes.
- [ ] The data migration's scale is known — a rehearsal on a production-sized copy, with timing.
- [ ] Only one migration runner is active.
- [ ] The Level 3 gate was cleared for anything with data, a drop, or a type change.
- [ ] The delivery evidence is forward and reverse executed, with timing and row counts.

## Related documents

| Document | Relationship |
|---|---|
| `skills/database-engineering/references/schema-design.md` | §3 step 8 — plan the migration as part of the design; §4 constraints |
| `skills/database-engineering/references/postgresql.md` | §2 bloat from long backfills; §4 lock table; §8 the migration role |
| `skills/database-engineering/references/indexing.md` | §4 `CREATE INDEX CONCURRENTLY` in full |
| `skills/backend/references/python-backends.md` | §7 deployment ordering — the same discipline from the application side |
| `skills/backend/references/background-jobs.md` | §3 idempotency — a batched backfill is a job |
| `RULEBOOK/CORE.md` | §4.2 the Level 3 gate for migrations with data |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §5 the migration evidence this document's checklist produces |

## Failure modes

- **A rename in one step**, so between the migration and the code deploy, the running code writes to a column that no longer exists.
- **A `down` that is a no-op**, discovered during the one rollback that mattered.
- **A `DROP COLUMN` treated as reversible**, so the data in it is gone and the reverse is a blank column.
- **`CREATE INDEX` without `CONCURRENTLY`** on a live table, blocking every write for the build.
- **`CREATE INDEX CONCURRENTLY` inside a transaction**, which the database refuses or the framework silently rewraps.
- **An `INVALID` index left behind by a failed concurrent build**, never queried, silently costing writes.
- **A `CHECK` constraint added without `NOT VALID`**, scanning the table under an exclusive lock.
- **A volatile column default on a 40 M row table**, forcing a rewrite nobody measured.
- **No `lock_timeout`**, so the migration queues behind a ten-minute report and takes the report's readers with it.
- **A backfill that is not idempotent**, so the recovery run double-applies it.
- **One transaction over 40 M rows**, producing a WAL burst, a bloat event, and a lock held for the duration.
- **A data migration bundled into the schema migration**, so there is no separate deploy, no separate rollback, and no rehearsal on real volume.
- **Two instances running the same migration** because the runner is not single.
- **A migration that requires the code to be deployed first**, during a rolling deploy where the old code is still live.
- **The Level 3 gate skipped** because the change "looked small" — it dropped a column, and dropped columns are never.
- **A rollback that was written but never run**, so the first attempt is in production, under pressure, at 3am.