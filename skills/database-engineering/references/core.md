# Database Engineering

The skill owns **what the data store must be, how it changes, and how it is reached**. It covers schema design, engine behaviour, migrations, indexes, transactions, and the point at which a cache becomes a second source of truth. It does not cover language syntax or HTTP contract design — those live elsewhere and are loaded from here.

## 1. Scope and when to load

Load this skill when the task touches any of:

| Surface | Documents to load |
|---|---|
| Tables, entities, relationships, constraints, ownership | `schema-design.md` |
| Engine behaviour: MVCC, vacuum, isolation, plans, roles, backups | `postgresql.md` |
| A schema change, a backfill, a rename, a constraint on live data | `migrations.md` |
| Slow queries, index choice, write amplification | `indexing.md` |
| Concurrent writes, money, invariants, deadlocks, outbox | `transactions.md` |
| Caching, rate limiting, locks, counters, sessions in Redis | `redis.md` |
| ORM choice, N+1, generated migrations, dropping to SQL | `orm-patterns.md` |

`core.md` is the index. It is not a substitute for the specific document — a migration against production data requires `migrations.md` in full, not the summary below.

Do not load the whole skill for a task that touches one of these. Adding an index to one column is `indexing.md` plus the relevant rulebook documents, not seven references (`RULEBOOK/CORE.md` §2.2).

## 2. The division of labour

| Concern | Owner |
|---|---|
| **Language and framework depth** — syntax, async semantics, the driver API | `skills/typescript-engineering/`, `skills/python-engineering/` |
| **What the service does** — contracts, boundaries, security mechanics, failure behaviour | `skills/backend/` |
| **What the data must be** — entities, constraints, engine behaviour, change procedure | `skills/database-engineering/` (this skill) |
| **What the code must look like** — structure, typing, bloat, dependency discipline | `RULEBOOK/CODE-QUALITY.md` |
| **The floor that overrides all of it** | `RULEBOOK/SECURITY.md` |

The boundary with `skills/backend/` is the cleanest line in the system: **backend owns the boundary, this skill owns what is on the other side of it.** A route handler validates a request; this skill governs what the resulting query does, what it locks, what it costs, and how the schema it writes changes tomorrow. `skills/backend/references/api-design.md` §2's layering ends at "Domain Service"; the `Database Transaction` box in that diagram is this skill's subject.

Where this skill states a driver-level or engine-level rule, it governs on its own subject. Where it appears to conflict with `RULEBOOK/CODE-QUALITY.md` on a general matter of structure, CODE-QUALITY governs (`RULEBOOK/CORE.md` §7).

## 3. The five standing rules

Everything in this skill is downstream of five statements. Each has a document for depth and a reason it exists.

| Rule | Depth | The reason in one sentence |
|---|---|---|
| **The database is the last line of defence.** | `schema-design.md` §4 | Application code has bugs, races, and operators with `psql` access; a `CHECK` constraint does not |
| **Constraints before indexes.** | `schema-design.md` §5 | A constraint states an invariant; an index serves a query. An index cannot enforce a constraint and a constraint is not an index |
| **Schema changes are expand/contract, forward and reverse.** | `migrations.md` | A rename deployed before its code is an outage, and a migration without a down path is a one-way door |
| **Every index is justified by a query, and has a write cost.** | `indexing.md` §1 | Write amplification is paid on every `INSERT`, and a wrong index misleads the planner as much as a missing one |
| **Transactions are short, ordered, and contain no I/O.** | `transactions.md` §5 | A held lock is a queue of blocked requests; an external call inside a transaction can fail and leave the transaction unable to roll back |

Two more that are specific but decisive:

- **An unmeasured query is not a query.** `EXPLAIN` before adding an index, before composite column order, before dropping to raw SQL (`postgresql.md` §6).
- **A cache is a second source of truth the moment it exists.** TTL is a staleness budget you are granting silently (`redis.md` §5).

## 4. The security floor

`RULEBOOK/SECURITY.md` §12 is the authority. The floor in one table:

| Requirement | Where it is implemented |
|---|---|
| Least-privilege roles; the application user is not the superuser and has no DDL rights at runtime | `postgresql.md` §7 |
| No dynamic SQL from client input; parameterize every value, allowlist every identifier | `RULEBOOK/SECURITY.md` §5, `orm-patterns.md` §3 |
| Row-level security **or** enforced application-level ownership — a chosen model, not an accident | `schema-design.md` §6 |
| Encrypt sensitive columns where warranted, with keys held outside the database | `RULEBOOK/SECURITY.md` §12 |
| Backups encrypted and access-controlled, with a tested restore path | `postgresql.md` §9 |
| Connection strings and credentials from the secret store, never hardcoded | `RULEBOOK/SECURITY.md` §7 |

