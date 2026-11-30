---
name: system-design
description: Use when deciding or reviewing the structure of a system — modular monolith vs microservices, event-driven architecture, caching, queues and messaging, distributed-systems behaviour, and data partitioning. Also use when producing the Stage 5 design output, when a boundary or service split is proposed, or when an architecture change needs a Level 3 authority gate and a written decision record.
---

# System Design

## 1. Skill identity and objective

This skill owns the shape of the system: what the components are, where the boundaries fall, how state is held, how failure propagates, and what each decision costs. It supplies the decomposition reasoning that every other skill then implements.

The governing principle:

> **Design for the requirement you have, in a shape that can be extended, and no further.**

That sentence is the strongest test in `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3, and it resolves most arguments in this domain. Start from a monolith. Split a module out only when a stated, measured need exists — deployability, a divergent scaling profile, failure isolation, or team ownership — and record what that need was (`references/modular-monoliths.md`).

The default shape, stated by `references/modular-monoliths.md` and endorsed here:

> **One deployable process, deliberately modular, with a relational database as the source of truth.**

Everything else — a second process, a queue, a cache, a second database, a broker, a shard — is added against a stated need, recorded, and reversible if possible. An architecture the Owner cannot review is an architecture chosen by accident, so **a design that cannot be explained in a diagram and a decision record has not been designed**.

## 2. Activation conditions

Load this skill when the work involves any of:

- A new system or service, or a substantial change to an existing one's structure.
- A proposed service boundary, module extraction, or new process.
- A choice between a monolith, modular monolith, microservices, or an event-driven design (`references/tradeoff-analysis.md`).
- Caching, queues, messaging, event sourcing, or a second datastore (`references/caching.md`, `references/queues-and-messaging.md`).
- Distributed behaviour: consistency, replication, partitioning, consensus, failure modes (`references/distributed-systems.md`).
- Capacity, latency budgets, load profiles, or a scaling decision.
- Producing the Lifecycle Stage 5 design output, or a Level 3 architecture change (`RULEBOOK/CORE.md` §4.2).

Do not load it for an implementation task inside an existing, validated architecture — build to the architecture that exists and record disagreements (`RULEBOOK/CORE.md` §3.2). Do not load the whole set either: the routing in §5 loads one document per question.

## 3. Engineering principles

1. **Start from a monolith; split only on a stated, measured need.** A service boundary is a permanent cost — deployment, network, consistency, and on-call (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3).
2. **Draw boundaries where change is likely to be contained** — around data access, external integrations, and pure business rules (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.8).
3. **Design the failure behaviour, not the happy path.** Every dependency has a blast radius, a timeout, a retry policy, and a degraded mode (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.10).
4. **No distribution without a reason it cannot be a module.** A distributed monolith carries the cost of both and the benefit of neither (`references/microservices.md`).
5. **Consistency is a design decision, stated per operation**, not inherited from the datastore's default (`references/distributed-systems.md`).
6. **Every architecture change is Level 3.** It requires the Owner's explicit approval before execution, presented as options with trade-offs (`RULEBOOK/CORE.md` §4.2, `RULEBOOK/DECISION-MAKING.md`).
7. **Data flow first, infrastructure second.** Start from the actual data flow and the operational needs; only then decide what infrastructure exists. A diagram box you cannot fill with a requirement is a box to delete (`references/core.md` §3).
8. **The design output is a contract, not a sketch** — component decomposition, data model, failure behaviour, security boundaries, decision record, and diagrams (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFEICYCLE.md` Stage 5, `references/core.md` §4).

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Decomposition | Components named with their responsibilities, and the boundary justified — a decision it hides, not a box on a diagram |
| Data model | Where each piece of state lives, who owns it, how it is replicated or partitioned, and what consistency it gets |
| Failure behaviour | Per dependency: timeout, retry, circuit behaviour, degraded mode, and the blast radius |
| Security boundaries | Trust boundaries drawn explicitly, each crossing authenticated and authorized, least privilege between services |
| Capacity | Expected load, growth path, and the measurement that will show the current shape failing |
| Communication | Synchronous calls, queues, and events each chosen for a stated reason, with the ordering and delivery guarantees named |
| Reversibility | What this decision makes expensive to undo, and what the exit path is (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.12) |
| Operability | How the design is observed, alerted on, and run — interfaces, not intentions |
| Record | A decision record per significant choice, with the options and the reason |

## 5. Decision-making guidance

The first decision is whether the system needs more than one deployable unit at all.

