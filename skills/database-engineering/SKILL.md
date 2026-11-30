---
name: database-engineering
description: Use when designing, changing, or reviewing the data layer — schema and entity modelling, constraints, indexes, migrations, transactions, isolation, PostgreSQL and Redis behaviour, ORM choice and N+1. Also use when a schema change must reach live data, a query is slow, a deadlock or write-skew appeared, or a cache needs an invalidation story.
---

# Database Engineering

## 1. Skill identity and objective

This skill owns **what the data store must be, how it changes, and how it is reached**: schema design, engine behaviour, migrations, indexes, transactions, and the point at which a cache becomes a second source of truth. It does not cover language syntax or HTTP contract design — those live in `skills/backend/` and the language skills.

The governing rule:

> **Schema design is a design activity, not a migration activity.**

A schema written as the accidental by-product of writing queries is a schema whose relationships are implicit in query code, which nobody can review and nobody can change safely. The entities, their relationships, their constraints, and their access patterns are decided first, in a document, before the first `CREATE TABLE` (`references/schema-design.md` §3).

The boundary with `skills/backend/` is the cleanest line in the system: **backend owns the boundary, this skill owns what is on the other side of it.** A route handler validates a request; this skill governs what the resulting query does, what it locks, what it costs, and how the schema it writes changes tomorrow.

## 2. Activation conditions

Load this skill when the work involves any of:

- Tables, entities, relationships, constraints, or ownership (`references/schema-design.md`).
- Engine behaviour: MVCC, vacuum, isolation levels, plans, roles, backups (`references/postgresql.md`).
- A schema change, a backfill, a rename, or a constraint against live data (`references/migrations.md`).
- Slow queries, index choice, or write amplification (`references/indexing.md`).
- Concurrent writes, money, invariants, deadlocks, or an outbox (`references/transactions.md`).
- Caching, rate limiting, counters, sessions, or locks in Redis (`references/redis.md`).
- ORM choice, N+1, generated migrations, or dropping to raw SQL (`references/orm-patterns.md`).

Do not load the whole skill for a task that touches one of these. Adding an index to one column is `references/indexing.md` plus the relevant RULEBOOK documents, not eight references (`RULEBOOK/CORE.md` §2.2).

## 3. Engineering principles

1. **The database is the last line of defence.** Application code has bugs, races, and operators with `psql` access; a `CHECK` constraint does not (`references/schema-design.md` §4).
2. **Constraints before indexes.** A constraint states an invariant; an index serves a query. An index cannot enforce a constraint, and a constraint is not an index (`references/schema-design.md` §5).
3. **Schema changes are expand/contract, forward and reverse.** A rename deployed before its code is an outage, and a migration without a `down` path is a one-way door (`references/migrations.md`).
4. **Every index is justified by a query, and has a write cost.** Write amplification is paid on every `INSERT`, and a wrong index misleads the planner as much as a missing one (`references/indexing.md` §1).
5. **Transactions are short, ordered, and contain no I/O.** A held lock is a queue of blocked requests; an external call inside a transaction can fail and leave it unable to roll back (`references/transactions.md` §5).
6. **An unmeasured query is not a query.** `EXPLAIN` before adding an index, before composite column order, and before dropping to raw SQL (`references/postgresql.md` §6).
7. **A cache is a second source of truth the moment it exists.** A TTL is a staleness budget you are granting silently (`references/redis.md` §5).

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Modelling | Entities, relationships, cardinality, and ownership stated in a design record before DDL; normalisation decided by the limit, not by habit |
| Constraints | Every invariant the data must obey expressed as `NOT NULL`, `UNIQUE`, `CHECK`, `FOREIGN KEY`, or a trigger — not deferred to application code |
| Indexing | Each index traced to a real access pattern, confirmed with `EXPLAIN`, with its write cost named |
| Migrations | Expand/contract sequencing, forward and reverse both executed, lock risk assessed, compatibility with the running code proven |
| Transactions | Isolation level chosen per risk, locks held for the shortest possible span, no external call inside, deadlock ordering defined |
| Engine | MVCC and vacuum understood, autovacuum verified, pooler in front of the database, roles least-privilege |
| Caching | Namespaced, versioned keys; TTL set at write time; an invalidation rule that can be reasoned about |
| Authorization | Row-level security **or** enforced application-level ownership — a chosen model, tested with a real session |
| Authority | Data migrations and restructurings are Level 3 (`RULEBOOK/CORE.md` §4.2) |

## 5. Decision-making guidance

The first decision is whether the change is a design change at all.

