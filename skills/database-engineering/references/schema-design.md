# Schema Design and Modelling Intelligence

A schema is designed around **real business entities and the access patterns that will hit them** — not around tables that mirror the object shape of the current screen.

A database diagram must communicate the system. A diagram that only displays table names tells a reader nothing about what the system is.

## 1. What a substantial design must include

For every substantial database design, produce:

- **ER diagram** — entities, relationships, cardinality
- **Entity descriptions** — what each entity *is*, in the domain's words
- **Attributes** — and their meaning
- **Data types** — and why this type, at this precision
- **Primary keys**
- **Foreign keys**
- **Relationship cardinality** — one-to-one, one-to-many, many-to-many, and which side owns
- **Constraints** — unique, check, not-null, and what invariant each enforces
- **Indexing rationale** — which index, for which query
- **Ownership rules** — who may read and write each row
- **Access patterns** — the actual queries this schema must serve
- **RLS policies** where appropriate (PostgreSQL, Supabase)
- **Migration strategy** — how this gets from the current state to the target state, and back

The diagram is required because it forces the relationships to be explicit. A schema whose relationships are only implicit in query code is a schema nobody can review.

## 2. Worked example: users, projects, memberships

An application with users, projects, and project memberships must distinguish between **a user's identity**, **the project**, and **the relationship between them**.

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

### Why membership is its own entity — the reasoning that must be stated

This is the decision worth explaining, because the alternative is tempting and wrong.

**The tempting alternative** is a `member_ids uuid[]` array on `projects`, or a `project_ids uuid[]` on `users`. Both encode a many-to-many relationship as a degenerate list.

`PROJECT_MEMBERS` exists because the relationship itself carries state:

1. **A role** — member, admin, owner, viewer. A list of IDs cannot express that a user is an *admin* of a project.
2. **An independent lifecycle** — membership is created at `joined_at`, can be revoked, and can be re-created. That lifecycle is not the user's lifecycle and not the project's.
3. **Its own constraints** — a user joins a project at most once (`UNIQUE (user_id, project_id)`), a role must be from a known set, and revoking must not delete the user or the project.
4. **Query patterns that only the relationship has** — "list the projects where I am an admin" is a query about memberships, not about users or projects.
5. **Audit and ownership** — the row that records *who granted* access, and when, is the row that answers the questions an incident raises.

Collapsing this into an array makes all five impossible, and makes every access-control check a scan.

Note also the split between `PROJECTS.owner_id` and `PROJECT_MEMBERS`: `owner_id` is the *accountable* owner — one person, a distinct concept from the set of people with access. Encoding ownership as "the membership whose role is `owner`" makes every ownership query a self-join and lets ownership drift.

**This model is illustrative.** Actual schema design must follow the project's requirements. The point is the *habit*: identify the entities that carry state, name them, and explain the decision.

## 3. Design procedure

1. **Name the entities in the domain's vocabulary.** Not `records` and `items` — `invoices` and `line_items`.
2. **Distinguish entity from attribute from relationship.** An attribute is a value the entity owns. A relationship is a link to another entity. If the link carries state, it is a relationship *entity* (§2).
3. **Classify each relationship.** One-to-one, one-to-many, many-to-many — and which side owns the foreign key.
4. **Choose keys deliberately.** UUIDs for externally-visible or distributed systems; natural keys only where the domain genuinely has one. Never expose a sequential ID where it leaks volume.
5. **Write the constraints before the indexes.** Constraints express the invariants; indexes serve the queries. An index cannot enforce a constraint and a constraint is not an index.
6. **List the access patterns.** Every query this schema must serve, with its filters, sorts, and joins.
7. **Add indexes to serve those patterns.** See `skills/database-engineering/references/indexing.md`.
8. **Plan the migration.** Forward and reverse, with the data volume in mind. See `skills/database-engineering/references/migrations.md`.
9. **Define ownership and RLS.** Who may read, insert, update, delete each row — as a stated policy, not as application convention.

## 4. Constraints are the schema's assertions

| Constraint | Enforces |
|---|---|
| `NOT NULL` | This attribute always exists |
| `UNIQUE` | No two rows share this value |
| `PRIMARY KEY` | The row's identity |
| `FOREIGN KEY ... REFERENCES` | The referenced row exists |
| `CHECK` | A domain invariant |
| `ON DELETE` behaviour | What happens to children when a parent goes |
| Composite `UNIQUE` / `PRIMARY KEY` | A pair (or set) identifies the row |
| `EXCLUDE` | A non-equality constraint, e.g. no overlapping ranges |

Constraints applied at the database layer survive bugs in application code, concurrent writers, and direct SQL by an operator. Application-level validation is faster to write and silently absent under load. **Prefer the constraint; use validation for the fast, user-facing failure.**