| Symptom | Correct answer |
|---|---|
| "Microservices will scale better" | Not until a stated scaling profile differs per component, or a stated deployability or isolation need exists (`references/microservices.md`). |
| "A service per entity, for cleanliness" | No. A boundary that hides no decision is a network call and a deploy. |
| "Event sourcing for the whole system" | Not until a stated requirement to replay history exists; an event log is a cost paid on every read (`references/event-driven-architecture.md`). |
| "Kafka future-proofs this" | Not until multiple independent consumers need the same event stream durably (`references/queues-and-messaging.md`). |
| "A cache in front of the database" | Not until a measured, repeated, expensive read exists whose invalidation can be reasoned about (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3). |
| "Shard it" | Not while a single instance with a proper index is untested (`references/database-design.md`). |
| "Split this module out" | Yes only when the need is stated and measured. Then it is a Level 3 approval before it is code. |

Then the mechanism decisions — queue vs direct call, cache policy, read replica, event schema, consensus protocol — are Level 2: investigate, recommend, state the trade-off, proceed, and record it. **Every major architectural change, service-boundary introduction or removal, fundamental technology change, and significant database restructuring is Level 3** (`RULEBOOK/CORE.md` §4.2). Present the options; never announce the design.

## 6. Native language/framework capabilities

- **Architectural styles** — layered, modular monolith, microservices, event-driven, CQRS; what each buys and what each costs (`references/architectural-principles.md`, `references/tradeoff-analysis.md`).
- **Modular monoliths** — module boundaries inside one deployable unit, and the conditions that justify extracting one (`references/modular-monoliths.md`).
- **Microservices** — service boundaries, the distributed-monolith failure, data ownership per service, and the operational floor each service creates (`references/microservices.md`).
- **Event-driven architecture** — events as facts, eventual consistency, sagas, ordering, and idempotent consumers (`references/event-driven-architecture.md`).
- **Queues and messaging** — delivery guarantees, ordering, dead-lettering, back-pressure, and when a queue is the wrong answer (`references/queues-and-messaging.md`).
- **Caching** — cache-aside vs write-through, invalidation, staleness budgets, and cache coherence (`references/caching.md`).
- **Distributed systems** — consistency models, replication, partitioning, consensus, clock and ordering assumptions, and the failure modes each implies (`references/distributed-systems.md`).
- **Data design at scale** — denormalisation, read replicas, partitioning, and the cost of each (`references/database-design.md`, `skills/database-engineering/`).

## 7. Recommended implementation patterns