| Symptom | Correct answer |
|---|---|
| "The queries are awkward, let's add a JSON column" | Not until the access pattern is stated and the loss of constraints and index support is priced. |
| "Add an index to be safe" | No. Name the query, then `EXPLAIN` it, then index for what the plan shows (`references/indexing.md` §10). |
| "We'll enforce this in the service layer" | Not for an invariant concurrent writers can violate. The database is the last line of defence (§3.1). |
| "RLS or application checks?" | Either, chosen deliberately and documented — two half-mechanisms is the answer that fails (`references/schema-design.md` §6). |
| "The ORM generates migrations, so ship them" | Not until a human has read the generated SQL on every path that touches production data (`references/orm-patterns.md` §5). |
| "Add Redis in front of the hot read" | Not until the read is measured, repeated, and expensive, and the invalidation can be reasoned about correctly (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3). |
| "Shard it" | Not while a single instance with a proper index is untested. Partitioning is a last resort (`references/postgresql.md`). |

Then the mechanism decisions — engine, index type, isolation level, cache policy, ORM — are Level 2: investigate, recommend, state the trade-off, proceed, record it (`RULEBOOK/DECISION-MAKING.md` §5).

## 6. Native language/framework capabilities

- **PostgreSQL** — MVCC and its cost, `VACUUM`/`ANALYZE` and autovacuum, isolation levels and the anomalies each permits, `SELECT ... FOR UPDATE`, deadlocks, savepoints, the outbox pattern (`references/postgresql.md`, `references/transactions.md`).
- **Indexes** — B-tree vs the others, composite column order, `INCLUDE` covering indexes, partial and unique constraints, write amplification, bloat and reindexing (`references/indexing.md`).
- **Migrations** — expand/contract, forward and reverse, lock risk and long DDL, the three live-table operations, schema vs data migration, multi-instance ordering (`references/migrations.md`).
- **Redis** — persistence and durability, eviction policies, key and TTL design, cache-aside vs write-through, invalidation correctness, distributed locks, pooling (`references/redis.md`).
- **ORMs** — Drizzle, Prisma, SQLAlchemy: `include`/`select` discipline, transactions through the ORM, the leaky abstraction and when to drop to SQL with bound parameters (`references/orm-patterns.md`).
- **Poolers and access** — `pgbouncer` and connection limits, roles and least privilege, backups with a tested restore (`references/postgresql.md` §5, §7, §9).

## 7. Recommended implementation patterns

- **The design procedure before DDL:** name the entities and their real relationships, the access patterns that must be fast, the invariants, the ownership, and the growth path — and write down the reasoning for each non-obvious choice (`references/schema-design.md` §3).
- **Constraints as the schema's assertions.** Every rule the data must obey is enforced where the data lives (`references/schema-design.md` §4)).
- **Expand/contract for every live change.** Add, backfill in batches, dual-write, constrain, then drop — each step a separate deploy (`references/migrations.md` §2)).
- **`EXPLAIN` before and after.** The actual plans, with the method stated, are the evidence for a query change (`references/postgresql.md` §6)).
- **Short transactions with a defined lock order**, and no I/O inside them; the outbox pattern when a write must reach another system (`references/transactions.md` §5, §7)).
- **Cache-aside with an invalidation rule that can be written down** — namespaced, versioned keys with TTL set at write time (`references/redis.md` §4–§6)).
- **Read the generated SQL on a hot path** rather than trusting the ORM's abstraction (`references/orm-patterns.md` §8)).

## 8. Anti-patterns

- **A relationship that exists only in query code** — no foreign key, so nothing enforces it and nothing documents it.
- **An invariant deferred to application code**, then violated by the first concurrent writer:

```sql
-- Bad: "the service checks stock before selling"
CREATE TABLE orders (id bigint PRIMARY KEY, qty int NOT NULL);   -- no CHECK, no constraint on stock

-- Good: the database enforces what the data must satisfy
ALTER TABLE orders ADD CONSTRAINT orders_qty_positive CHECK (qty > 0);
ALTER TABLE orders ADD CONSTRAINT fk_orders_product
  FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT;
```

- **An index added to "be safe"** — doubling write cost and misleading the planner on a query that never runs.
- **A single-step rename against a live table**:

```sql
-- Bad: one migration, deployed as one step
ALTER TABLE users RENAME COLUMN name TO display_name;   -- the running code writes to `name`
```

