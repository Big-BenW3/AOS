# System Architecture Diagrams

Diagrams for the shapes `core.md`, `modular-monoliths.md`, `microservices.md`, `distributed-systems.md`, `event-driven-architecture.md`, `caching.md`, `queues-and-messaging.md`, and `database-design.md` describe in prose. Each diagram here is a Stage 5 output: something an experienced engineer can disagree with specifically.

## 1. How to read these diagrams

**They are checkable claims.** A system-design diagram is a set of assertions about boundaries, ownership of state, and consistency. Test each one: does the component it names exist, does it own what it claims, and can you name the sentence that justifies its presence? An architecture diagram with a box you cannot fill with a requirement is a box to delete (`core.md` §3).

**The level of abstraction.** One to a handful of deployable processes, their boundaries, the stores they own, and the paths data takes. The diagrams show structure, data flow, and failure behaviour. They do not show deployment topology, container images, or network policies — `skills/devops-infrastructure/references/deployment-diagrams.md` owns those.

**What is deliberately omitted.** No sharding, no second datastore unless a diagram is specifically about one, no message bus where a job table suffices, no service mesh below three services. The omissions are the default: **one deployable process, deliberately modular, with a relational database as the source of truth** (`core.md` §7). Every addition is against a stated need, recorded, and reversible if possible.

**Conventions.**

| Mark | Meaning |
|---|---|
| `( )` cylinder | A durable store; exactly one is authoritative per piece of data |
| Subgraph | A deployable boundary or an ownership boundary — not a visual grouping |
| Solid arrow | A synchronous call |
| Dashed arrow | Asynchronous, eventual, or derived — a read across it may be stale |
| `Note over` | A failure behaviour that must be stated, not implied |

## 2. The modular monolith and its enforced boundary

```mermaid
graph TB
    subgraph "One deployable process"
        HTTP["HTTP facade<br/>parse, authorize, map errors"]
        subgraph "projects module"
            API1["api.ts<br/>the ONLY importable surface"]
            D1["domain.ts"]
            P1["persistence.ts"]
            API1 --> D1
            API1 --> P1
        end
        subgraph "billing module"
            API2["api.ts"]
            D2["domain.ts"]
            P2["persistence.ts"]
        end
        PLAT["platform/<br/>database.ts, jobs.ts<br/>the one flat dependency every module may use"]
        HTTP --> API1
        HTTP --> API2
        API1 -->|"a function call, never billing/persistence.ts"| API2
        API1 --> PLAT
        API2 --> PLAT
    end
    CI["CI import-boundary check<br/>the only control that holds"] -->|"rejects"| X["An internal cross-module import"]
    DB[("One PostgreSQL<br/>each module owns its own tables")] --- PLAT
```

**What this represents.** The default shape: one process, module boundaries drawn as though they would later become services, and the enforcement that makes the boundary real.

**Significant elements.** Each module's `api.ts` is its public surface and the only file importable from outside. `domain.ts` holds the rules and does no I/O; `persistence.ts` owns that module's tables. `platform/` is the single permitted shared dependency and must stay flat and boring — a `platform/` that grows business logic is a boundary-free monolith with a friendly name. The `CI` node is not decoration: a boundary that is a convention decays under schedule pressure, and only the compiler-enforced version holds.

**Why the design makes sense.** A write across modules is one transaction, so there is no eventual consistency inside the process. A change to billing touches one directory, tested in isolation against a fake of the modules it calls. And the asymmetry is the argument: extracting a module into a service later is an *addition*; un-splitting a microservice architecture is a rewrite. Draw the boundaries now and the thinking is not wasted later.

**Variants.** Group by business capability — projects, billing, notifications — never by technical role (`controllers/`, `repositories/`). One module owning a complete slice, one responsibility per module: if the sentence needs "and", it is two modules. The boundary test is whether the implementation can change without editing another module and can be tested with a fake in place of both.

## 3. The extraction path

```mermaid
graph LR
    N1["1. A stated need<br/>scale, isolation, deployability, ownership"] --> N2["2. Freeze the interface<br/>api.ts becomes the service contract"]
    N2 --> N3["3. Move the process boundary<br/>function calls become HTTP"]
    N3 --> N4["4. Define the failure behaviour<br/>timeout, retry, idempotency, per call site"]
    N4 --> N5["5. Split the deployment<br/>its own pipeline, rollback, on-call"]
    N5 --> N6["6. Record it: Level 3<br/>a new service boundary"]
```

**What this represents.** How a module becomes a service, and where the cost actually lands.

