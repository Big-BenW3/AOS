# Data Model Diagrams

Diagrams for the shapes `schema-design.md`, `transactions.md`, `indexing.md`, `postgresql.md`, and `migrations.md` describe in prose. A schema whose relationships are only implicit in query code is a schema nobody can review; these diagrams force the relationships to be explicit. A diagram that only displays table names tells a reader nothing about what the system is.

## 1. How to read these diagrams

**They are checkable claims.** Every ER relationship here asserts a cardinality you can violate in a test and a constraint you can attempt to break. If a diagram says `||--o{` and the code allows two, the diagram is wrong or the schema is.

**The level of abstraction.** One PostgreSQL database, the entity and relationship layer, plus the migration and isolation behaviour around it. The diagrams show entities, keys, cardinality, constraints, access paths, and policy combination. They do not show application modules, deploy topology, or caching — those belong to `skills/system-design/`.

**What is deliberately omitted.** No sharding, no second store, no read replicas, no ORM mapping layer. Their absence is a statement that no measurement has justified them (`skills/system-design/references/database-design.md` §5), not a claim about your system.

**Conventions.**

| Mark | Meaning |
|---|---|
| `PK`, `FK`, `UK` | Primary key, foreign key, unique key |
| `( )` cylinder | A store; in an index diagram, a physical structure |
| Solid edge | A declared, enforceable relationship |
| Dashed edge | A derived, asynchronous, or read-only path |
| `stateDiagram-v2` | A transition where every step is a separate deploy |

## 2. The core model: users, projects, memberships

```mermaid
erDiagram
    USERS ||--o{ PROJECT_MEMBERS : joins
    PROJECTS ||--o{ PROJECT_MEMBERS : contains

    USERS {
        uuid id PK
        string email UK
        string name
        timestamp created_at
    }

    PROJECTS {
        uuid id PK
        string name
        uuid owner_id FK
        timestamp created_at
    }

    PROJECT_MEMBERS {
        uuid id PK
        uuid user_id FK
        uuid project_id FK
        string role
        timestamp joined_at
    }
```

**What it represents.** An application with users, projects, and project membership — three distinguishable concepts: a user's identity, the project, and the relationship between them.

**Significant elements.** `PROJECT_MEMBERS` is a table in its own right, not an array column and not a flag on either side. `role` lives on the membership, so a user can be an admin of one project and a viewer of another. `UNIQUE (user_id, project_id)` enforces that a user joins a project at most once. `PROJECTS.owner_id` is separate and deliberately so: the accountable owner is one person, a distinct concept from the set of people with access.

**Why membership is its own entity — the reasoning that must be stated.** The tempting alternative is `member_ids uuid[]` on `projects`, or `project_ids uuid[]` on `users`. Both encode a many-to-many relationship as a degenerate list, and the link carries state in five ways an array cannot express:

1. **A role** — member, admin, owner, viewer. A list of IDs cannot say a user is an *admin* of a project.
2. **An independent lifecycle** — membership is created at `joined_at`, can be revoked, and can be re-created. That is neither the user's lifecycle nor the project's.
3. **Its own constraints** — at most one join per pair, a role from a known set, and a revocation that deletes neither parent.
4. **Query patterns only the relationship has** — "list the projects where I am an admin" is a query about memberships.
5. **Audit and ownership** — the row that records who granted access and when is the row an incident asks about.

Collapsing this into an array makes all five impossible and makes every access-control check a scan. The `owner_id` split matters for the same reason: encoding ownership as "the membership whose role is `owner`" makes every ownership query a self-join and lets ownership drift.

**Variants.** When the link genuinely carries no state — two rows joined, no attributes, no lifecycle — a plain join table with a composite primary key is correct and simpler. When the relationship is one-directional and read-only, a foreign key with a nullable inverse column is fine. The test is §2's five questions, not the Mermaid symbol.

## 3. Relationship cardinality patterns

```mermaid
erDiagram
    PROFILE ||--|| USER : describes
    PROJECT ||--o{ INVOICE : has
    STUDENT }o--o{ COURSE : direct_many_to_many
    ENROLLMENT ||--o{ COURSE : registers
    STUDENT ||--o{ ENROLLMENT : makes
    EMPLOYEE ||--o{ EMPLOYEE : reports_to
```

**What it represents.** The four cardinalities that cover essentially every real schema, and where each belongs.

