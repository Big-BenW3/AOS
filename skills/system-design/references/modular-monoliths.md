# Modular Monoliths

The default recommendation for a new system: **one deployable, deliberately modular.**

This is not a compromise between "monolith" and "microservices". It is a distinct structure with its own property: the module boundaries you would later turn into services, without the operational cost of having already turned them into services.

The quality-matrix row this reference answers is: *start from the actual data flow and operational needs; explain what each additional infrastructure component provides.* A modular monolith provides the boundaries. Nothing else.

## 1. The definition

> **One deployable process, containing multiple modules with explicit public interfaces, where each module owns a complete slice of a business concern.**

Three properties, and each one is doing real work:

| Property | What it buys |
|---|---|
| **One deployable** | No network between modules, no service mesh, no per-service ops, one rollback, one log |
| **Deliberately modular** | Each concern is contained: one responsibility, a public interface, testable in isolation |
| **Explicit interfaces** | A module's internals are unreachable, so the boundary is real rather than decorative |

It is the structure that satisfies `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §1: the simplest solution that is correct, reliable, and maintainable — because it is simple *and* it keeps the boundaries that make it maintainable.

## 2. Why this is the default

| Question | Answer for a modular monolith |
|---|---|
| Correctness | Transactions work. A write across modules is one transaction. No eventual consistency inside the process |
| Maintenance | A change is one module, tested in isolation, deployed with everything else |
| Operations | One process. One deployment. One rollback. One log. One on-call surface |
| Testing | Module tests run in-process with a fake port; no network, no orchestration |
| Decomposition | The module boundaries are already the service boundaries you would need |
| Reversal | Extracting a module into a service later is an addition, not an undo |

**The decisive argument is the last one but one:** drawing module boundaries well *now* means the thinking about boundaries is not wasted when a need appears later. You have already done the hard part.

## 3. How to draw module boundaries inside a monolith

Boundaries are drawn where **change is contained** (`architectural-principles.md` §2), not where the org chart is.

**The procedure:**

1. **Write the data flow.** Which entities exist, who reads them, who writes them, at what rate, with what consistency requirement, with what failure behaviour.
2. **Group by business capability, not by technical role.** Projects. Billing. Notifications. Identity. *Not* controllers, services, repositories.
3. **For each group, state one responsibility in a sentence.** If the sentence needs "and", the group is two modules.
4. **Define the public interface.** The exported functions and types. Everything else is unreachable.
5. **Define what it must not know about the others.** No reaching into another module's internals; no shared internal types.
6. **Check the boundary test.** Can its implementation change without editing another module? Can it be tested in isolation? (`architectural-principles.md` §3)
7. **Check the cost model.** Is change here *likely*? A boundary around something that changes once a year is a permanent cost for an annual benefit.

**The heuristic that produces the right answer:** draw the boundaries as though you were going to extract services, then keep them inside one process. The constraint that forces good boundaries — you would have to make a network call — is the constraint that makes you think carefully. Apply the thinking; skip the network.

## 4. The rule: module boundaries are the ones you would later turn into services

> **Draw module boundaries as the ones you would later turn into services. Draw them well now and the thinking is not wasted.**

This has three consequences that are easy to miss.

**First: a module's public interface must be the boundary, not a convenience function.** If module A calls a helper inside module B by importing its file, the boundary is decorative and the extraction is impossible without first repairing it.

```
src/
  modules/
    projects/
      api.ts          # the ONLY public surface
      domain.ts       # pure rules, no I/O
      persistence.ts  # the module's tables
      schema.ts       # invariants
    billing/
      api.ts  domain.ts  persistence.ts  schema.ts
    notifications/
      api.ts  domain.ts  persistence.ts  schema.ts
  platform/
    database.ts        # connection + transaction helper, shared by ALL modules
    jobs.ts            # the job table and runner