Row-level security is authorization, and it is tested like authorization: the denied path is exercised with a real session, not reasoned about (`RULEBOOK/SECURITY.md` §3.2, `schema-design.md` §6).

## 5. Verification and the evidence this work owes

Data work produces evidence, not assertions. Per `RULEBOOK/DELIVERY-STANDARDS.md` §5:

| Work type | Evidence owed |
|---|---|
| Migration | Forward **and** reverse both executed, with timing and verification of the data |
| Data change / backfill | Before/after state, the query run, row counts, and the rollback verified |
| Index or query change | `EXPLAIN` before and after — the actual plans, with the method stated |
| Performance work | Before/after measurements, with the numbers actually measured |
| Schema change on sensitive data | The §15 security review, plus the negative path for every RLS policy touched |
| Transaction change | The concurrency test that exercises the anomaly the change prevents |

For auth, money, data integrity, and migrations, the minimum verification is the full suite, new tests **including negative paths**, a security review, inspected logs, and a confirmed rollback (`RULEBOOK/DELIVERY-STANDARDS.md` §1). "The tests pass" is a claim; "42 passed, 0 failed, including `test_prevents_write_skew` and the reverse migration run in 820 ms on a 1.2 M row copy" is evidence. Never present an expected result as an observed one (`RULEBOOK/DELIVERY-STANDARDS.md` §2.3).

## 6. Engine reference URLs

| Technology | Reference |
|---|---|
| PostgreSQL | https://www.postgresql.org/docs/current/ |
| `EXPLAIN` reference | https://www.postgresql.org/docs/current/sql-explain.html |
| Transaction isolation | https://www.postgresql.org/docs/current/transaction-iso.html |
| Row Level Security | https://www.postgresql.org/docs/current/ddl-rowsecurity.html |
| Routine vacuuming | https://www.postgresql.org/docs/current/routine-vacuuming.html |
| pgBouncer | https://www.pgbouncer.org/ |
| Redis | https://redis.io/docs/latest/ |
| Drizzle | https://orm.drizzle.team/docs/ |
| Prisma | https://www.prisma.io/docs |

**Version-dependent:** every document above tracks a current release, and several behaviours in this skill are version-specific (PostgreSQL isolation-level details across 12–18, Redis eviction-policy semantics, Prisma and Drizzle API generation). Verify the major version in the target project before relying on a specific API; this skill does not pin versions (`RULEBOOK/PROBLEM-SOLVING.md` §5).

## 7. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §12 data-layer security; §3 authorization (RLS is authorization); §4 validation |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §5 the technical evidence this work owes |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §3 the anti-overengineering rules that constrain every index, cache, and partition |
| `skills/database-engineering/references/schema-design.md` | The starting point: entities, constraints, access patterns |
| `skills/backend/references/api-design.md` | §2 the layering this skill sits under; §6 idempotency |
| `skills/backend/references/scalability.md` | §4 the pool multiplier, §6 caching, §7 partitioning |
| `skills/backend/references/background-jobs.md` | §3 idempotency — the same pattern at the queue boundary |
| `skills/system-design/references/caching.md` | Cache strategy and invalidation in depth |
| `skills/product-engineering/references/engineering-quality-review.md` | The Database row of the quality matrix |

## Failure modes

- **Loading all seven references** for a single index addition, and reading none of them closely.
- **A schema whose relationships are only implicit in query code**, so nobody can review it (`schema-design.md` §1).
- **Constraints deferred to application code**, then violated by the first concurrent writer.
- **An index added to "be safe"**, doubling the write cost and confusing the planner on a query that never runs.
- **A migration deployed as one step**, so the running code writes to a column that no longer exists.
- **A transaction holding a lock across an HTTP call**, so a slow provider becomes a table-wide outage.
- **A query changed on intuition** with no `EXPLAIN` before and no `EXPLAIN` after.
- **A cache added without an invalidation story**, so the second source of truth is silently wrong.
- **RLS enabled and never tested**, with `USING (true)` still in the policy file.
- **A backup nobody has restored**, discovered during the one recovery that mattered.
- **The application role owning the tables**, so `FORCE ROW LEVEL SECURITY` has nothing to force and migrations run at runtime.
- **"The tests pass" as the handoff**, with no plan, no timing, and no reverse migration run.