**Significant elements.** `PROFILE ||--|| USER` is one-to-one: split only when the rows have different lifecycles or access patterns, otherwise it is a table that should be columns. `PROJECT ||--o{ INVOICE` is one-to-many and owns the foreign key on the many side. `STUDENT }o--o{ COURSE` is the shape to *avoid*: the direct many-to-many with no attributes. `ENROLLMENT` is the correct rendering — the same relationship expressed as a link entity that can carry a grade, an enrolled-at, and a seat limit. `EMPLOYEE ||--o{ EMPLOYEE` is self-referencing: a nullable foreign key to the same table, with the recursion depth bounded by a constraint or a query guard.

**Why the design makes sense.** A direct M:N edge is a claim that the relationship has nothing to say. Almost every many-to-many in a real domain turns out to have a date, a role, a quantity, or a status. Modelled directly, those become a second table added under time pressure — which is the same migration, done with the old shape already in production.

**Variants.** A nullable self-reference covers trees; a closure table or a materialised path covers hierarchies queried by ancestry, at the cost of maintaining the derived rows. Choose by the query pattern, and state the maximum depth.

## 4. The polymorphic-association alternative

```mermaid
graph TB
    subgraph "Polymorphic — one nullable pair on every child"
        P1["COMMENTS"] --> P2["commentable_type<br/>commentable_id"]
        P2 --> P3["post, photo, or anything"]
    end
    subgraph "Explicit parents — a table per relationship"
        E1["POST_COMMENTS"] --> E2["post_id FK"]
        E3["PHOTO_COMMENTS"] --> E4["photo_id FK"]
    end
    subgraph "Single table inheritance — a type column plus a shared key"
        S1["COMMENTS with parent_type"] --> S2["parent_id FK<br/>to one table"]
    end
```

**What it represents.** Three ways to attach one child table to several parent tables, and what each costs.

**Significant elements.** The polymorphic pair carries a table name and a row id, so the database cannot declare a foreign key on either. `commentable_id` has no referential guarantee, no cascade behaviour, and no index that serves the join — the "foreign key" is a convention enforced in application code. The explicit-parents version has real foreign keys, real cascades, and real indexes, at the cost of one table per parent. Single-table inheritance keeps one child table but requires all parents to live in one table.

**Why the trade-off is honest.** The polymorphic form buys write simplicity and pays with orphaned rows, missing cascade deletes, and a per-parent index rather than one shared one. Explicit parents buy integrity and pay with schema repetition. Neither is free.

**Variants.** Use the polymorphic form only when the parent set is genuinely open — plugin-provided types, user-defined entity kinds — and accept orphan cleanup as a scheduled job. Use explicit parents when the parent set is closed and known, which it is in most applications. Never do both for the same relationship: two representations of one link are two sources of truth to keep in agreement.

## 5. The expand/contract migration sequence

```mermaid
stateDiagram-v2
    [*] --> oldOnly: current state, one column
    oldOnly --> expanded: ADD COLUMN nullable, old code unaffected
    expanded --> dualWrite: application writes both columns
    dualWrite --> backfilled: batched UPDATE, verified zero remaining
    backfilled --> notNullSet: SET NOT NULL as a validated constraint
    notNullSet --> newCodeOnly: deploy code reading only the new column
    newCodeOnly --> contracted: DROP COLUMN in a separate later release
    contracted --> [*]
```

**What it represents.** A column rename as a sequence of states, each a separate deploy.

**Significant elements.** Every arrow is a deploy, not a step in a script. `expanded` is the only state where old code and new schema coexist safely, because a nullable column changes nothing for code that does not read it. `dualWrite` is application code, not DDL — it is the state where both readers are correct. `backfilled` is verified with a count that must return zero, not assumed. `contracted` happens only after nothing reads the old column.

**Why the design makes sense.** The running application and the new schema must coexist for the length of the deploy. A drop in the same release as the code that stops using the column fails, because the old instances are still serving until the rolling deploy finishes. The reverse path is cheap for steps 1–4 (drop the new column) and expensive for step 7 (restore dropped data) — so decide before you drop, and record it as Level 3 when it is irreversible (`RULEBOOK/CORE.md` §4.2).

**Variants.** A validate-then-add constraint pattern applies to `NOT NULL` and to unique constraints on existing rows: add as `NOT VALID`, validate in a second statement, so the table is not rewritten. `CREATE INDEX CONCURRENTLY` applies to the index step. Collapsing steps 1–4 into one migration is the commonest cause of a migration-caused outage.

