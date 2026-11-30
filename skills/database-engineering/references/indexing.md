# Indexing

An index is a trade: read latency on some queries, in exchange for write cost on every write and storage on disk. `skills/database-engineering/references/schema-design.md` §5 states the rule — index for actual query patterns, never every column. This document is how to make the trade correctly.

## 1. Cost and benefit

| | Benefit | Cost |
|---|---|---|
| **Read** | A selective predicate becomes an index probe instead of a sequential scan | — |
| **Write** | — | Every `INSERT` adds an entry to **each** index; every `UPDATE` of an indexed column rewrites each affected entry; every `DELETE` leaves a dead entry in each |
| **Storage** | — | Each index is a copy of the indexed columns, maintained separately from the table |
| **Planning** | — | Several plausible indexes for one query gives the planner more ways to be wrong |

The arithmetic that matters: a table with 8 indexes pays 8× the write maintenance. A table whose columns are all indexed pays for indexes nobody uses and gives the planner a choice among twelve wrong plans.

**An index is justified by a query, not by a column.** Before creating one, write the query it serves — filters, joins, sort order — and keep it next to the index in the migration. If the query does not exist yet, neither does the index (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.11).

## 2. Index types

| Type | Best for | Notes |
|---|---|---|
| **B-tree** (default) | Equality, range, sort, prefix `LIKE 'abc%'` | `=`, `<`, `>`, `BETWEEN`, `ORDER BY`, `IN`. The default for almost everything |
| **GIN** | A single column containing many values: `jsonb`, arrays, full-text `tsvector` | Larger, slower to update, faster to search |
| **GiST** | Geometric, spatial, range, nearest-neighbour | `PostGIS` geometry/geography, range types, `ORDER BY <->` |
| **BRIN** | Very large tables where the column correlates with physical order | Tiny (a range summary per block), excellent for append-only time-series, useless if the order is random |
| **Hash** | Equality only, in some versions | No range, no sort; rarely beats a B-tree by enough to matter |
| **SP-GiST** | Unbalanced trees, quadtrees, prefix tries | Niche |

### B-tree versus the others, concretely

```sql
-- B-tree: the equality and range workhorse
CREATE INDEX idx_orders_customer_id ON orders (customer_id);
-- Serves: WHERE customer_id = $1, WHERE created_at > $1 ORDER BY created_at

-- GIN: one row, many searchable values
CREATE INDEX idx_products_tags ON products USING gin (tags);          -- text[]
CREATE INDEX idx_events_payload ON events USING gin (payload jsonb_path_ops);
-- Serves: WHERE tags @> ARRAY['sale'], WHERE payload @> '{"tier":"gold"}'

-- GiST: spatial and nearest-neighbour
CREATE INDEX idx_stores_location ON stores USING gist (location);
-- Serves: WHERE ST_DWithin(location, $1, 5000) ORDER BY location <-> $1 LIMIT 10

-- BRIN: a 2 TB append-only sensor table where rowid order follows time
CREATE INDEX idx_readings_taken_at ON readings USING brin (taken_at);
-- Serves: WHERE taken_at >= now() - interval '1 hour' — if the data is physically in time order
```

**A BRIN index on a table whose physical order does not match the column is worse than no index**: every range lookup degrades into a scan of the whole range summary, and you pay the maintenance anyway.

**Version-dependent:** `jsonb_path_ops` versus the default `jsonb_ops`, and GiST's available operator classes, have changed across major versions. Verify the operator class against the target server version.

## 3. Composite index column order

The order of columns in a composite index is the single most consequential decision in indexing, and it is not arbitrary.

```sql
CREATE INDEX idx_orders_tenant_status_created
  ON orders (tenant_id, status, created_at);
```

Two rules, and they are the whole thing:

**1. Equality columns first, range column last.** A B-tree is searched by leading-column equality and then scanned. `tenant_id = X AND status = 'paid' AND created_at > T` is a perfect fit: two equality probes, then a range scan within the surviving subrange.

**2. A leading column is required.** The index is usable only when the query constrains `tenant_id`. `status` and `created_at` alone cannot use it — the index is sorted by `tenant_id` first, so a `status`-only predicate is a scan of the whole index.

```sql
-- Cannot use idx_orders_tenant_status_created: no leading-column constraint
SELECT * FROM orders WHERE status = 'paid' AND created_at > now() - interval '7 days';

-- Uses it fully: leading equality, then equality, then range
SELECT * FROM orders WHERE tenant_id = $1 AND status = 'paid' AND created_at > $2;

-- Uses it partially: leading equality only, then a scan of that tenant's block
SELECT * FROM orders WHERE tenant_id = $1;
```

So the composite index that serves the most queries is the one whose leading column appears in the most `WHERE` clauses — and an index that exists for one query and starts with a column no other query filters on is an index with one customer.