- **A transaction holding a lock across an HTTP call**, so a slow provider becomes a table-wide outage.
- **A `down` that is a no-op** — `down: async () => {}` is a lie the tool lets you tell (`references/migrations.md` §3)).
- **RLS enabled and never tested**, with `USING (true)` still in the policy file.
- **A cache with no invalidation story**, so the second source of truth is silently wrong.
- **The application role owning the tables**, so `FORCE ROW LEVEL SECURITY` has nothing to force.
- **A backup nobody has restored**, discovered during the one recovery that mattered.

## 9. Good and bad examples

### Bad — implicit modelling, one-step migration, unmeasured query

```sql
-- Bad: the schema has no stated design, and the change is one irreversible step
CREATE TABLE users (
  id serial PRIMARY KEY,
  name text,                       -- will become display_name; nothing records why
  email text                       -- no UNIQUE, no NOT NULL, no index
);

ALTER TABLE users RENAME COLUMN name TO display_name;   -- old code is still writing `name`
```

Two design defects (no uniqueness invariant, no access pattern behind the change), one deployment defect (a rename the running code cannot tolerate), and no reverse path.

### Good — designed constraints, expand/contract, measured access

```sql
-- 1. Add the new column. Old code ignores it; new code can read it.
ALTER TABLE users ADD COLUMN display_name text;

-- 2. Dual-write from the application for one release: both columns are correct.

-- 3. Backfill, batched, so no transaction stays open for an hour.
UPDATE users SET display_name = name
  WHERE display_name IS NULL AND id BETWEEN $1 AND $1 + 4999;
-- SELECT count(*) FROM users WHERE display_name IS NULL AND name IS NOT NULL;  -- must be 0

-- 4. Constrain as a validated constraint, not a table rewrite.
ALTER TABLE users ALTER COLUMN display_name SET NOT NULL;

-- 5. Deploy code that reads and writes only display_name.

-- 6. Contract: drop the old column — only after nothing reads it.
ALTER TABLE users DROP COLUMN name;
```

Each numbered step is a separate deploy, and the reverse of steps 1–4 is cheap (drop the new column) while the reverse of step 6 is expensive (restoring dropped data) — decided before the drop (`references/migrations.md` §2–§3)).

## 10. Performance considerations

- **Write amplification is the price of an index.** Count the indexes on a write-heavy table and ask what each one buys (`references/indexing.md` §8)).
- **Read the plan, not the intuition.** `EXPLAIN (ANALYZE, BUFFERS)` before and after; a nested loop over a million rows is a plan problem, not a tuning problem (`references/postgresql.md` §6)).
- **N+1 is a query-shape defect.** It is invisible in development and a plateau in production (`references/orm-patterns.md` §2)).
- **Vacuum and bloat are slow failures.** A table nobody vacuums grows, and every scan pays for it (`references/postgresql.md` §2)).
- **Connection pooling is the multiplier.** Horizontal application scaling multiplies the database's connection count before it multiplies throughput (`references/postgresql.md` §5)).
- **Report before/after numbers with the method** — the actual plans and timings, stated (`RULEBOOK/DELIVERY-STANDARDS.md` §5)).

## 11. Security considerations

`RULEBOOK/SECURITY.md` §12 is the authority; this skill is its implementation layer.

- **RLS is authorization, not a feature.** A policy decides who may read and write a row, and it is tested like authorization: the denied path exercised with a real session, not reasoned about (`RULEBOOK/SECURITY.md` §3.2, `references/schema-design.md` §6)).
- **Least-privilege roles.** The application user is not the superuser and holds no DDL rights at runtime (`references/postgresql.md` §7)).
- **No dynamic SQL from client input.** Parameterize every value; allowlist every identifier (`RULEBOOK/SECURITY.md` §5, `references/orm-patterns.md` §3)).
- **Encrypt sensitive columns** where warranted, with keys held outside the database, and encrypt backups with access control and a **tested** restore (`references/postgresql.md` §9)).
- **Credentials from the secret store**, never hardcoded (`RULEBOOK/SECURITY.md` §7)).
- **Redis is not a trust boundary.** Bind it to a private interface, require auth, and never treat a cached value as authoritative for authorization (`references/redis.md` §9)).

Where this skill and `RULEBOOK/SECURITY.md` appear to conflict, **SECURITY holds** and the conflict is reported (`RULEBOOK/CORE.md` §7)).

## 12. Testing expectations