**Significant elements.** Steps 1–2 are nearly free because the boundaries were drawn well. Step 3 is where the distributed-systems costs begin. Step 4 is the expensive one and the one most often skipped — every call site needs an individual answer for slow, wrong, and absent. Step 5 is permanent. Step 6 is mandatory: a service boundary is a Level 3 decision and presenting it as an implementation detail is recklessness (`RULEBOOK/CORE.md` §4).

**Why the order makes sense.** Extracting without first stating the need is the Level 3 decision made silently. Extracting without defining the failure behaviour is the most expensive form of "we'll handle it later" — the network is unreliable and there is no partial-failure story yet.

**Variants.** When the ask is "scale the notifications" or "this keeps breaking the app", the cheaper answer is usually inside the process: a bounded worker pool and a circuit breaker around the provider, a bulkhead, a feature flag. Deployability is a release-pipeline problem before it is an architecture problem. Answer the reason, then choose (`microservices.md` §6).

## 4. The microservices topology, with its costs annotated

```mermaid
graph LR
    C["Client"] --> GW["API gateway<br/>one ingress, one auth boundary"]
    GW --> S1["Orders service"]
    GW --> S2["Billing service"]
    GW --> S3["Notifications service"]
    S1 -->|"network: RTT, a timeout, a retry policy,<br/>and serialisation at every hop"| S2
    S2 -->|"a saga, not a transaction:<br/>compensating actions and a partial-failure state"| S3
    S1 -.->|"a versioned contract per boundary"| S2
    S1 --> D1[("Orders DB")]
    S2 --> D2[("Billing DB")]
    S3 --> D3[("Notifications DB")]
    MESH["Service mesh:<br/>discovery, mTLS, retries, telemetry<br/>one more system to operate"] --- GW
    TRACE["Correlation IDs and distributed tracing<br/>requirements, not options"] --- GW
```

**What this represents.** What a distributed topology looks like, with every permanent cost labelled on the edge that introduces it.

**Significant elements.** Each edge that was a function call is now an RTT with a timeout and a retry policy. There is no distributed transaction: a cross-service write is a saga with compensating actions and a state where only some of it happened. Each service owns its store, so a query that was a join becomes a fan-out. The `MESH` and `TRACE` nodes are the operational layer: two services need a load balancer, ten need a mesh, and a failure that spans four services without correlation IDs is diagnosed by reading source code.

**Why the costs are on the diagram.** A decision made on the case alone is premature adoption. The costs are roughly per-service and the benefits are roughly per-team-boundary — that asymmetry is the whole argument. For 1–5 engineers the per-service operational cost exceeds the team's capacity to absorb it, and the most likely outcome is the distributed monolith: services that must be deployed together, sharing a schema, paying every cost of distribution for none of the benefit.

**Variants.** Keep the topology until one of four reasons is named, current, and concrete: independent scaling with a measured difference, independent deployability with a real cadence conflict, isolation of failure a bulkhead cannot achieve, or team ownership. "The codebase is big" is a modularity problem; a large monolith with good modules is fine and a small set of badly-bounded services is not.

## 5. The event-driven outbox

```mermaid
sequenceDiagram
    participant S as Service
    participant DB as PostgreSQL
    participant OB as Outbox relay
    participant B as Broker

    S->>DB: BEGIN
    S->>DB: INSERT the order
    S->>DB: INSERT the outbox row (order.created)
    DB-->>S: COMMIT — one transaction, one outcome
    OB->>DB: SELECT rows WHERE published_at IS NULL
    DB-->>OB: a batch
    OB->>B: publish(order.created)
    B-->>OB: acknowledged
    OB->>DB: UPDATE outbox SET published_at = now()
    Note over OB,DB: mark published only after the acknowledgement —<br/>marking before it loses events on a relay crash
```

**What this represents.** A database write and its event being atomic, and the relay that publishes afterwards.

**Significant elements.** The two inserts share one transaction, so there is no "the order exists and the event never happened." The relay reads unpublished rows, publishes, then marks. Delivery is at-least-once, so the consumer must be idempotent by the publisher's event id. Old unpublished rows must be alerted on — a stuck relay is silent data loss with a complete audit trail — and the outbox must be trimmed or it becomes the largest table in the database.

**Why the design makes sense.** You cannot atomically commit to a database and publish to a broker. The alternatives are publish-after-commit (a gap on crash) or publish-before-commit (an event for a write that did not happen). The outbox needs no infrastructure beyond the database already in use; CDC trades the relay process for a database feature and a different operational surface.

