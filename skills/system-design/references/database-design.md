# Database Design at the System Scale

`skills/database-engineering/references/schema-design.md` is the authority for entities, constraints, keys, and indexing at the table level. **This reference does not repeat it.** It covers the questions that only appear once a system exists: where state lives, what the source of truth is, when a second store is justified, and when partitioning and sharding are warranted.

## 1. Where state lives, and why

Every piece of state in a system has an owner. Write it down:

| State | Owner | Consistency requirement |
|---|---|---|
| `project`, `project_member` | PostgreSQL | Strong. A member sees the project on their next read |
| `activity` | PostgreSQL (append-only) | Slightly stale acceptable |
| `webhook_delivery` | PostgreSQL (outbox) | At-least-once |
| A derived count on a dashboard | A projection or a materialised view | Minutes |
| A session token | PostgreSQL, or Redis with a TTL | Strong for validity, TTL for expiry |
| A file | Object storage, with a key in PostgreSQL | The key is the truth; the object is replaceable |

**The design questions, per item:**

- **Who writes it, and how often?** Write rate determines contention and the isolation level required.
- **Who reads it, and how often?** Read rate determines the index and whether a projection is warranted.
- **What must it be atomic with?** This determines the transaction boundary, and therefore the outbox requirement.
- **How long must it live?** A retention policy is a design decision, and leaving it unmade means the table grows until it does not.
- **What is the source of truth?** Exactly one thing per piece of data. Everything else is a projection or a copy.

**The last row is the one that prevents most consistency defects.** `database-design.md` §3 expands it.

## 2. The source of truth

> **Exactly one system is authoritative for each piece of data. Every other copy is a projection, and a projection has a stated staleness.**

```mermaid
graph LR
    S1[(Source of truth<br/>PostgreSQL)] -->|outbox| B[Broker]
    B --> P1[Projection: dashboard counts]
    B --> P2[Projection: search index]
    S1 -->|outbox| N[Notification sender]
    S1 --> Q[Job table]
    Q --> W[Webhook delivery]
```

*What this shows:* the relational database is the only authoritative store. Everything downstream — the projections, the job table, the notification sender, the webhook delivery — is derived from it or from events it emitted. **Why it makes sense:** a projection can be rebuilt from the source and the event log, so a corrupted projection is a recoverable defect rather than a data loss. If two systems were authoritative for the same record, a divergence between them could not be resolved by rebuilding.

**The rule when two systems disagree:** the source of truth decides. If there is no declared source of truth, there is no correct resolution — only a person choosing at random under pressure. **Declare it before the projection exists.**

**What makes a projection rebuildable:**

| Requirement | Why |
|---|---|
| The event log is retained | Without it there is nothing to replay |
| Events carry full state, not deltas | Replaying a delta stream against a fresh projection does not converge |
| Consumers are idempotent | Replaying re-delivers everything |
| The projection build is tested | The rebuild path is the recovery path, and it must work the first time it is needed |

## 3. Read/write split, and when it helps

Sending reads to a replica separates the two loads. It introduces **replication lag**, which means a read may not see a recently committed write.

| It helps when | It does not help when |
|---|---|
| Read load genuinely exceeds write load by a measured margin | The load is balanced, and the replica is idle |
| Read queries scan heavily and can tolerate lag | Reads are point lookups that the primary handles in microseconds |
| The application is read-heavy by nature | Every read is "the user checking their own recent write" |

**The design consequence most often missed:** **read-your-writes becomes a requirement you must design for.** A user who saves and reloads must see their own write, which means either:

