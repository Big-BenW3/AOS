# Microservices

The honest case and the honest cost. This reference states both, in that order, because a decision made on the case alone is the definition of premature adoption.

The rule that governs it:

> **A small team should not adopt microservices.**

And the Level 3 gate: introducing a service boundary requires the Owner's explicit approval (`RULEBOOK/CORE.md` §4.2). Presenting it as an implementation detail is recklessness (§4.3).

## 1. What genuinely requires them

Four reasons. Each must be named, current, and concrete in *this* system. "The codebase got big" is not one of them.

| Reason | The test that it is real |
|---|---|
| **Independent scaling** | One component's load profile genuinely differs from the rest — a stated, measured difference, not a projected one |
| **Independent deployability** | Two parts must release on different cadences, and coupling their releases is itself a cost |
| **Isolation of failure domains** | One part's failure must not take down the others, and a bulkhead inside one process cannot achieve it |
| **Team ownership** | Separate teams with separate release cycles and separate operational accountability |

**What is not on that list:**

- "It's the modern approach" (`RULEBOOK/DECISION-MAKING.md` §3).
- "The codebase is getting large." Size is a modularity problem; a large monolith with good modules is fine, and a small set of badly-bounded services is not.
- "We might need to scale later." That is speculation with a permanent cost (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3).
- "So teams can work independently." They can work independently on modules inside one process, if the boundaries are real.
- "So we can use different languages." One boundary's language is a permanent second toolchain to maintain, hire for, and secure.
- "It's what we did at my last place." Without checking that the context matches, this is fashion (`RULEBOOK/DECISION-MAKING.md` §3).

## 2. The honest cost

Every row is a permanent, operational cost paid from the day of adoption.

| Cost | The concrete mechanism |
|---|---|
| **A network everywhere** | Every former function call is now an RTT, a timeout, a retry policy, and a serialisation boundary (`distributed-systems.md` §1) |
| **Distributed transactions** | There are none. A cross-service write becomes a saga: a compensating action, a partial-failure state, and a reconciliation path |
| **A service mesh** | Two services need a load balancer. Ten need discovery, mTLS, retries, and telemetry — and each of those is a system to operate |
| **An operational burden per service** | One deployment, one pipeline, one dashboard, one set of alerts, one runbook, one on-call surface. Times N |
| **Versioned contracts** | Every boundary has a schema that must be versioned, evolved, and kept compatible across deployments |
| **Debugging difficulty** | A failure spans N services. Correlation IDs, distributed tracing, and a metrics stack become requirements, not options |
| **Data ownership** | Each service owns its store. A query that once was a join becomes a fan-out, a cache, or a denormalised copy |
| **Consistency decisions** | Cross-service reads are eventually consistent, so every one needs the decision `distributed-systems.md` §6 describes |
| **Testing difficulty** | Integration tests across services need orchestration; contract tests need maintaining; unit tests no longer cover the behaviour |
| **The team-size reality** | See §3 — the cost above does not scale with team size, but the benefit does |

**The distributed monolith** is the most likely outcome of premature adoption: services that must be deployed together, in order, or nothing works. Every cost of distribution with none of the benefit, and a change to a business rule still requires a coordinated release across N services.

## 3. The team-size reality

The costs above are roughly **per-service**. The benefits are roughly **per-team-boundary**. That asymmetry is the whole argument.

| Team size on one system | The realistic outcome |
|---|---|
| **1–5 engineers** | One deployable. The per-service operational cost exceeds the team's capacity to absorb it. A modular monolith is correct |
| **5–20 engineers** | Modular monolith, with the boundaries drawn well. Extract a service only when a stated need appears, and extract one at a time |
| **20–100 engineers, one codebase** | A monorepo with path-scoped ownership and scoped builds, extracting services where the ownership and failure boundaries genuinely differ |
| **100+ engineers with genuinely independent cadences** | Services can be justified — but only for the boundaries with a real reason, and only one at a time |

**The concrete question to ask:** *who will be paged for this service at 3am, and how many of those people are there?* If the answer is "the two people who built it", the operational cost is already unpayable and the scale argument needs to be very strong.

## 4. The comparison

| Dimension | Modular monolith | Microservices |
|---|---|---|
| **Deployment units** | 1 | N |
| **Failure domains** | 1 (bulkheads inside the process) | N, isolated — if the boundaries are real |
| **Cross-boundary transaction** | One local transaction | A saga with compensating actions |
| **Cross-boundary read** | A function call | An RTT, a timeout, and a retry policy |
| **Consistency** | Strong, by the database | Chosen per operation; often eventual |
| **Operational cost** | One pipeline, one dashboard, one on-call surface | N of each |
| **Independent deployability** | No — everything deploys together | Yes, for the parts with a real reason |
| **Independent scaling** | Process-wide | Per service |
| **Testing** | In-process, fast, with fakes at the ports | Contract tests + orchestration for integration |
| **Debugging** | One log, one trace | Correlation IDs and distributed tracing are requirements |
| **Reversibility** | High — a module can be extracted later | Low — un-splitting is a rewrite |
| **Fits** | Most systems, most teams | A stated need: scale, isolation, deployability, or ownership |
| **Level of the decision** | Level 1/2 — it is the default | **Level 3** — a new service boundary |