**Order within the equality group does not matter** for the B-tree's internals; order matters for the range/position rules above, and it matters for shared indexes between queries. Put the most selective equality column first only when that lets another query use it too.

## 4. Covering indexes with `INCLUDE`

`INCLUDE` adds columns to the leaf entries without making them part of the search key. The index becomes covering for a query: the planner reads the index and never goes to the heap.

```sql
CREATE INDEX idx_orders_tenant_created ON orders (tenant_id, created_at)
  INCLUDE (total, status);
```

```sql
-- Before: index scan + 500 heap fetches
EXPLAIN SELECT created_at, total, status FROM orders WHERE tenant_id = $1 ORDER BY created_at DESC LIMIT 50;

-- After: Index Only Scan / Index Scan, no heap access
EXPLAIN ANALYZE SELECT created_at, total, status FROM orders WHERE tenant_id = $1 ORDER BY created_at DESC LIMIT 50;
```

- **`INCLUDE` columns cannot be constrained in a predicate** — they are payload, not key.
- **They widen the index**, so the write cost and storage rise. Add only the columns a specific query returns.
- **`INCLUDE` replaces the older `CREATE INDEX ... (a, b) WHERE ...` covering trick** where the extra columns would have added sort key you do not need.
- An **Index Only Scan** additionally needs the visibility map to be current — it is maintained by vacuum, so a table that is not being vacuumed degrades to heap fetches even with a covering index (`postgresql.md` §2).

## 5. Partial indexes

An index over only the rows a query actually touches.

```sql
-- The query is always "pending orders". Indexing the 0.2% that are pending
-- gives an index 500× smaller than the full one.
CREATE INDEX idx_orders_pending ON orders (tenant_id, created_at)
  WHERE status = 'pending';

-- The query is always "unprocessed rows of this job". A partial unique index
-- enforces a business rule that does not apply to processed rows.
CREATE UNIQUE INDEX idx_one_active_session ON sessions (user_id)
  WHERE revoked_at IS NULL;
```

The planner uses a partial index only when it can prove the query's `WHERE` clause implies the index's predicate. `status = 'pending'` implies it; `status IN ('pending','retrying')` generally does not, and neither does a parameterized `status = $1` unless the planner can prove it.

A partial index is also how you get a unique constraint that applies conditionally — which a plain `UNIQUE` cannot express:

```sql
-- Bad: forces at most one session ever, per user
-- Good: at most one *active* session, per user
CREATE UNIQUE INDEX idx_users_single_active_session ON sessions (user_id) WHERE revoked_at IS NULL;
```

## 6. Unique constraint versus unique index

| | `UNIQUE` constraint | `UNIQUE INDEX` |
|---|---|---|
| **Syntax** | `ALTER TABLE t ADD CONSTRAINT c UNIQUE (a, b)` | `CREATE UNIQUE INDEX i ON t (a, b)` |
| **Enforces** | Uniqueness | Uniqueness |
| **Can be partial / expression / `INCLUDE`** | No | **Yes** |
| **Can be `CONCURRENTLY`** | No | **Yes** |
| **Names the invariant** | Yes — a named, documented constraint | Depends on naming discipline |

Both create the same index structure and both enforce uniqueness. The difference is expressiveness and procedure:

**Use a constraint when the uniqueness is a domain invariant** — a named `UNIQUE (user_id, project_id)` that says "a user joins a project at most once" is a statement about the domain, and it shows up in the schema as one (`schema-design.md` §2, §4).

**Use a unique index when you need what a constraint cannot do:**

```sql
-- Partial: one active session per user
CREATE UNIQUE INDEX idx_users_active_session ON sessions (user_id) WHERE revoked_at IS NULL;

-- Expression: case-insensitive email uniqueness, enforced by the database
CREATE UNIQUE INDEX idx_users_email_lower ON users (lower(email));

-- Concurrent: on a live table, without blocking writes
CREATE UNIQUE INDEX CONCURRENTLY idx_users_email_lower ON users (lower(email));
```

The `lower(email)` case is the one worth internalizing: it moves an invariant that would otherwise live in application code into the database, where it survives the bug, the race, and the operator with `psql` access.

Note the procedure difference from `migrations.md` §5: a `UNIQUE` constraint cannot be created concurrently, and a concurrent unique index build that fails leaves an invalid index that does **not** enforce anything.

## 7. Why `LIKE '%x'` cannot use a B-tree

```sql
SELECT * FROM products WHERE name LIKE '%wireless%';   -- Seq Scan. Always.
SELECT * FROM products WHERE name LIKE 'wireless%';    -- Index Scan on a B-tree
```