```

**Second: no module reaches into another module's tables.** Each module owns its own schema. A shared table is a boundary that does not exist, and it will be the thing that blocks an extraction. The one legitimate exception is `platform/`, which every module may use, and which is therefore the one dependency direction that must be kept flat and boring.

**Third: tests live at the boundary.** Each module is tested against a fake of its own persistence port and a fake of the modules it calls — never against the real database and never against another real module.

```ts
// The boundary is the test point.
test("createProject adds its owner in one transaction", async () => {
  const db = new FakeDatabase();                     // no Postgres, no network
  const projects = new ProjectsModule(db);
  const actors = new FakeActorsModule();

  const project = await projects.api.createProject(actors.owner(), { name: "Atlas" });

  expect(project.members).toHaveLength(1);           // the invariant is asserted
  expect(db.committed).toBe(1);                      // atomicity is asserted
  expect(db.rolledBack).toBe(0);
});
```

The test asserts the *invariant* and the *atomicity*, not the SQL. That is what a boundary test is.

## 5. Enforcing the boundary

A boundary that is a convention is not a boundary. Three enforcement levels, and only the third is a control.

| Level | Mechanism | Reliability |
|---|---|---|
| **Convention** | README, review comments | None. It decays |
| **Tooling** | A lint rule or a build-time dependency check | A local control — bypassable (`skills/git/references/hooks-and-automation.md` §5) |
| **Structure** | The module's `api.ts` is the only file imported from outside; enforced by an import boundary check in CI | The only one that holds |

The structural version is the one worth building: make the module's public surface the *only* importable surface, and check it in CI. If the compiler can see it, CI can reject it.

```console
# a CI check that rejects cross-module internal imports
$ npx eslint src/modules/billing --rule '{"no-restricted-imports": ["error", {
    "patterns": ["**/modules/*/persistence", "**/modules/*/domain"]}]}'
```

Conventions decay under schedule pressure; CI does not. Note that this is exactly the pattern in `RULEBOOK/SECURITY.md` — a control the user can disable is not a control.

## 6. The extraction path

When a module genuinely needs to become a service — because a stated need exists (`microservices.md` §1) — the path is short precisely because the boundaries were drawn well.

| Step | What happens | Cost |
|---|---|---|
| **1. State the need** | Scaling profile, failure isolation, deployability, or ownership. In a sentence that survives scrutiny. | None. And if it does not survive scrutiny, stop |
| **2. Freeze the interface** | The module's `api.ts` becomes the service contract. Its types are the schema | Low — the interface already exists |
| **3. Move the process boundary** | Extract the code into its own process. Calls that were function calls become HTTP or gRPC calls | The distributed-systems costs begin here (`distributed-systems.md` §1) |
| **4. Define the failure behaviour** | Timeout, retry, idempotency, what the caller sees. Every call site, individually | The real cost, and it is not small |
| **5. Split the deployment** | Its own pipeline, its own rollback, its own metrics, its own on-call surface | Permanent |
| **6. Record the decision** | Level 3: a new service boundary. Options, trade-offs, reversal cost | `RULEBOOK/DECISION-MAKING.md` §5 |

**What makes this cheap:** steps 2 and the first half of 4 were already done when the boundaries were drawn. **What makes it expensive:** steps 3–5, which are exactly the costs a modular monolith avoids by not distributing. That is the whole argument.

**And the asymmetry is the point:**

> **Extracting a module into a service later is an addition. Un-splitting a microservice architecture later is a rewrite.**

Once two components have separate databases, separate contracts, and separate deployments, merging them means merging data, reconciling consistency, recombining transactions, and removing a network boundary that everything has been written to tolerate. It is not the reverse of the extraction; it is a new project.

## 7. A worked module decomposition

**Requirement.** A small team tool: projects, members, invitations, activity feed, and an outgoing webhook. 40 users, ~200 requests a minute. One team of two.

**The data flow, written first:**

| Entity | Read by | Written by | Rate | Consistency |
|---|---|---|---|---|
| `project` | members, frequently | owner, rarely | ~50/s reads | Read-your-writes for the owner |
| `project_member` | all project views | owner, occasionally | — | Strong |
| `invitation` | invitee, owner | inviter, rarely | — | Strong |
| `activity` | project members, on view | any member action | ~10/s | Slightly stale acceptable |
| `webhook_delivery` | nobody (background) | the system | ~1/s | At-least-once |

**The decomposition:**

```mermaid
graph TB
    subgraph "One deployable process"
        HTTP[HTTP facade<br/>parse, authorize, map errors]
        P[projects module<br/>create, rename, archive]
        M[members module<br/>membership, roles]
        I[invitations module<br/>issue, accept, revoke]
        A[activity module<br/>append, read, project]
        W[webhooks module<br/>enqueue, deliver, retry]
        J[job runner<br/>drains the jobs table]
        HTTP --> P
        HTTP --> M
        HTTP --> A
        P --> M
        I --> M
        W --> J
        A -.->|reads| W
    end
    DB[(PostgreSQL<br/>jobs + outbox + activity)] --- HTTP