## 5. Indexing

**Do not add indexes to every column.**

Index according to actual query patterns — the filters, sorts, joins, and uniqueness requirements in §3 step 6.

Every index has three costs: write amplification on every `INSERT`/`UPDATE`/`DELETE`, storage, and planner confusion when several plausible indexes exist for one query. Explain each index with the query it serves.

Detail lives in `skills/database-engineering/references/indexing.md`.

## 6. Row Level Security

For PostgreSQL and Supabase:

- **Define policies around data ownership.** Every table that holds someone's data has an owner, and the policy names them.
- **Evaluate `SELECT`, `INSERT`, `UPDATE`, and `DELETE` independently.** A `SELECT` policy does not authorise an update. Each operation is a separate decision with a separate policy.
- **Understand `USING` and `WITH CHECK`.** `USING` gates which existing rows an operation sees; `WITH CHECK` validates new or changed rows. Conflating them is a real bug: a `SELECT` policy and an `UPDATE` `WITH CHECK` policy are answering different questions.
- **Test cross-user access.** User A must not reach user B's rows. Test it with a real session, not by reasoning that the policy exists.
- **Test privileged roles** and the service-role key path separately. Policies apply to the roles you apply them to.
- **Verify the effect of policy combinations.** Multiple policies on one table combine with `OR` for permissive and `AND` for restrictive — a permissive `SELECT` policy plus a restrictive one produces intersections that are easy to get wrong.
- **Ensure service credentials are protected.** A key that bypasses RLS is a key that must never reach a client.
- **Avoid policies that accidentally permit public access.** `USING (true)` is the most dangerous line in a Supabase policy file.

**Do not assume the existence of an RLS policy guarantees secure access.** Test that the denied path is actually denied, per `RULEBOOK/SECURITY.md` §3.2 and §16.

**Reference:** https://www.postgresql.org/docs/current/ddl-rowsecurity.html

## 7. Normalisation and its limits

Normalise to remove duplication and update anomalies, then denormalise deliberately — with a stated reason — where a read pattern justifies it. A `COUNT` on a hot dashboard may belong in a maintained column; a denormalised copy of a mutable field usually does not, because now there are two sources of truth to keep in agreement (see `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.5).

Denormalise against a measured query, name the invariant that keeps the copy correct, and write the test that catches drift.

## 8. Schema review checklist

- [ ] Every entity's name comes from the domain, not the code.
- [ ] Relationship-as-entity identified wherever the link carries state.
- [ ] Cardinality stated for every relationship, on both sides.
- [ ] Keys chosen deliberately; no exposed sequential IDs where they leak volume.
- [ ] Constraints written before indexes.
- [ ] Every access pattern listed, and every index traced to one of them.
- [ ] RLS policies defined per operation, tested for the denied path.
- [ ] Migration is forward *and* reverse, sized for the data volume.
- [ ] The diagram would let a stranger review the system.

## 9. Failure modes

- **A diagram that only displays table names** — no relationships, no cardinality, so the system cannot be reviewed.
- **A many-to-many relationship collapsed into an array column** — the link carries state (role, lifecycle, audit) and an array cannot express it.
- **Ownership encoded as "the membership whose role is owner"** — every ownership query becomes a self-join, and ownership can drift.
- **Entities named from the code rather than the domain** — `records` and `items` instead of `invoices` and `line_items`.
- **Indexes added to every column** — write amplification with no read benefit.
- **Validation only in the application** — silently absent under concurrent writers and direct SQL.
- **RLS written but never tested** — the denied path is assumed, not proven; `USING (true)` is the most dangerous line in a policy file.
- **`USING` and `WITH CHECK` conflated** — a `SELECT` policy and an `UPDATE` `WITH CHECK` policy answer different questions.
- **Policies combined without testing** — permissive and restrictive policies intersect in ways that are easy to get wrong.
- **Denormalisation without a measured query or a stated invariant** — two sources of truth to keep in agreement.
- **A schema whose only rationale is the shape of the current screen.**
- **Migrating with data and no reverse path** — a Level 3 decision shipped as a routine change.

## 10. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §3 authorization, §16 checklist — RLS is authorization |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.5 explicitness, §2.9 consistency — schema consistency is source-of-truth discipline |
| `skills/database-engineering/references/indexing.md` | Which index, for which query |
| `skills/database-engineering/references/migrations.md` | How the schema changes safely |
| `skills/database-engineering/references/postgresql.md`, `transactions.md`, `orm-patterns.md`, `redis.md` | The rest of the database references |
| `skills/backend/references/api-design.md` | How the schema is exposed |
| `skills/product-engineering/references/engineering-quality-review.md` | The Database row of the quality matrix |