A B-tree stores keys in sorted order. It can find the **first key at or after a prefix**, so `LIKE 'wireless%'` becomes a range probe: `name >= 'wireless' AND name < 'wirelesf'`. It has no way to find keys *containing* a substring, because the substring can start anywhere in the value — there is no ordering that makes "contains" a contiguous range.

What does serve a substring or pattern search:

| Need | Tool |
|---|---|
| `LIKE '%wireless%'` on a text column | A trigram index: `CREATE INDEX ... USING gin (name gin_trgm_ops)`, then `LIKE` becomes an indexable pattern (`pg_trgm` extension) |
| Case-insensitive pattern matching | The same trigram index, or an expression index on `lower(name)` for the prefix form |
| Full-text search, not substring | `tsvector` + GIN — stemming, ranking, and a query language (`to_tsvector`, `websearch_to_tsquery`) |
| Search over many columns and types | An external search engine (a stated, operational decision) |

`LIKE` with a leading wildcard is also the shape that makes an ORM's "search" feature a sequential scan on a large table. Find it in review; it is almost always an accident.

## 8. Write amplification

The cost, stated as arithmetic:

```text
Table: orders, 4 indexes (PK, customer_id, tenant_status_created, idx_orders_pending)
One INSERT of one row:
  1 heap tuple + 4 index entries written
One UPDATE that changes status (indexed in 2 indexes):
  1 new heap tuple + new entries in both indexes + dead entries in both
One DELETE:
  1 dead heap tuple + 4 dead index entries (until vacuumed)
```

So a write-heavy table with many indexes is not "slightly slower to write" — it multiplies every write, and it multiplies the dead tuples that vacuum must then clean. A table with twelve indexes under high write load spends most of its I/O on index maintenance.

Corollaries worth acting on:

- **Drop unused indexes.** `pg_stat_user_indexes.idx_scan = 0` over a period that includes a normal business cycle means nothing is using it. It is pure write cost (`REINDEX`-eligible bloat and all).
- **Fewer, wider indexes beat many narrow ones** when one composite can serve several queries.
- **Bulk loads into a heavily-indexed table are faster with the secondary indexes dropped and rebuilt** — a deliberate, measured decision, not a default.
- **The planner's cost model assumes random heap access.** Wide `INCLUDE` lists and many indexes shift the balance; only `EXPLAIN` tells you which way.

## 9. Bloat and reindexing

Indexes bloat the same way tables do (`postgresql.md` §1): dead entries from updates and deletes stay until vacuumed, and the index grows.

```sql
-- Find the indexes worth attacking
SELECT relname AS table, indexrelname AS index, pg_size_pretty(pg_relation_size(indexrelid)) AS size
  FROM pg_stat_user_indexes ORDER BY pg_relation_size(indexrelid) DESC;

-- Rebuild in place, without blocking writes (PG 12+; version-dependent)
REINDEX INDEX CONCURRENTLY idx_orders_customer_id;
```

- `REINDEX` (without `CONCURRENTLY`) takes an exclusive lock and blocks writes. `REINDEX INDEX CONCURRENTLY` does not.
- **Version-dependent:** `REINDEX ... CONCURRENTLY` arrived in PostgreSQL 12. Verify the server version before relying on it.
- **Fragmentation percentage is the decision criterion, not absolute size.** A large index that is mostly live is fine; a small index that is mostly dead is costing you.
- **`pg_repack`** rebuilds a table and its indexes without a long lock, when the whole table needs it.

## 10. Deciding from access patterns

The procedure, in order, from `schema-design.md` §3 step 6:

```text
1. List the access patterns. Every query this schema serves, with its filters,
   joins, sort order, and cardinality.

2. For each, identify the access path:
     Selective equality on a small result set   → index probe
     Range on a correlated column              → index or BRIN
     Full scan of a small table                → no index; a scan is correct
     Aggregation over most of the table        → no index; the scan is the work
     Join on a foreign key                     → index the FK, unless it is tiny

3. Group the patterns into shared indexes:
     Pattern A: tenant_id = $1 AND created_at > $2 ORDER BY created_at
     Pattern B: tenant_id = $1 AND status = 'pending'
     → (tenant_id, created_at) serves A fully and B partially —
        decide whether (tenant_id, status) or a partial index is better for B.

4. Write the query the index serves next to the CREATE INDEX in the migration.

5. Create it CONCURRENTLY (§migrations.md §5), then confirm with EXPLAIN.

6. Keep the query, and re-run EXPLAIN when the query changes.
```

Two decisions people get wrong:

**"Selective" is about selectivity, not about the column.** An index on a boolean `is_active` is useless when 99% of rows are active: the planner will use a sequential scan, because reading 99% of an index is worse than reading 100% of the table. Index columns whose values divide the data into small groups.

**A foreign key does not automatically get an index.** PostgreSQL does not index the referencing column, so a `customer_id` without an index means every join and every `ON DELETE CASCADE` check is a scan. Index every foreign key unless the child table is provably tiny.