```

*What this shows:* six modules with explicit interfaces inside one process, plus one database and one job runner. **Why it makes sense:** each module owns a complete business concern and its own tables, so a change to invitation logic touches one directory. The webhooks module enqueues rows and the runner drains them — no broker, because the requirement is 1 delivery a second.

**Boundary test on `invitations`:**

1. **Responsibility:** issuing, accepting, and revoking an invitation to join a project.
2. **Must not know:** how the request arrived (HTTP, CLI, job), or how `projects` stores a project.
3. **Public interface:** `issueInvitation(actor, projectId, email)`, `acceptInvitation(token)`, `revokeInvitation(actor, id)`. Nothing else is reachable.
4. **Change without editing another module?** Yes — the token format, the expiry, and the mail template all live inside.
5. **Testable in isolation?** Yes — a fake members module and a fake mail adapter, no database.
6. **Contract?** The three function signatures. Internal types are not exported.
7. **Failure mode?** An expired token returns `InvitationExpiredError`; a duplicate issue returns the existing invitation (idempotent by `(project_id, email)`); the mail adapter's failure is retried by the job runner, and the failure is visible in `webhook_delivery`'s sibling table.

**What was deliberately not added, and why:**

| Not added | Why |
|---|---|
| A separate invitations service | No stated need. One team, one deployment, 200 rpm |
| Kafka or RabbitMQ | A jobs table and a runner covers 1 job a second |
| Redis | No measured, repeated, expensive read has been identified |
| A second database | PostgreSQL covers all five access patterns |
| A service mesh | Two hops do not need a mesh |

Each of those would have been a cost with no requirement behind it. Each becomes available later by extracting the relevant module, because the module boundary is already the service boundary.

## 8. Related documents

| Document | Relationship |
|---|---|
| `references/microservices.md` | The honest case for extracting, and the honest cost |
| `references/architectural-principles.md` §2–3 | Where boundaries are drawn and how they are tested |
| `references/database-design.md` | Where state lives; each module's tables |
| `references/event-driven-architecture.md` §2 | The outbox, for a module that must emit an event atomically |
| `skills/backend/references/background-jobs.md` | The job-runner mechanics the in-process runner in §7 is built on |
| `references/distributed-systems.md` §9 | The operational cost that extraction begins to pay |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.7–2.8, §3 | Appropriate abstraction; separation of concerns; the prohibition on a new process without a stated reason |
| `skills/product-engineering/references/technology-selection.md` §5 | "Start from the actual data flow" — the same rule, as a table |

## Failure modes

- **A monolith with no modules.** One `services/` directory and a shared `utils/` — a boundary-free monolith is a big ball of mud, and modularity was the whole point.
- **Modules drawn by technical role** (`controllers/`, `repositories/`) instead of by business capability.
- **A module's public interface that is really a convenience function**, with its internals imported from elsewhere.
- **Shared tables across modules**, which makes the boundary decorative and the extraction impossible.
- **A `platform/` module that grows business logic**, because it is the one thing every module may import.
- **Boundaries as a convention**, unenforced, decaying under schedule pressure.
- **An abstraction introduced for a module that has one caller** (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6).
- **Extracting a service without stating the need** — the Level 3 decision made silently.
- **Extracting without first defining the failure behaviour** — the most expensive form of "we'll handle it later".
- **Assuming the extraction is reversible.** It is not; un-splitting is a rewrite.