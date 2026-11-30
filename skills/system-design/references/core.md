# System Design â€” The Core Discipline

System design decides how a system is structured: which components exist, what each is responsible for, what it must not know about the others, where state lives, and what happens when each part fails.

It is the Lifecycle Stage 5 activity. Its purpose is to make the expensive-to-reverse decisions before anyone implements around them, and to make them in a form another engineer can argue with.

This is the entry document for the skill. Read it before any other reference in this folder.

## 1. What this skill covers

| Question | Reference |
|---|---|
| What boundaries should exist, and how do I know a good one? | `architectural-principles.md` |
| What does distribution cost before any benefit? | `distributed-systems.md` |
| What is the default shape? | `modular-monoliths.md` |
| When do services genuinely earn their cost? | `microservices.md` |
| Should work be asynchronous, and how do events stay correct? | `event-driven-architecture.md` |
| When is a cache justified, and how is it invalidated? | `caching.md` |
| When is a queue justified, and how is delivery correct? | `queues-and-messaging.md` |
| Where does state live, and when is a second store justified? | `database-design.md` |
| How do I compare and record an architectural decision? | `tradeoff-analysis.md` |

## 2. The design process

Five steps, in this order. Skipping forward is the most expensive mistake available at Stage 5, because every later step inherits an earlier error.

```mermaid
graph LR
    A[1. Identify entities and boundaries] --> B[2. Define failure behaviour]
    B --> C[3. Choose the data model]
    C --> D[4. Decide where state lives]
    D --> E[5. Record the decisions]
```

**1. Identify entities and boundaries.** What are the domain objects? What operations do they support? Which operations must be atomic together? Where does change get contained â€” around data access, around an external integration, around pure business rules? Name each candidate component with one sentence of responsibility. If you need "and", split it.

**2. Define failure behaviour.** For each external dependency and each boundary: what happens when it is slow, wrong, or absent? `RULEBOOK/ENGINEERING-PHILOSOPHY.md` Â§2.2 is absolute: if you cannot state it, you have not designed it.

**3. Choose the data model.** Data structures outlive code. Entities, invariants, and the operations that must be atomic together. The store follows the model, not the other way around (`skills/database-engineering/references/schema-design.md` is the authority for the schema itself).

**4. Decide where state lives.** What is the source of truth? What is a projection, a cache, or a derived view? What is the consistency requirement of each read? `database-design.md` covers this in depth.

**5. Record the decisions.** Every significant choice, with the rejected alternatives and the trade-offs accepted, per `RULEBOOK/DECISION-MAKING.md` Â§5.

Steps 1â€“4 are the design. Step 5 is what makes the design reviewable later, and it is the step most often skipped.

## 3. The data-flow-first rule

> **Start from the actual data flow and the operational needs. Only then decide what infrastructure exists.**

Write this down before choosing any component:

| Question | What it determines |
|---|---|
| Which entities exist? | The data model and the persistence requirements |
| Who reads them, and how often? | Read patterns, caching justification, indexing needs |
| Who writes them, and at what rate? | Write patterns, contention, whether a queue is warranted |
| What consistency does each read need? | Whether eventual consistency is acceptable, and what the user sees |
| What must be atomic together? | Transaction boundaries and the outbox requirement |
| What happens when a dependency fails? | Timeouts, retries, idempotency, backpressure, and the user-visible behaviour |
| Who operates it, and what gets paged? | Operational cost â€” the part that never goes away |

**An architecture diagram with a box you cannot fill with a requirement is a box to delete.** Run that test over the diagram before presenting it.

## 4. The outputs required

`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§6 lists what Stage 5 must produce. This is the concrete form.

| Output | What it looks like | Where it lives |
|---|---|---|
| **Component decomposition** | A list, each with a one-sentence responsibility, plus what it must not know | The design doc |
| **Data model** | Entities, invariants, atomicity requirements | `skills/database-engineering/references/schema-design.md` |
| **Failure behaviour** | Per dependency: timeout, retry policy, idempotency, user-visible result | The design doc |
| **Security boundaries** | What is trusted at each layer, where authorization is decided | The design doc, `RULEBOOK/SECURITY.md` Â§3 |
| **Decision records** | Options, criteria, trade-offs, reversal cost | `docs/decisions/` or the handoff |
| **Diagrams** | Component, sequence, and state diagrams for anything non-obvious | The design doc, each with an explanation |

The completion criterion is the one people find uncomfortable: **an experienced engineer could read the design and disagree *specifically* â€” pointing at a boundary or a trade-off â€” rather than only saying "looks fine."** If the only possible feedback is approval, the design is too vague to build on.

## 5. The diagram obligation

> **An architecture nobody can picture is an architecture nobody can review.**

This is `RULEBOOK/COMMUNICATION.md` Â§5, applied. Draw the structure, then explain the drawing.

**Every diagram carries:**

- **What it represents** â€” which aspect of the system, and which question it answers.
- **What each significant element is** â€” a component, a store, a boundary, an actor.
- **Why the design makes sense** â€” the reasoning, not just the picture.

The two shapes that do most of the work:

```mermaid
graph TB
    subgraph "One deployable process"
        M1[HTTP module]
        M2[Domain module]
        M3[Integration module]
        M4[Job runner]
        M1 --> M2 --> M3
        M2 --> M4
    end
    DB[(PostgreSQL)] --- M2
    EXT[External API] --- M3