- **The five-step design process, in order** (`references/core.md` §2): identify entities and boundaries; define failure behaviour; choose the data model; decide where state lives; record the decisions. Skipping forward is the most expensive mistake at Stage 5, because every later step inherits an earlier error.
- **The Stage 5 design output, every time**, containing: component decomposition with responsibilities and justifications; the data model and ownership map; defined failure behaviour per dependency; security and trust boundaries; a decision record with the options considered; and diagrams (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFEICYCLE.md` Stage 5, `references/core.md` §4).
- **A diagram that is explained.** Per `RULEBOOK/COMMUNICATION.md` §5, use Mermaid for structural and behavioural diagrams, keep one idea per diagram, and never hand over an unexplained diagram — state what each element is and why the design makes sense.
- **A latency and capacity budget** stated per critical path, with the measurement that will show it being exceeded.
- **Failure modes enumerated, not feared**: per dependency, what happens when it is slow, wrong, or absent, and what the user sees (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.2, §2.10).
- **A decision record per significant choice** — question, options with advantages and disadvantages, consequences, risks, recommendation, and what required approval (`RULEBOOK/DECISION-MAKING.md` §5).
- **The reversible option when two are close.** Prefer the one that can be undone (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.12).

## 8. Anti-patterns

- **A service per entity**, each reachable only through six others.
- **A distributed monolith** — services that must be deployed together, share a database, and call each other synchronously.
- **A microservice split with no operating story** — each service needing its own pipeline, alerting, on-call, and secret rotation, none of which exists.
- **Premature caching and premature queues** — the cache added before the measurement, the queue added to move twenty milliseconds.
- **Event sourcing everything**, so every read reconstructs state from a log nobody prunes.
- **Consistency assumed** — "the database handles it" said of a system whose reads now cross three stores.
- **A design presented as an announcement** — a diagram and a decision, with no options and no trade-offs, and no approval sought.
- **A diagram with no explanation**, so the Owner reviews a picture.
- **A boundary drawn on a diagram with no decision behind it** (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3).

## 9. Good and bad examples

### Bad — a distributed system with no stated need

```text
Requirement: an internal tool with 40 users and three read paths.

Proposed:  api-gateway -> auth-svc -> user-svc -> project-svc -> billing-svc
                       \-> cache-svc -> redis          (three instances, no cluster)
                       \-> event-bus -> worker -> notification-svc
           Each service has its own PostgreSQL database; user-svc calls
           project-svc synchronously on every request.

Cost: 6 deployables, 6 pipelines, 4 databases, and a user request that now
      crosses 4 network boundaries to render one page.
Need it addresses: none stated.
```

### Good — the same requirement, shaped to extend

```text
Requirement: an internal tool with 40 users today, 3 read paths, and a
possible future public API.

Shape:  One deployable modular monolith.
         app/
           modules/identity      (auth, sessions, users)
           modules/projects      (projects, memberships, workflow)
           modules/billing       (invoices, usage)
           modules/notifications (outbox table drained by one worker)
         shared/ PostgreSQL, one schema per module's tables, FK constraints
         across modules permitted only through the module's own interface.

Why: the boundaries are drawn where change is likely to be contained, so the
      extract-later path is a module boundary, not a rewrite. The worker and
      the outbox exist because sending mail must not block the request, not
      because the future might.

Extraction trigger, stated now: when project rendering is deployed more than
      twice as often as billing, projects becomes its own deployable.
```

The reasoning, the failure behaviour, and the trade-off analysis belong in the design record, and the decomposition appears in a diagram (`RULEBOOK/COMMUNICATION.md` §5)).

## 10. Performance considerations

- **Stated budgets beat measured optimism.** Latency and throughput budgets per critical path, with the measurement that will show the shape failing (`references/caching.md`, `references/distributed-systems.md`).
- **Network is a new failure mode** once it exists: timeouts, retries, partial failure, and tail latency are design inputs, not operational surprises.
- **Consistency has a latency cost**, and so does replication; state which one each operation buys (`references/distributed-systems.md`).
- **Caching is a staleness budget you are granting silently** — with a TTL and an invalidation rule or not at all (`references/caching.md`).
- **Horizontal scaling is a property of statelessness**, not of container count (`skills/backend/references/scalability.md` §2–§4)).
- **Report capacity measurements with the method** before claiming a design scales (`RULEBOOK/DELIVERY-STANDARDS.md` §5)).

## 11. Security considerations

- **Trust boundaries are explicit, and every crossing is authenticated and authorized.** No service trusts another because it is inside the network (`RULEBOOK/SECURITY.md` §3, §14)).
- **Least privilege between components** — a worker with the same credentials as the API is a lateral path.
- **Secrets come from a secret manager at runtime**, never from an image, a repo, or a log (`RULEBOOK/SECURITY.md` §7)).
- **Data classification drives placement**: what is sensitive, where it may live, and what may cross a boundary are decisions recorded before the split (`RULEBOOK/SECURITY.md` §7–§8, §12)).
- **A queue or event stream is a data store.** Payloads carry production data and inherit its retention and access rules (`references/queues-and-messaging.md`).
- Where a design preference appears to conflict with a security rule, **SECURITY holds** and the conflict is reported (`RULEBOOK/CORE.md` §7)).

## 12. Testing expectations

- **Contract tests at every boundary** — the seam a module or service exposes is tested against its consumers (`skills/testing/references/integration-testing.md`).
- **Failure behaviour is tested, not described**: the dependency that times out, returns garbage, or returns a partial result.
- **Migration and rollout paths are rehearsed** in an environment that shares the promotion path, including the rollback (`skills/devops-infrastructure/`).
- **Capacity is verified against the budget** with a measurement, not asserted from the design document.
- **New system or service** means the full suite plus architecture documentation and a runbook (`RULEBOOK/DELIVERY-STANDARDS.md` §1)).
- **Evidence owed**: the design record, the explained diagrams, the measurements taken, and what could not be verified.

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/CORE.md` | §4.2 the Level 3 gate for every architecture change; §3.2 an existing architecture is validated, not replaced |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFEICYCLE.md` | Stage 5 — where this skill's output is produced and what it must contain |
| `RULEBOOK/COMMUNICATION.md` | §5 the diagram and explanation obligation; §4 the structured decision presentation |
| `RULEBOOK/DECISION-MAKING.md` | §5 decision records; §4 the authority levels |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.8 boundaries, §2.10 reliability, §3 anti-overengineering, §2.12 reversibility |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §1's top consequence tier for a new system or service; §5 evidence |
| `skills/product-engineering/references/technology-selection.md` | The selection procedure this skill's architecture decisions defer to |
| `skills/backend/`, `skills/database-engineering/`, `skills/frontend/` | The implementation layers that realise the design |
| `skills/devops-infrastructure/` | The operating cost each boundary creates — pipelines, environments, rollback |
| `skills/testing/` | The contract and integration layers that prove the boundaries hold |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry doc: what this skill covers, the five-step design process, the data-flow-first rule, the required outputs, the diagram obligation, the neighbour boundaries, and the default shape | Starting any system-design work |
| `references/architectural-principles.md` | Separation of concerns as a system property, choosing boundaries where change is contained, the boundary test, dependency direction and layering, the cost model of a boundary, and a worked bad boundary fixed | Deciding how a system should be shaped |
| `references/tradeoff-analysis.md` | The discipline, choosing the dimensions that matter here, finding the actual constraint, stating the trade-offs accepted, the decision record, reversibility as the tie-breaker, and worked monolith-vs-microservices and sync-vs-async examples | Any decision with more than one defensible answer |
| `references/modular-monoliths.md` | The definition, why this is the default, how to draw module boundaries, the rule that module boundaries are the ones you would later turn into services, enforcing the boundary in CI, the extraction path, and a worked decomposition | The default starting shape, and the trigger to split |
| `references/microservices.md` | What genuinely requires services, the honest cost, the team-size reality, the comparison table, the failure modes of premature adoption, and what to do when you are asked to split | Proposing or reviewing a service split |
| `references/event-driven-architecture.md` | Events vs commands vs messages, the outbox and atomicity, eventual consistency and what the user sees, idempotency and ordering, schema evolution, replay and dead-letter queues, when a synchronous call is simply correct, the operational cost of a broker | Considering an event-driven design |
| `references/queues-and-messaging.md` | A queue as a dependency that must justify itself, delivery guarantees and their consequences, ordering and partitioning, consumer groups, poison messages and dead-lettering, visibility timeouts and duplicates, the outbox, backpressure, the broker as an operational commitment | Adding asynchronous communication |
| `references/caching.md` | The invalidation problem stated honestly, cache levels, invalidation strategies and their correctness cost, the staleness tolerance decision, thundering herd and single-flight, cache-key design and the collision hazard, the CDN case, when a cache is justified | Adding any cache tier |
| `references/distributed-systems.md` | What distribution costs before any benefit, the two-generals problem in practice, retries timeouts and idempotency, backpressure, circuit breakers, consistency models and what "eventual" requires, CAP reframed, bulkheads and graceful degradation, the operational cost | Any component that must agree across processes |
| `references/database-design.md` | Where state lives and why, the source of truth, read/write split, CQRS as an explicit decision, when a second database is justified, partitioning and sharding as a last resort, the consistency model the store actually provides, database as source of truth versus projection | The data model at scale |

Where a row and a RULEBOOK document appear to disagree, the RULEBOOK holds (`RULEBOOK/CORE.md` §7). Every boundary drawn here is implemented by a skill elsewhere: `skills/backend/` for the code inside a boundary, `skills/database-engineering/` for how state is stored and indexed.

## 15. Completion and quality criteria

A design artifact is complete when:

- [ ] The requirement it serves is stated, and the design is sized to it — nothing further (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3).
- [ ] Every boundary and component is justified by the decision it hides, not by a diagram.
- [ ] The Stage 5 output exists: decomposition, data model and ownership, failure behaviour, security boundaries, decision record, diagrams.
- [ ] Every diagram is explained — what it represents, what each element is, and why the design makes sense (`RULEBOOK/COMMUNICATION.md` §5).
- [ ] Failure behaviour is defined per dependency: timeout, retry, degraded mode, blast radius, and what the user sees.
- [ ] Trust boundaries are explicit, and every crossing is authenticated and authorized with least privilege.
- [ ] Capacity and latency budgets are stated, with the measurement that will show the shape failing.
- [ ] The options that were rejected are recorded with the reason, and the reversibility of the chosen one is named.
- [ ] The authority level was respected: any Level 3 change was approved before execution, not after.
- [ ] The design is specific enough to be argued with: an experienced engineer could point at a boundary or a trade-off and disagree (`references/core.md` §4).
- [ ] What could not be verified is stated plainly (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2).