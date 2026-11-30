# ORM Patterns

An ORM trades explicit SQL for object-shaped access. The trade is good for most writes and bad for a specific, predictable set of queries. Knowing which set you are in is the whole skill.

This document covers when the trade is worth making, the N+1 shape it produces, transaction semantics that are not what they look like, and the moment to drop to SQL.

## 1. When an ORM earns its place

| Use an ORM | Use raw SQL |
|---|---|
| CRUD over an entity whose shape maps to the object | Reporting aggregations across many tables |
| Relationships with eager/lazy loading | Anything a specific planner handles better written out |
| Schema changes kept in step with models by migrations | Bulk operations over millions of rows |
| Most routes in most services | Window functions, CTEs, recursive queries, `LATERAL` |
| Query composition that stays readable | Dynamic filtering where the composition is the complexity |

The decisive test: **where is the query shape coming from?** If the query is fixed and known — "this order, by id, with its items" — the ORM's mapping is a genuine win, because the boilerplate it removes is real. If the query shape is *data* — a filter set that varies per request — the ORM's composition API tends to produce a query nobody has read, and the unread query is the one that is slow.

Two things an ORM is never a substitute for:

- **Reading the generated SQL** on any hot path (§7).
- **Understanding the plan.** An ORM emits SQL; `EXPLAIN` still applies (`postgresql.md` §6).

## 2. The N+1 problem

The signature ORM defect, and it is a *detection* skill before it is a fixing skill.

```ts
// One query for the users, then one query PER USER for the project.
const users = await db.select().from(usersTable);          // 1 query
for (const user of users) {
  user.projects = await db.select().from(projects)
    .where(eq(projects.ownerId, user.id));                  // N queries
}
```

Three ways to detect it, in order of usefulness:

**1. Count the queries in a test.** A test that asserts "this function issues exactly 2 queries" catches the defect the day it is written.

```ts
it("lists projects with their members in two queries", async () => {
  const spy = spyOn(db, "execute");
  await listProjectsWithMembers(tenantId);
  expect(spy).toHaveBeenCalledTimes(2);        // catches N+1 at the commit that introduces it
});
```

**2. Log every query in development** and read the output. `DEBUG=drizzle:*`, Prisma's `log: ['query']`, SQLAlchemy's `echo=True`. A repeated identical statement with a different parameter is N+1, printed for you.

**3. Watch `EXPLAIN ANALYZE` for `loops` on the inner node** of a nested loop (`postgresql.md` §6, `indexing.md` §11). `loops: 412` is N+1 in a plan.

**The fix is eager loading, and the second-order effect is the row explosion:**

```ts
// Good: one extra query, no join explosion.
const users = await db.query.users.findMany({
  with: { projects: true },                     // Drizzle relational query
});
// SQLAlchemy: selectinload(User.projects)   — 2 queries
// Prisma: include: { projects: true }       — 2 queries or 1 join, per its engine
// Django: prefetch_related("projects")      — 2 queries
```

- **`include`/`with`/`prefetch_related` issues a second query** and stitches in memory. It scales with collection size without multiplying the parent rows.
- **`joinload`/`joinedload`/a nested `include` produces one query and multiplies rows.** For a one-to-many it produces `users × projects` rows, and the ORM deduplicates in memory — correct, and wasteful when the collections are large.
- **Use join-loading for to-one relations and select-loading for to-many collections.** That is the shape the standard guidance converges on, and it is the shape the row-count arithmetic supports.

## 3. `include` and `select` discipline

The two settings that determine what an ORM reads and returns.

**`select` discipline — fetch columns, not rows.** `findMany()` with no projection selects every column, including the ones added last sprint.

```ts
// Bad: every column, every time, including the ones you never render
const users = await db.query.users.findMany();

// Good: the columns the caller needs. Also keeps the payload small and the
// ORM from dragging a `password_hash` into a response object.
const users = await db.select({
  id: usersTable.id,
  displayName: usersTable.displayName,
  createdAt: usersTable.createdAt,
}).from(usersTable);
```

`include` discipline — **an `include` is a join you did not write.** Each level is another join and another row multiplier, and `include: { projects: { include: { members: { include: { user: true } } } } }` is a four-table join whose row count is the product of the collections. Nest to the depth the response requires, and use `select` at each level to keep the columns bounded.