## 6. The transaction-isolation anomaly

```mermaid
sequenceDiagram
    participant T1 as Transaction 1
    participant D as PostgreSQL
    participant T2 as Transaction 2

    Note over T1,T2: Read Committed, the default — no row is protected
    T1->>D: SELECT stock FROM products WHERE id = 1
    D-->>T1: 10
    T2->>D: SELECT stock FROM products WHERE id = 1
    D-->>T2: 10
    T1->>D: UPDATE products SET stock = 10 - 1 WHERE id = 1
    T1->>D: COMMIT
    T2->>D: UPDATE products SET stock = 10 - 1 WHERE id = 1
    T2->>D: COMMIT
    Note over D: Final stock is 9. Two decrements, one applied: a lost update.
```

**What it represents.** The anomaly that read-modify-write produces at every isolation level below Serializable, and what each level does and does not prevent.

**What each level permits** (`postgresql.md` §3):

| Level | Dirty read | Non-repeatable read | Phantom | Write skew |
|---|---|---|---|---|
| Read Committed (default) | Prevented | Possible | Possible | Possible |
| Repeatable Read (snapshot isolation) | Prevented | Prevented | Prevented in PostgreSQL | **Possible** |
| Serializable | Prevented | Prevented | Prevented | Prevented |

**Significant elements.** The fix is not a higher isolation level first; it is making the computation happen in the database, in one statement — `UPDATE products SET stock = stock - 1 WHERE id = 1 AND stock >= 1 RETURNING stock`. Where the invariant spans several rows, the arbitration point must be explicit: a `SELECT ... FOR UPDATE` on the row both transactions must read, a materialised counter row decremented with a guarded `WHERE`, or Serializable with a `40001` retry handler.

**Why the design makes sense.** Write skew is the anomaly snapshot isolation does not prevent, and it is the one business invariants hit: two transactions read the same set, make individually valid disjoint writes, and together violate the rule. Repeatable Read does not stop it because neither transaction was blocked by the other and neither wrote a row the other read. A business invariant therefore needs `FOR UPDATE`, a constraint, or Serializable — never the application's belief that its check was sufficient.

**Variants.** Solve write skew with a serialization point only when contention allows it; prefer materialising the invariant into a row when it does not. Whatever you choose, `FOR UPDATE` must appear in *every* code path that touches the invariant, in a consistent lock order, or the path without it is the path that violates it.

**Two consequences that follow from the diagram.** Locks are held until COMMIT, so a transaction that spans a provider call holds a row lock for the length of that call — which is why no HTTP, queue, or filesystem call belongs inside one (`transactions.md` §5). And lock order must be the same in every path: two transactions locking A-then-B and B-then-A deadlock, and PostgreSQL aborts one with `40P01` after `deadlock_timeout`. A deadlock is a design defect, not an operating condition; the retry is what keeps it from becoming an outage while you fix the ordering.

## 7. Index-to-query mapping

```mermaid
graph TB
    subgraph "Access patterns"
        Q1["tenant_id = $1 AND status = 'paid'<br/>AND created_at > $2 ORDER BY created_at"]
        Q2["tenant_id = $1"]
        Q3["status = 'pending'<br/>the always-pending subset"]
        Q4["name LIKE '%wireless%'"]
    end
    Q1 --> I1[("idx_orders_tenant_status_created<br/>tenant_id, status, created_at")]
    Q2 -->|"partial use: leading equality only"| I1
    Q3 --> I2[("idx_orders_pending<br/>tenant_id, created_at<br/>WHERE status = 'pending'")]
    Q4 --> I3[("GIN trigram<br/>USING gin (name gin_trgm_ops)")]
    Q4 -.->|"a B-tree cannot serve it"| X["No B-tree index. Ever."]
```

**What it represents.** Which physical structure serves which query, and the queries no index serves.

**Significant elements.** Equality columns come first and the range column comes last — `tenant_id` and `status` are probed, `created_at` is scanned. The leading column is required: `Q2` uses the index partially, and a `status`-only predicate cannot use it at all, because the index is sorted by `tenant_id` first. `I2` is partial, so it is a fraction of the full index's size and only serves queries whose predicate the planner can prove implies `status = 'pending'`. `Q4` is the shape a B-tree cannot serve: a substring can start anywhere, so there is no contiguous range to probe.