- their session's reads go to the primary for the interval in which their write is visible, or
- they carry a causal token (a primary's LSN, a version number) that the read path can honour.

**That is a routing decision in the application, not a replica setting.** Without it, the intermittent "my change disappeared" bug report is a replication-lag defect, and it will be reported as a random failure for the life of the system.

**The rule:** do not split reads from writes until a measurement shows the read load exceeds the primary, and do not do it at all until read-your-writes has an answer.

## 4. CQRS as an explicit decision

CQRS separates the write model from the read model. The write model is the domain's; the read model is optimised for the query.

| | Write model | Read model |
|---|---|---|
| Optimised for | Invariants and atomicity | Query shape |
| Contains | The authoritative store | A projection |
| Updated by | Commands | Events, from the outbox |
| Can be rebuilt | It is the source | Yes, from the write model and the event log |

**Adopt CQRS when:**

- The read patterns genuinely differ from the write model — a reporting view, a search, a dashboard with a different shape from the transactional data.
- The read load requires a different store or a different scale.
- The read model can be built and maintained by event projection, and rebuilt when the projection changes.

**Do not adopt CQRS when:**

- The read and write shapes are the same. Then the "read model" is a copy of the write model with an extra lag and an extra failure mode.
- The requirement is "we want a search." A search index is a projection; it does not require a separated write model.
- The complexity is being added for a future requirement that does not exist (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3).

**A minimal CQRS is: one authoritative relational store, an outbox, and one projection.** That is a legitimate and common design. The full CQRS ceremony — separate command handlers, a message bus per direction, an event-sourced write model — is a much larger commitment, and it should be justified by the write model genuinely needing to be an event log.

## 5. When a second database is justified

| A second store is justified when | It is not justified when |
|---|---|
| A measured requirement the current engine cannot meet — a specific access pattern, a durability model, a latency profile | "It's the modern approach" or "the industry uses X for this" |
| A genuinely different data shape with a different access profile, measured | The first database has not been measured |
| Search full-text across a large corpus with relevance ranking | `LIKE` and a trigram index have not been tried (`skills/database-engineering/references/indexing.md`) |
| Time-series or metrics at a volume and write rate the current engine degrades at | The volume is a projection rather than a measurement |
| A document store for a schema that genuinely varies per row, in volume | A few JSON columns solve it |

**What PostgreSQL already covers, and what is routinely replaced by a second store for no reason:**

| Requirement | PostgreSQL |
|---|---|
| JSON and semi-structured payloads | `jsonb`, with GIN indexes |
| Full-text search | `tsvector`, trigram indexes, `websearch_to_tsquery` — adequate for a large fraction of applications |
| Time-series and metrics | Partitioned tables, `BRIN` indexes, and `timescaledb` as an extension rather than a second engine |
| Key-value lookups | A table with a primary key, which is a key-value store with a query language |
| Queues | `SELECT ... FOR UPDATE SKIP LOCKED` on a job table |

**The honest statement of the cost of a second store** — polyglot persistence's operational price:

| Cost | Detail |
|---|---|
| A second system to operate, upgrade, back up, and monitor | An on-call obligation |
| No cross-store transaction | A write across both becomes a saga or a two-phase commit you do not want |
| No cross-store join | A query spanning both becomes a fan-out in the application |
| A second consistency model to reason about | The two stores disagree in different ways |
| A second backup and restore path, tested | An untested restore is a restore that fails |
| A second security surface, patched separately | `RULEBOOK/SECURITY.md` §13 applies to each |

**The rule:** a second database is a Level 3 decision (a fundamental infrastructure change, `RULEBOOK/CORE.md` §4.2). Present it with the measurement that justifies it, the operational cost above, and the reversal cost. The reversal cost is the deciding factor more often than the performance case.

## 6. Partitioning and sharding as a last resort

| Technique | What it does | When |
|---|---|---|
| **Indexing** | Makes an access path fast | First. Always. `skills/database-engineering/references/indexing.md` |
| **Query improvement** | Removes an N+1, bounds a scan, adds a join | Before any structural change |
| **Read replica** | Separates read load | When measured read load exceeds the primary |
| **Caching** | Removes a repeated expensive read | When the read is measured, repeated, and its invalidation can be reasoned about (`caching.md`) |
| **Partitioning** (within one database) | Splits one large table into physical partitions by a key | When a table's size degrades maintenance — vacuum, index rebuild, deletion of old data |
| **Archival / retention** | Moves cold data out | When the data has a natural age gradient and a retention policy |
| **Sharding** (across databases) | Splits data across multiple database instances | **Last.** A measured capacity limit and no other option |

**Sharding is effectively irreversible** (`RULEBOOK/CORE.md` §4.2 lists it under irreversible operations). Once data is split across instances:

- Every cross-shard query becomes a fan-out.
- Every cross-shard transaction becomes a saga.
- A re-shard means moving data between instances while serving traffic.
- Adding a shard requires rebalancing, not just adding capacity.

**Partitioning within one database** is the cheap version and is very often the answer. A time-partitioned `events` table with a retention job that drops old partitions is an operational improvement that requires no application change and no second database.

**The rule:** shard only after indexing, query improvement, read replicas, caching, and within-database partitioning have each been measured and found insufficient — and only with a rollback plan, because there is no rollback. Present it as Level 3 with the numbers.

## 7. The consistency model the store actually provides

Know what your store promises, because it is never "strong consistency" in the abstract.

| Store type | What it actually provides |
|---|---|
| A single primary PostgreSQL | Read-committed by default; a transaction sees a snapshot. Choose the isolation level (`skills/database-engineering/references/transactions.md`) |
| A read replica | Eventual, with replication lag. A read may not see a committed write |
| Redis | Single-key atomicity; no multi-key transactions without `MULTI`/`EXEC`, which is not a guarantee against interleaving in all versions |
| A queue | At-least-once delivery; per-partition ordering only |
| A distributed document store | Tunable, and the tunable is per-operation. Read the documentation for the version in use |

**The rule from `PROBLEM-SOLVING.md` §5:** a claim about a consistency model is verified against the documentation for the version in use, or it is labelled an assumption. Consistency semantics change across versions and across configurations, and "it's eventually consistent" without the version is speculation.

## 8. Database as source of truth versus projection

The summary that the rest of this reference exists to produce:

| Artifact | Role | Rebuildable? |
|---|---|---|
| The relational tables | **Source of truth** | N/A — it is the truth |
| The outbox table | An authoritative record of what has been emitted | N/A |
| The job table | An authoritative record of pending work | N/A |
| A materialised view | A projection maintained by the database | Yes, `REFRESH` |
| A search index | A projection from the source | Yes, from the source and the event log |
| A dashboard count | A projection | Yes |
| A cache | A copy with a stated staleness | Yes, by recomputation |
| A second store's copy | A projection, unless it is authoritative for something the first store does not hold | Yes, unless it holds authoritative data |

**Two rules that follow:**

1. **A projection is rebuildable, and the rebuild is tested.** The rebuild is the recovery path. An untested rebuild is a recovery that will fail on the day it is needed.
2. **A projection's staleness is stated.** Not "eventually" — a number, and what the user sees at that number (`caching.md` §4).

## 9. The relevant diagram

```mermaid
graph TB
    subgraph "Write path"
        W1[HTTP facade] --> W2[Projects module]
        W2 -->|transaction| S1[(Source of truth<br/>PostgreSQL)]
        W2 -->|transaction| OB[outbox table]
    end
    subgraph "Read paths"
        R1[Dashboard reads] --> MV[Materialised view]
        R2[Search reads] --> SI[Search index]
        R3[List reads] --> S1
        MV -.->|refresh| S1
    end
    OB -->|relay| B[Job runner / broker]
    B --> SI
    B --> N[Notification sender]
```

*What this shows:* one authoritative store, an outbox written in the same transaction as the business change, and three read paths — one direct, two from projections. **Why it makes sense:** the direct read path serves the reads that need read-your-writes; the projections serve the reads that have a stated staleness tolerance. Both projections are rebuildable from the source and the outbox, so a corrupted projection is recoverable. Nothing in the diagram is a second database, because no measurement has justified one.

## 10. Related documents

| Document | Relationship |
|---|---|
| `skills/database-engineering/references/schema-design.md` | **The authority for schema, entities, constraints, and keys. This reference builds on it** |
| `skills/database-engineering/references/indexing.md` | The first answer to every "the query is slow" |
| `skills/database-engineering/references/transactions.md` | Isolation levels and transaction boundaries |
| `skills/database-engineering/references/migrations.md` | Restructuring is Level 3, and the rollback is part of the artifact |
| `references/caching.md` | A projection with a stated staleness; the four questions a cache must answer |
| `references/event-driven-architecture.md` §2 | The outbox in full; schema evolution; replay |
| `references/queues-and-messaging.md` | `FOR UPDATE SKIP LOCKED`, visibility timeouts, and why a job table is state |
| `references/distributed-systems.md` §6 | Consistency models, and what "eventual" requires |
| `RULEBOOK/CORE.md` §4.2 | A second database engine and sharding are Level 3 |

## Failure modes

- **Two systems authoritative for the same record**, so a divergence has no correct resolution.
- **A second database chosen before the first was measured.**
- **Read replicas introduced without a read-your-writes answer**, producing intermittent "my change disappeared" reports.
- **A projection that cannot be rebuilt**, because its events are deltas and its log was not retained.
- **A shard deployed for a performance problem an index would have solved.**
- **A cross-store query** with no join and no plan, implemented as an application fan-out that nobody measured.
- **A retention policy left unmade**, so the table grows until maintenance degrades.
- **A consistency claim taken from documentation for a different version** (`PROBLEM-SOLVING.md` §5).
- **A cross-shard transaction discovered at implementation**, after the shards were deployed.
- **A second store's restore path never tested**, so the backup exists and the recovery does not.
- **A "search requirement" met with a second database** before a trigram index was tried.
- **An unbounded query** that is treated as a scaling problem rather than a query problem.