Three rules:

- **Every `include` is a measured decision**, on the same terms as an index — it is either needed for the response or it is a wasted join (`indexing.md` §1).
- **`findMany` with `limit` and nested `include` does not limit the include.** The limit applies to the top-level rows; the included collections are fully loaded per row.
- **Never return an ORM entity directly as a response.** Serialize explicit fields (`typescript-backends.md` §5, `RULEBOOK/SECURITY.md` §10). `include` of a relation with a sensitive column plus `reply.send(entity)` is a disclosure.

## 4. Transactions through the ORM

This is where ORM abstractions leak the most, because a transaction is a property of a *connection* and an ORM's session is not always one connection (`transactions.md` §1).

```ts
// Bad: two calls that each take their own connection. Not one transaction.
await db.update(usersTable).set({...}).where(eq(usersTable.id, id));
await db.insert(auditTable).values({...});          // own connection, own transaction

// Good: one transaction scope, one connection, both statements inside it.
await db.transaction(async (tx) => {
  await tx.update(usersTable).set({...}).where(eq(usersTable.id, id));
  await tx.insert(auditTable).values({...});
});
```

The three things to verify rather than assume:

**1. The callback's `tx` is used for every statement.** A reference to the outer `db` inside the callback runs outside the transaction. This is the most common ORM transaction bug, and it is invisible in review.

**2. "Nested transactions" are savepoints or they are nothing.** Most ORMs map a nested transaction callback to a `SAVEPOINT` — but the behaviour is version-dependent across ORM major versions, and some configurations silently open a second connection. Verify with a test, not with the documentation alone (`transactions.md` §6).

**3. Lazy loading inside a transaction is a query inside a transaction.** `user.projects` triggered lazily inside a `db.transaction` block is fine; triggered after the block returns, on a detached entity, either fails or opens a new connection — and the connection it opens is not the one you were reasoning about. Prefer explicit eager loading over lazy loading anywhere near a transaction.

Also: the ORM does not set your isolation level for you. `db.transaction` with default options inherits the database default (Read Committed). If a unit of work needs Repeatable Read or Serializable, it is a per-transaction setting, and it is your decision (`transactions.md` §2).

## 5. Generated versus hand-reviewed migrations

Almost every ORM ships a migration generator that diffs model definitions against the database. Every one of them produces output that must be read.

```sql
-- What the generator produces for "add a column", from a model change:
ALTER TABLE "orders" ADD COLUMN "priority" integer DEFAULT 0 NOT NULL;

-- What it produces for a rename, if it can detect one:
ALTER TABLE "orders" RENAME COLUMN "status" TO "state";          -- DESTRUCTIVE AND INCOMPATIBLE

-- What it produces for the same change, when it cannot detect the rename:
ALTER TABLE "orders" DROP COLUMN "status";
ALTER TABLE "orders" ADD COLUMN "state" text;                    -- the data is gone
```

Both are wrong for a live table, and both are what "generate a migration from the model diff" gives you by default. The technique is `migrations.md` §2 — expand/contract, by hand, in the migration file, not in the model.

Review every generated migration for these specific things:

| Generated output | The problem | The fix |
|---|---|---|
| `RENAME COLUMN` | Breaks running code (`migrations.md` §2) | Add → dual-write → backfill → switch → drop |
| `DROP COLUMN` | Data loss, and it is irreversible | Contract only, after nothing reads it |
| `ADD COLUMN ... DEFAULT <function>` | A volatile default forces a rewrite | A constant default, or backfill separately |
| `ADD CONSTRAINT ... CHECK` | Full scan under an exclusive lock | `NOT VALID` then `VALIDATE CONSTRAINT` |
| `CREATE INDEX` (not concurrent) | Blocks writes for the build | `CONCURRENTLY`, outside a transaction |
| `ALTER COLUMN ... TYPE` | Rewrites the table | Expand/contract with a new column |
| A batch of unrelated changes | One rollback unit for everything | Split by deploy |

**The generator is a proposal. The migration is the code.** Hand-edit, or hand-write, anything that touches a live table — and the authority gate in `migrations.md` §8 applies exactly as it would to a hand-written one.

## 6. The leaky abstraction and when to drop to SQL