```

*What this shows:* four modules with explicit interfaces inside one process, one database, one external integration. The HTTP module validates and routes; the domain module holds the business rules and knows nothing about HTTP; the integration module owns the external dependency's timeout, retry, and failure translation; the job runner drains a table. **Why it makes sense:** each module can be changed and tested without editing the others, and each is the boundary that would become a service if a stated need appeared. The process boundary is drawn last, on evidence.

```mermaid
sequenceDiagram
    participant C as Client
    participant A as API
    participant D as Database
    C->>A: POST /orders (idempotency key)
    A->>D: BEGIN; SELECT existing order by key
    alt already exists
        D-->>A: existing order
    else new
        A->>D: INSERT order + outbox row
    end
    D-->>A: COMMIT
    A-->>C: 201 / 200 (same body)
```

*What this shows:* a retry is safe because the idempotency check and the insert share a transaction. **Why it makes sense:** the check outside the transaction would race, and two concurrent retries would each see "not found" and each insert â€” the duplicate the transaction prevents.

**One idea per diagram.** A diagram showing boundaries, data flow, and failure modes in one picture shows none of them clearly.

## 6. The relationship to the neighbouring skills

Three neighbours, and the division must be respected or the documents contradict each other.

| Neighbour | Owns | This skill's boundary |
|---|---|---|
| `skills/database-engineering/` | Schema design, indexing, migrations, transactions, query quality | System design decides **where state lives and what consistency it needs**; database-engineering decides how it is stored and indexed |
| `skills/backend/` | API design, background jobs, error handling, scalability technique | System design decides **whether a boundary exists**; backend decides how the code inside it is shaped |
| `RULEBOOK/DECISION-MAKING.md` | How options are compared, recorded, and at what authority level | System design supplies **the options and the trade-offs**; DECISION-MAKING supplies the mechanics |

`database-design.md` builds on `skills/database-engineering/references/schema-design.md` and cross-references it rather than repeating it. The same applies everywhere: **a boundary drawn here is implemented by a skill elsewhere.**

## 7. The default

The starting point for almost every system in this repository is:

> **One deployable process, deliberately modular, with a relational database as the source of truth.**

Everything else â€” a second process, a queue, a cache, a second database, a broker, a mesh, a shard â€” is added against a stated need, recorded, and reversible if possible. `modular-monoliths.md` explains why; `microservices.md` explains the exception.

## 8. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§6 | The stage this skill executes, and its required outputs |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` Â§2â€“3 | Â§1 the governing principle; Â§3 the anti-overengineering rules â€” the source of every prohibition here |
| `RULEBOOK/DECISION-MAKING.md` Â§2, Â§5 | Evaluation dimensions and the decision record |
| `RULEBOOK/CORE.md` Â§4 | The authority levels; Â§4.2 makes architecture changes Level 3 |
| `RULEBOOK/COMMUNICATION.md` Â§5 | The diagram obligation |
| `RULEBOOK/SECURITY.md` | Boundaries, trust, and controls â€” overrides every preference here |
| `skills/product-engineering/references/technology-selection.md` Â§5 | "Start from the actual data flow and operational needs" â€” the same rule, stated as a table |

## Failure modes

- **Choosing infrastructure before writing the data flow.**
- **A boundary drawn from the org chart** rather than from where change is contained.
- **Failure behaviour undefined**, so the design is incomplete and nobody has noticed.
- **A diagram with no explanation**, or one that shows three ideas at once.
- **A design presented as a conclusion** rather than as options with trade-offs.
- **The default shape skipped** in favour of a fashionable one.
- **A boundary that cannot be tested in isolation** â€” it is decorative.
- **Deciding the store before the data model.**
- **A component whose responsibility needs the word "and".**
- **No decision records**, so the reasoning exists only in a conversation that has scrolled away.
- **A design whose only possible feedback is approval.**