- **Migration forward and reverse, both executed**, with timing, on a copy of production-shaped data — the evidence is the run, not the script (`references/migrations.md` §3`, `RULEBOOK/DELIVERY-STANDARDS.md` §5)).
- **Concurrency tests for transaction changes** — the test that exercises the anomaly the change prevents: write skew, lost update, deadlock (`references/transactions.md` §2)).
- **RLS denied-path tests** with a real session per policy touched (`RULEBOOK/SECURITY.md` §3.2)).
- **Constraint tests** — an insert that violates each invariant, refused by the database rather than by the service.
- **`EXPLAIN` before and after** for any index or query change, with the plans recorded.
- **For auth, money, data integrity, and migrations**, the minimum is the full suite, new tests including negative paths, a security review, inspected logs, and a confirmed rollback (`RULEBOOK/DELIVERY-STANDARDS.md` §1)).

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §12 data-layer security; §3 authorization (RLS is authorization); §5 injection; §7 secrets |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §1's top consequence tier; §5 the evidence this work owes |
| `RULEBOOK/CORE.md` | §4.2 significant database restructuring is Level 3 |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §3 the anti-overengineering rules that constrain every index, cache, and partition |
| `skills/backend/` | The layer above; its layering ends where this skill begins |
| `skills/backend/references/scalability.md`, `background-jobs.md` | Pool arithmetic and caching in the service context; idempotency at the queue boundary |
| `skills/system-design/references/caching.md`, `database-design.md` | Cache strategy and invalidation in depth; the data model at system scope |
| `skills/typescript-engineering/`, `skills/python-engineering/` | Own the languages and the driver APIs |
| `skills/testing/references/integration-testing.md` | Real dependencies, database fixtures, migration testing |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry doc: scope, division of labour, the five standing rules, the security floor, the evidence owed, engine URLs | Starting any data-layer work |
| `references/schema-design.md` | What a substantial design must include, the worked users/projects/memberships example and its reasoning, the design procedure, constraints as assertions, indexing, RLS, normalisation and its limits, the schema review checklist | Modelling entities or reviewing a schema |
| `references/postgresql.md` | MVCC and its cost, VACUUM and autovacuum, isolation levels, Row Level Security, `pgbouncer` and connection limits, `EXPLAIN` and reading a plan, planner estimates, roles and least privilege, backups with a tested restore | Any PostgreSQL work |
| `references/migrations.md` | Reversible and compatible, expand/contract, forward and reverse every time, lock risk and long DDL, the three live-table operations, schema vs data migration, multi-instance ordering, the authority gate | Any schema change against live data |
| `references/indexing.md` | Cost and benefit, index types concretely, composite column order, `INCLUDE` covering indexes, partial indexes, unique constraint vs unique index, why `LIKE '%x'` cannot use a B-tree, write amplification, bloat, deciding from access patterns, confirming with `EXPLAIN` | A query is slow or an index is proposed |
| `references/transactions.md` | ACID in practice, isolation levels and the anomalies each permits, `SELECT ... FOR UPDATE`, deadlocks, keeping transactions short with no I/O, savepoints, the outbox pattern | Concurrent writes, money, or invariants |
| `references/redis.md` | What Redis is for and not for, persistence and durability, eviction policies and why `allkeys-lru` silently drops data, key and TTL design, cache-aside vs write-through, invalidation correctness, distributed locks, pooling, security posture | Any cache, lock, counter, or session store |
| `references/orm-patterns.md` | When an ORM earns its place, the N+1 problem, `include` and `select` discipline, transactions through the ORM, generated vs hand-reviewed migrations, the leaky abstraction and when to drop to SQL, Drizzle vs Prisma, reading the generated SQL on a hot path | Choosing or using an ORM |

## 15. Completion and quality criteria

A data-layer change is complete when:

- [ ] The schema was designed, not derived: entities, relationships, access patterns, and reasoning are written down.
- [ ] Every invariant the data must obey is enforced by a constraint, not by application code.
- [ ] Every index traces to a stated access pattern and was confirmed with `EXPLAIN`, with its write cost named.
- [ ] Every schema change is expand/contract, compatible with the running code at every step.
- [ ] Forward and reverse migrations were both **executed**, with timing, on production-shaped data.
- [ ] The authority level was respected: data migrations, backfills, and restructurings were approved before execution.
- [ ] Transactions are short, ordered, and contain no I/O; concurrency anomalies have tests that exercise them.
- [ ] The authorization model — RLS or enforced ownership — is stated, and the denied path was tested with a real session.
- [ ] Any cache has an invalidation rule that can be written down and a TTL set at write time.
- [ ] Backups exist and a restore was performed on a scratch instance.
- [ ] The evidence is the actual plans, timings, and row counts, with the method stated (`RULEBOOK/DELIVERY-STANDARDS.md` §5).