An ORM hides SQL until the moment you need SQL, and then it hides it badly. The signals:

| Signal | What it means | Action |
|---|---|---|
| A query needing a CTE, window function, or `LATERAL` | The ORM's composition API does not express it, or expresses it as a nest of subqueries | Raw SQL for that query |
| Dynamic filtering with many optional predicates | The builder produces a different query per call and the plan cache suffers | A composed query with explicit, allowlisted branches |
| A bulk operation over >100k rows | Row-by-row hydration costs more than the write | A single `INSERT ... SELECT` or `COPY` |
| The generated SQL is unreadable | Nobody can review what it does | Raw SQL, reviewed like any other code |
| A performance regression with no code change | The ORM's version changed the emitted SQL | Read the new SQL; then decide |

Dropping to SQL does not mean abandoning the ORM. Most ORMs expose a typed escape hatch — and the discipline is exactly the same as at the HTTP boundary: **parameters bound, identifiers allowlisted** (`RULEBOOK/SECURITY.md` §5).

```ts
// Drizzle: the SQL-first API, not the relational query builder
const rows = await db.execute(sql`
  SELECT u.id, u.display_name, count(p.id) AS project_count
    FROM users u
    LEFT JOIN projects p ON p.owner_id = u.id
   WHERE u.tenant_id = ${tenantId}                  // bound parameter
   GROUP BY u.id, u.display_name
   ORDER BY project_count DESC
   LIMIT 100
`);
```

```python
# SQLAlchemy: text() with bound parameters
result = await session.execute(
    text("SELECT id, display_name FROM users WHERE tenant_id = :tenant_id"),
    {"tenant_id": tenant_id},
)
```

The rule for identifiers, which cannot be bound: if a column name, sort key, or table name comes from a request, resolve it against an allowlist to a constant and use the constant. Never interpolate it.

## 7. Drizzle versus Prisma

Both are TypeScript ORMs with different philosophies, and the difference is a real one.

| | Drizzle | Prisma |
|---|---|---|
| **Model** | SQL-first: a typed query builder that stays close to SQL | Schema-first: `schema.prisma` generates a client |
| **Generated** | Nothing to generate; types inferred from the schema | A generated client from the schema file |
| **SQL transparency** | The query API mirrors SQL; the emitted statement is predictable | A query engine; the emitted SQL is a black box until you read the logs |
| **Relational queries** | `db.query.users.findMany({ with: ... })` | `include`, `select`, nested by nature |
| **Raw SQL** | `sql\`\`` — first-class, typed | `$queryRaw` — typed via generics, less ergonomic |
| **Connection pooling** | Driver-native | Needs a pooler or an adapter; engine connections are expensive |
| **Choose when** | You want to see and control the SQL | You want the schema to be the single source of truth and the client generated from it |

The selection criteria that matter:

- **If you need to read and control the SQL on a hot path, Drizzle's transparency is worth more than Prisma's generation.**
- **If schema-first generation and a single `schema.prisma` are worth more to the team than emitted-SQL visibility, Prisma earns its place.**
- **Neither replaces `EXPLAIN`.** Both emit SQL; both benefit from `postgresql.md` §6.
- **Version-dependent:** both generate their client and their API surface from a pinned version. Verify the pinned major version before relying on a specific modifier (`RULEBOOK/PROBLEM-SOLVING.md` §5).