## 5. The failure modes of premature adoption

Each of these is a real, recurring outcome, not a hypothetical.

| Failure mode | Mechanism |
|---|---|
| **The distributed monolith** | Services deployed together, in order, sharing a database schema. Every cost, no benefit |
| **The accidental distributed transaction** | A cross-service write with no saga, no compensation, and no partial-failure state. It works until it does not |
| **The invisible outage** | A failure that spans four services, four logs, and no correlation IDs. Diagnosed by reading source code |
| **The N+**N+1 fan-out** | A query that was one join, now a fan-out across three services, each with its own latency and failure mode |
| **The schema drift** | Two services' versions of the same entity diverge, and nobody owns the truth |
| **The orphan service** | One service, one owner, one deployment, one pipeline, one dashboard — for a boundary that never needed to be a service |
| **The second toolchain** | One service in another language "because it fits the problem", permanently adding a build, a hiring pool, and a security surface |
| **The premature shard** | A database split before any measurement, so every query is now a cross-database join |
| **The ceremony** | Every change now requires a coordinated release across N services, and the release cadence collapses |

## 6. When you are asked to split

The requirement is rarely stated as "please add a service boundary". It arrives as:

- "We need to scale the notification path."
- "This part keeps breaking the app."
- "It's getting hard to change without deploying everything."
- "Can we use a different language for this part?"

**Respond by locating the reason, then answering the reason:**

| The ask | The underlying need | Often the cheaper answer |
|---|---|---|
| "Scale the notifications" | Independent scaling of one work profile | A job queue and a worker pool inside the same process; async work does not need a separate deployment |
| "It keeps breaking the app" | Isolation of a failure domain | A bulkhead, a timeout, a circuit breaker, and a defined failure behaviour — inside one process |
| "Hard to change without deploying everything" | Independent deployability | Better module boundaries plus a feature flag. Deployability is a release-pipeline problem before it is an architecture problem |
| "A different language for this part" | Heterogeneous stack | Almost never justified for one part. The second toolchain is a permanent cost across hiring, security, and build |

**Then present it correctly.** A service boundary is a Level 3 decision, and `RULEBOOK/DECISION-MAKING.md` §6 and `RULEBOOK/COMMUNICATION.md` §4.3 supply the structured format:

```markdown
**Q: Extract the notification module into its own service now?**
Why it matters: a service boundary is a permanent contract, a version, a failure
mode, and an operational dependency. It is Level 3 and it is expensive to reverse.
Options:
  A. Keep the module; add a bounded worker pool and a circuit breaker around the
     provider, inside the process.
     + zero operational cost; deploys with everything else
     - shares the process's failure and scaling profile
  B. Extract the module into its own deployment, consuming the same job table.
     + independent scaling and failure isolation for notification work
     - a network boundary, a contract to version, a deployment to run, and a
       second failure mode to define
  C. Do nothing.
     + no cost today
     - the failure mode that prompted the question remains unhandled
My recommendation: A. It addresses the stated failure directly, costs nothing
operationally, and leaves B available later — the module boundary is already the
service boundary, so the extraction is cheap when a measurement justifies it.
Trade-off accepted: we do not get independent scaling for notifications until
we measure a need for it.
Requires your approval: yes. (Level 3 — introduces a service boundary.)
```

Note what that presentation does: it offers the thing that was asked for, a cheaper alternative that addresses the same need, and the do-nothing option. It never presents one option as a question.

## 7. Related documents

| Document | Relationship |
|---|---|
| `references/modular-monoliths.md` | The default, and the extraction path when a need appears |
| `references/distributed-systems.md` | The costs §2 lists, in the detail needed to design them |
| `references/architectural-principles.md` | The boundaries that would become services |
| `references/database-design.md` | Where state lives; why a shared schema blocks an extraction |
| `RULEBOOK/CORE.md` §4.2 | A new service boundary is Level 3 |
| `RULEBOOK/DECISION-MAKING.md` §3, §6 | Prohibited bases for a decision; how to present |
| `skills/product-engineering/references/technology-selection.md` §5 | "Start from the actual data flow"; the microservices row of the infrastructure table |

## Failure modes

- **Adopting microservices for a scale that does not exist.**
- **The distributed monolith** — services deployed together, sharing a schema.
- **A service boundary decided by framework availability** or a conference talk.
- **The team-size reality ignored** — two people operating eight services.
- **A shared database across services**, which is an extraction that did not happen.
- **An accidental distributed transaction** with no saga and no compensation.
- **A second toolchain for one component.**
- **A service extracted before its failure behaviour was defined.**
- **A service boundary approved as though it were an implementation detail.**
- **One service extracted while the boundaries elsewhere remain decorative**, so the coordination cost is unchanged and the operational cost has doubled.
- **The premature shard** that follows from a premature service.
- **Believing the extraction is reversible.** It is not; un-splitting is a rewrite.