**Why the design makes sense.** An index is justified by a query, not by a column. Three costs come with every one: write amplification on each `INSERT`/`UPDATE`/`DELETE`, storage, and planner confusion when several plausible indexes exist. Write the query the index serves next to the `CREATE INDEX` in the migration, and confirm with `EXPLAIN` before and after — the evidence owed is both plans on production-shaped data.

**Variants.** `INCLUDE` makes an index covering, so the planner never touches the heap — but `INCLUDE` columns cannot be constrained in a predicate and they widen the index. A partial unique index expresses conditional uniqueness a plain `UNIQUE` cannot. A foreign key gets no index automatically: PostgreSQL does not index the referencing column, so an unindexed `customer_id` makes every join and every cascade check a scan.

## 8. RLS policy combination

```mermaid
graph TB
    subgraph "Policies on one table"
        P1["Permissive SELECT policy<br/>tenant_id = current tenant"]
        P2["Restrictive SELECT policy<br/>deleted_at IS NULL"]
    end
    P1 -->|"OR across permissive policies"| OR["Either permissive policy may allow a row"]
    P2 -->|"AND across restrictive policies"| AND["A restrictive policy must also allow the row"]
    OR --> RESULT["Visible rows = permissive result INTERSECT restrictive result"]
    AND --> RESULT
    U["USING gates which existing rows an operation sees"]
    W["WITH CHECK validates new and changed rows"]
    U --> SEL["SELECT, UPDATE, DELETE visibility"]
    W --> INS["INSERT and UPDATE target values"]
    SEL --> RESULT
    INS --> RESULT
```

**What it represents.** How several policies on one table combine, and why the combination is easy to get wrong.

**Significant elements.** Permissive policies combine with `OR`; restrictive policies combine with `AND`. The visible set is therefore an intersection, and one careless permissive policy re-opens rows the restrictive one was meant to hide. `USING` and `WITH CHECK` answer different questions — `USING` gates which existing rows an operation can see, `WITH CHECK` validates rows being written — and conflating them is a real bug, not a style issue.

**Why the design makes sense.** RLS moves authorization into the database, where it survives application bugs, concurrent writers, and an operator with `psql` access. It only does that if the policy set is correct, and the combination semantics are where correctness fails silently. `USING (true)` as a permissive policy allows every row regardless of the restrictive policies above it: it is the most dangerous line in a policy file.

**Variants.** `ENABLE ROW LEVEL SECURITY` without `FORCE` does not apply to the table owner, so the application role must not be the owner — verify it. Policies are per-operation: a `SELECT` policy does not authorise an `UPDATE`. Test cross-user access with a real session per operation; the denied path tested by reading the policy is not tested at all.

## 10. Failure modes

- **Reading an ER diagram as a complete specification.** It shows entities and relationships; it does not show constraints, indexes, or RLS. All three are required (`schema-design.md` §1).
- **Collapsing a link entity into an array column** because the diagram shows the relationship as many-to-many. The five reasons in §2 are why that is wrong.
- **Reading cardinality symbols loosely.** `||--o{` and `}o--o{` are different claims. Confirm which side owns the foreign key.
- **Trusting the expand/contract state diagram without sizing the backfill.** The order is right; the data volume is your problem.
- **Assuming the isolation-level table is exhaustive.** It covers the common anomalies, not every one.
- **Adding a partial or trigram index** because it appears in the diagram, without a query that needs it.
- **Believing an RLS policy combination is safe** because each policy reads correctly alone. Test the intersection.

## 11. Related documents

| Document | Relationship |
|---|---|
| `skills/database-engineering/references/schema-design.md` | §2 the ER model and the membership reasoning; §6 RLS |
| `skills/database-engineering/references/transactions.md` | §2 isolation levels and anomalies; §6 the outbox |
| `skills/database-engineering/references/indexing.md` | Composite order, partial and covering indexes, trigram search |
| `skills/database-engineering/references/postgresql.md` | §3 the isolation table; §1 MVCC and bloat |
| `skills/database-engineering/references/migrations.md` | §2 expand/contract in full; §5 live-table operations |
| `skills/backend/references/authorization.md` | §8 the application side of RLS; the IDOR predicate |
| `skills/system-design/references/database-design.md` | Where state lives; a second store is Level 3 |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §6 | Stage 5 — the data model is a required design output |
| `RULEBOOK/COMMUNICATION.md` §5 | The rule that governs every diagram in this file |