For Python, the analogous choice is SQLAlchemy 2.0 (explicit `select()`, typed, close to SQL) versus the Django ORM (integrated with the framework's migrations, admin, and auth) — and the same criterion applies: transparency where the SQL matters, integration where the framework is the deliverable (`python-backends.md` §1).

## 8. Read the generated SQL on a hot path

The closing rule, because it is the one that prevents all the others.

> **An ORM is not a substitute for reading the SQL on a hot path.**

```ts
// The "simple" read, and what it actually emitted:
const order = await db.query.orders.findFirst({
  where: eq(orders.id, id),
  with: { items: true, customer: { with: { addresses: true } }, payments: true },
});
// SELECT ... FROM orders o
--   LEFT JOIN order_items oi ON ...
--   LEFT JOIN customers c ON ...
--   LEFT JOIN addresses a ON ...
--   LEFT JOIN payments p ON ...
// Four joins, and the payments join multiplies every row by the payment count.
```

Turn on query logging in the environment closest to production and read the output for the five hottest routes. Then `EXPLAIN` those statements. The findings you are looking for, all of which are common:

- A `SELECT *` where three columns were needed.
- A join multiplicity nobody intended — the `payments` join multiplying the `items`.
- A missing `LIMIT` on a query the ORM assumed would return one row.
- An index that the ORM's shape prevented being used (a `WHERE lower(email) = $1` against a column with no expression index — `indexing.md` §7).
- A transaction spanning an `include` that lazily loaded after the block closed (§4).

The habit: **the first time a route goes on a hot path, log its SQL and `EXPLAIN` it.** Not when it is slow. Before. A hot path whose SQL nobody has read is a defect with a latency budget.

## 9. Review checklist

- [ ] The ORM is used where query shape is fixed; raw SQL where it is data.
- [ ] No N+1: query counts are asserted in tests, and no `loops: N` on a nested-loop inner node.
- [ ] `include`/`with` nesting depth and join multiplicity are deliberate, not incidental.
- [ ] `select` projects the columns the caller needs; no `SELECT *` on a hot path.
- [ ] Transactions use the callback's `tx` for every statement; no reference to the outer client inside.
- [ ] "Nested transaction" behaviour was verified to be a savepoint, for this ORM version.
- [ ] Lazy loading never fires near or after a transaction boundary.
- [ ] The isolation level is set per transaction when the code needs one.
- [ ] Every generated migration was reviewed against §5's table, and renames went through expand/contract.
- [ ] Raw SQL uses bound parameters for values and allowlisted constants for identifiers.
- [ ] The generated SQL for the five hottest routes has been read and `EXPLAIN`ed.
- [ ] Nothing sensitive can be reached through an `include` and then serialized by accident.

## Related documents

| Document | Relationship |
|---|---|
| `skills/database-engineering/references/schema-design.md` | The entities and constraints the ORM's models mirror |
| `skills/database-engineering/references/indexing.md` | §11 confirming with `EXPLAIN` — the ORM's SQL needs it too |
| `skills/database-engineering/references/transactions.md` | §1 connection discipline, §6 savepoints, §2 isolation |
| `skills/database-engineering/references/migrations.md` | §5 the migration this document's generator output must become |
| `skills/database-engineering/references/postgresql.md` | §6 reading the plan; §5 pooling through a pooler |
| `skills/database-engineering/references/redis.md` | The read the ORM should not be reaching for |
| `skills/backend/references/scalability.md` | §1 measure before optimizing; the ORM is not the bottleneck to guess at |
| `skills/backend/references/error-handling.md` | §4.5 multi-write operations are transactional or explicitly resumable |
| `RULEBOOK/SECURITY.md` | §5 parameterization and identifier allowlists; §10 serialization |

## Failure modes

- **An ORM query per row in a loop**, so a list of 400 issues 401 queries and nobody notices until the dashboard loads in nine seconds.
- **A lazy-load inside an `async` callback that opened its own session**, so the "transaction" wrapped one statement and the second ran outside it.
- **A reference to the outer client inside a transaction callback**, so one statement commits outside the unit that was supposed to be atomic.
- **A "nested transaction" that silently opened a second connection**, so the rollback did not roll back.
- **A four-level `include`**, multiplying rows four ways and loading a `password_hash` into a response object.
- **`findMany()` with no `select`**, so every column added last sprint is in every payload.
- **`limit` applied to the parent and the includes loaded unbounded per row**, so the response is 400× larger than intended.
- **A generated migration that renames a column**, breaking the running code between deploy steps.
- **A generated `DROP COLUMN`**, destroying data the model diff could not see was still read.
- **A generated `CREATE INDEX` without `CONCURRENTLY`**, blocking writes on a live table.
- **A bulk update issued row by row**, so a million-row backfill takes an hour and bloat the table.
- **A dynamic filter builder producing a different SQL shape per request**, defeating the plan cache.
- **Dynamic SQL with an interpolated sort column**, which is injection with an API key as the vector.
- **A hot path whose SQL has never been read**, discovered by a user whose page is slow.
- **The ORM chosen for the framework's integration** and then a CTE hand-written into a string and concatenated with input.