**Variants.** Use an event when the work does not need to happen before the response returns, or there are or will be multiple unrelated consumers, or the reaction must survive a restart. Use a synchronous call when the caller needs the result to continue — turning a slow operation into an event because it is slow adds a queue without adding asynchrony; fix the slow operation.

## 6. Cache levels

```mermaid
graph TD
    B["Client / browser<br/>responses, assets, computed values<br/>one user"] --> CDN["CDN<br/>static assets, cacheable responses<br/>many users, Cache-Control and immutable filenames"]
    CDN --> APP["Application / in-process<br/>query results, computed values,<br/>external API responses, one instance"]
    APP --> DIS["Distributed cache (Redis)<br/>sessions, counters, shared query results<br/>all instances, with an access-control surface"]
    DIS --> DBP[("PostgreSQL<br/>buffer pool, plans, materialised views<br/>already a cache you already operate")]
    APP -->|"a measured, repeated, expensive read<br/>whose invalidation can be reasoned about"| DIS
    DBP -.->|"try this first"| APP
```

**What this represents.** The five levels, what each one actually caches, and where to stop.

**Significant elements.** The database at the bottom is the first answer: its buffer pool, its planner, and its materialised views are caches that reduce work without adding an invalidation problem for you. Most "we need Redis" conclusions are answered by an index, a materialised view, or a bounded query. The `APP → DIS` edge carries the whole justification rule: a cache must be measured, repeated, expensive, and invalidatable by reasoning.

**Why the levels are ordered this way.** Each level down is more shared and more stale-tolerant. Each level up costs more to keep correct. Four questions govern every cache — what is cached, how stale may it be, how is it invalidated, how is staleness detected — and if any answer is "we'll work it out," the cache is a bug with a latency benefit.

**Variants.** Never cache an authorization decision, at any level: a stale permission check is a security defect. Never cache a read whose staleness the product has not stated. A cache key that omits the actor or the tenant is an authorization defect produced by a key omission, and it bypasses the authorization check entirely because the check never ran on the cached path.

## 7. Queue consumer groups and dead-lettering

```mermaid
graph LR
    OB[("Outbox table")] --> R["Relay"]
    R --> Q["Broker topic<br/>partitioned by entity id"]
    Q --> CA["Consumer A"]
    Q --> CB["Consumer B"]
    CA -->|"backoff with jitter,<br/>classified as transient"| Q
    CB -->|"backoff with jitter"| Q
    CA -->|"a permanent failure, or attempts exhausted"| DLQ[("Dead-letter queue<br/>durable, inspectable,<br/>original message plus failure reason")]
    CB -->|"attempts exhausted"| DLQ
    DLQ -->|"an explicit, tested reprocessing operation"| Q
    DLQ -.->|"depth is monitored"| ALERT["An alert, on the pattern"]
```

**What this represents.** How work is distributed across consumers, and where a message that cannot be processed goes.

**Significant elements.** Each message goes to exactly one consumer in the group. A rebalance — adding or removing a consumer — reassigns ownership and may redeliver, which is one more reason consumers must be idempotent. Two exits from the retry path exist and they are chosen, not defaulted: a transient failure goes back to the queue with jittered backoff; a permanent failure or an exhausted attempt count goes to the DLQ. The DLQ is a to-do list, not a trash can, and a growing DLQ is a bug that has been made invisible.

**Why the design makes sense.** A queue with no DLQ is a queue where one bad message stops all traffic. Retrying a deterministic failure forever converts a bug into an outage. Throughput is bounded by the partition count, so consumers past it idle — size the partition count deliberately rather than discover it.

**Variants.** Visibility timeouts exist so a worker that dies mid-job gets its message redelivered; the timeout must exceed the worst-case run, and the acknowledgement must come only after the effect is committed — never in a `finally`. Every asynchronous step needs a stated behaviour for "the consumer cannot keep up": reject, block, or shed. An unbounded queue is a deferred outage that surfaces as a full disk.

## 8. The CQRS split, and its consistency caveat

```mermaid
graph LR
    CMD["Command"] --> WM["Write model<br/>optimised for invariants and atomicity"]
    WM --> SOT[("Source of truth<br/>PostgreSQL")]
    SOT -->|"outbox"| EV["Event stream"]
    EV --> RM["Read model<br/>optimised for the query shape"]
    RM --> PROJ[("Projection store<br/>eventually consistent")]
    PROJ --> QRY["List, search, dashboard read"]
    SOT -->|"read-your-writes stays on this path"| QRY
```

**What this represents.** Separating the write model from the read model, and the one read that must not move.