## 11. Confirm with `EXPLAIN`

Creating an index is a hypothesis. `EXPLAIN` is the test (`postgresql.md` §6):

```sql
-- Before
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE tenant_id = $1 ORDER BY created_at DESC LIMIT 50;
-- Seq Scan ... rows=1,284,503 ... actual time=8932.1

-- Create the index (concurrently, outside a transaction)
CREATE INDEX CONCURRENTLY idx_orders_tenant_created ON orders (tenant_id, created_at);

-- After
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM orders WHERE tenant_id = $1 ORDER BY created_at DESC LIMIT 50;
-- Index Scan ... rows=50 ... actual time=0.084
```

The evidence owed is the before and the after plan, on production-shaped data, with `ANALYZE` run (`RULEBOOK/DELIVERY-STANDARDS.md` §5).

If the plan did not change, the index was wrong — wrong leading column, wrong type, or the planner's estimate is off. Diagnose before adding another index: two wrong indexes cost more write throughput and make the third decision harder.

## 12. Reference URLs

| Technology | Reference |
|---|---|
| Index types | https://www.postgresql.org/docs/current/indexes-types.html |
| Multicolumn indexes | https://www.postgresql.org/docs/current/indexes-multicolumn.html |
| Index-only scans and covering indexes | https://www.postgresql.org/docs/current/indexes-index-only-scans.html |
| Partial indexes | https://www.postgresql.org/docs/current/indexes-partial.html |
| `pg_trgm` | https://www.postgresql.org/docs/current/pgtrgm.html |
| `REINDEX` | https://www.postgresql.org/docs/current/sql-reindex.html |

## 13. Review checklist

- [ ] Every index names the query it serves, in the migration next to the `CREATE INDEX`.
- [ ] No column is indexed "to be safe"; `idx_scan = 0` indexes have been dropped.
- [ ] Composite column order puts equality columns first and the range column last.
- [ ] Every leading column appears in more than one query's `WHERE`.
- [ ] Covering `INCLUDE` lists contain only columns a specific query returns.
- [ ] Partial indexes are used where a query always filters the same subset.
- [ ] Uniqueness that is a domain invariant is a named constraint; conditional uniqueness is a partial unique index.
- [ ] No `LIKE '%…%'` on a B-tree column without a trigram index.
- [ ] The write amplification of each index has been counted against the table's write rate.
- [ ] Index bloat is measured and `REINDEX ... CONCURRENTLY` is used, with the version verified.
- [ ] Foreign keys are indexed unless the child table is provably tiny.
- [ ] `EXPLAIN` before and after, on production-shaped data, with the method stated.

## Related documents

| Document | Relationship |
|---|---|
| `skills/database-engineering/references/schema-design.md` | §5 the indexing rule; §3 step 6–7 access patterns before indexes |
| `skills/database-engineering/references/postgresql.md` | §6 reading the plan; §2 vacuum and the visibility map; §1 index bloat |
| `skills/database-engineering/references/migrations.md` | §5 `CREATE INDEX CONCURRENTLY` and invalid indexes |
| `skills/database-engineering/references/orm-patterns.md` | §2 N+1 — the query shape an index cannot save |
| `skills/backend/references/scalability.md` | §1 measure before optimizing; indexing is step 1 before every other scaling tool |
| `skills/backend/references/api-design.md` | §6 cursor pagination — the alternative to `OFFSET 10000` |

## Failure modes

- **Indexing every column**, so writes pay N× and the planner has N wrong choices.
- **A composite index whose leading column appears in exactly one query**, so nine indexes serve one access pattern.
- **The range column placed first**, so the index is a scan and the equality columns are never probed.
- **A `LIKE '%term%'` search** on a B-tree column, which is a sequential scan that looks indexed in the code.
- **A boolean or low-cardinality column indexed** because it is filtered, when 99% of rows share one value.
- **A foreign key with no index**, so every join and every cascade check scans the child table.
- **`INCLUDE` with every column the table has**, so the index is a second copy of the table and writes double.
- **A partial index the planner cannot prove applies**, so the query that needed it silently scans.
- **A `CREATE INDEX` on a live table without `CONCURRENTLY`**, blocking writes for the build.
- **A failed concurrent build's `INVALID` index left in place**, costing writes and enforcing nothing.
- **An index created with no `EXPLAIN` before and none after**, so nobody can say whether it helped.
- **`EXPLAIN` on a 200-row development table**, where a sequential scan is correct and would be wrong at 40 M rows.
- **A query changed to add an `ORDER BY`** and the composite index that used to serve it now cannot — and nothing re-checked the plan.
- **Index bloat ignored** while the heap is vacuumed, so scans descend through garbage and latency drifts up over months.