**Significant elements.** The write model is authoritative and optimised for invariants; the read model is a projection, rebuildable from the event log. The event stream between them is the cost, and the caveat is drawn as the bottom edge: the read that must see the author's own write stays on the source-of-truth path. "Eventual" is not a description of a system; it is a decision about what the user sees while it converges, and that decision needs a number and a visible state.

**Why the design makes sense.** Minimal CQRS is one authoritative relational store, an outbox, and one projection — legitimate and common. The full ceremony — separate command handlers, a message bus per direction, an event-sourced write model — is a much larger commitment, justified only when the write model genuinely needs to be an event log. Do not adopt it when the read and write shapes are the same: then the read model is a copy of the write model with an extra lag and an extra failure mode.

**Variants.** A search requirement needs a projection, not a separated write model. A read replica is a cheaper read/write split than CQRS, with the same read-your-writes obligation and a lag you must measure and alert on.

## 9. Partial failure: timeout, retry, circuit breaker

```mermaid
sequenceDiagram
    participant C as Client
    participant A as API
    participant D as Failing dependency

    C->>A: request
    A->>D: call with a timeout set from the caller's budget
    Note over A,D: call 1: slow, no response inside the timeout
    A-->>C: 504, the request is marked incomplete
    A->>D: retry, exponential backoff with jitter
    Note over A,D: call 2: 5xx — retryable, unlike a 4xx
    A-->>C: 503 with Retry-After
    Note over A: the breaker counts the failures and opens
    C->>A: the next request
    A-->>C: fail fast, the dependency is not called at all
    Note over A: cooldown, then one trial call — half-open
```

**What this represents.** The three mechanisms that must be designed together, and the order they fire in.

**Significant elements.** The timeout is set from the caller's latency budget, not from the callee's default; a call with no timeout is a call that hangs forever. The retry is bounded, backed off with jitter, and only for a retryable failure — never a 4xx that indicates a rejected request, and never an operation that has already had an effect. The breaker stops calling a dependency that is failing, so the caller fails fast and the failing dependency is not further loaded by retries.

**Why all three, together.** Each one alone makes things worse: a retry with no backoff amplifies an outage, and a caller that retries harder when a callee is slow is the mechanism by which a small failure becomes one. The two-generals problem is a proof, not a limitation — no finite message sequence reaches certainty — so the engineering answer is to decide who acts, make the action idempotent, and make the queryable result the resolution.

**Variants.** Do not add retry, fallback, or circuit-breaker logic unless the dependency is one that fails **and** you have defined the failure behaviour. A breaker around a dependency that has never failed is a circuit that never opens and code nobody has tested. Backpressure belongs here too: a queue with no bound grows until the disk fills, and every asynchronous step needs a stated response to "the consumer cannot keep up."

## 11. Failure modes

- **Reading the modular monolith as the recommendation and the microservices diagram as the alternative.** It is the reverse in practice: monolith is the default, splitting requires a stated, measured need.
- **Ignoring the cost annotations on the microservice edges.** They are the whole argument.
- **Treating the outbox sequence as optional ordering.** One transaction, publish after commit, mark after ack. Skipping a step loses an event.
- **Assuming the five cache levels are five caches to deploy.** Most systems need one, and only for a measured read.
- **Reading the partial-failure sequence as a pattern to copy verbatim.** The timeout and backoff numbers are yours to set.
- **Confusing the CQRS diagram's permission with its obligation.** The read-your-writes caveat on the edge is a product decision, not a footnote.

## 12. Related documents

| Document | Relationship |
|---|---|
| `skills/system-design/references/core.md` | §5 the diagram obligation; §7 the default shape |
| `skills/system-design/references/modular-monoliths.md` | §3–5 the module boundary and its enforcement, in §2 |
| `skills/system-design/references/microservices.md` | §2 the honest cost, §3 team size, §6 when you are asked to split |
| `skills/system-design/references/distributed-systems.md` | §1–3 the costs, §5 breakers, §6 consistency — §9 |
| `skills/system-design/references/event-driven-architecture.md` | §2 the outbox, §6 replay and DLQs |
| `skills/system-design/references/caching.md` | The four questions; staleness as a product decision |
| `skills/system-design/references/queues-and-messaging.md` | Delivery guarantees, visibility timeouts, poison messages |
| `skills/system-design/references/database-design.md` | §3 read/write split, §4 CQRS, §9 the source-of-truth diagram |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §6 | Stage 5, which requires these diagrams and their reasoning |
| `RULEBOOK/COMMUNICATION.md` §5 | The rule that governs every diagram in this file |