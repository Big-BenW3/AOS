# Architectural Principles

Boundaries are the primary architectural decision. Everything else — the data model, the deployment, the failure behaviour — follows from where they are drawn and how strictly they are enforced.

This reference covers what makes a boundary good, the cost model of a boundary, dependency direction, the boundary test, and a worked before/after of a boundary drawn wrongly.

## 1. Separation of concerns is a system property

> **Separation of concerns is not a property of a file. It is a property of the system.**

A system has separated concerns when a change to one concern requires editing one component. A codebase with small functions in one 4,000-line file has no separation of concerns; it has small functions.

The measurable version:

| Question | Yes means |
|---|---|
| Can this component's implementation change without editing another? | The boundary is real |
| Can it be tested in isolation? | The boundary is real |
| Can you name its one responsibility in a sentence? | The boundary is correctly drawn |
| Can you name what it must *not* know about the others? | The boundary is correctly drawn |

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.8 states the same test from the philosophy side: *can you change this component's implementation without editing another component, and can you test it in isolation? If not, the boundary is decorative.*

## 2. Boundaries chosen where change is contained

Not where the org chart is. Not where the framework's tutorial puts them. Not where the database's tables happen to cluster.

**Change is contained around:**

| Location | What it contains |
|---|---|
| **Data access** | How a record is read and written — the query, the index, the connection |
| **External integrations** | A third-party API, a payment provider, a webhook — the part that will change when they do |
| **Pure business rules** | The policy that changes when the product does, with no I/O |
| **Delivery mechanism** | HTTP, CLI, queue consumer — how a request arrives, which changes independently of the logic |

**Change is *not* contained around:**

- layers named after technical types (`utils/`, `helpers/`, `managers/`) — a `utils/` holding string helpers, database access, and date formatting is one component with three names.
- the org chart, unless the organisation genuinely owns separate lifecycles — and even then, the boundary must also contain change.
- the current implementation. A boundary that mirrors exactly what exists today will be wrong the moment the requirement changes.

**The reason the org-chart boundary fails:** it is drawn from *who* rather than from *what changes*. When two teams both need to change the same rule, the boundary stops the change, and the fix is always to cross it.

## 3. The boundary test

Apply this to every proposed boundary, before it is drawn.

```markdown
## The boundary test — [component name]

1. **Responsibility in one sentence.**
   "The Projects module owns project creation, renaming, archiving, and membership."

2. **What it must not know about the others.**
   It must not know how a request arrived (HTTP, CLI, job) or how a project row is
   stored. It returns domain results; the caller translates.

3. **Its public interface.**
   - createProject(actor, input) -> Project | DomainError
   - archiveProject(actor, projectId) -> void | DomainError
   Nothing else is reachable. No shared internal types, no direct queries.

4. **Can its implementation change without editing another module?**
   Yes — swapping the query layer or adding a validation rule touches only this
   module's internals.

5. **Can it be tested in isolation?**
   Yes — a test double for the persistence port, no HTTP, no database.

6. **What is the contract version?**
   The exported function signatures. Internal types are not exported.

7. **What is the failure mode at this boundary?**
   An invalid input returns a DomainError; an infrastructure failure is translated
   to an InfrastructureError at the edge. Callers never see a raw SQL error.
```

Every "no" in that list is a boundary to redraw. The most common fail is item 6: **a boundary with no stated contract is a boundary that will be crossed accidentally.**

## 4. Dependency direction and layering

Dependencies flow in one direction, toward the domain.

```
     HTTP / CLI / Consumer          ← delivery mechanism
          ↓  depends on
     Application services           ← orchestration, authorization
          ↓  depends on
     Domain rules                   ← pure business policy
          ↓  depends on
     Domain types / interfaces      ← nothing below
          ↑  implemented by
     Infrastructure adapters        ← databases, APIs, queues
```

**The rules:**

1. **The domain depends on nothing outward.** It contains no I/O, no framework, no HTTP concept. This is what makes it testable in isolation and what makes the boundary real.
2. **Infrastructure depends on the domain's interfaces, not the reverse.** The interface is declared where it is *used*, which is in the domain. The database adapter implements it.
3. **No dependency crosses a boundary sideways.** If two modules at the same level depend on each other, either one is in the wrong place or the boundary is wrong.
4. **Dependencies are explicit.** A module that reads another module's internals through a shared import is a dependency nobody can see, and it will break someone.

**The violation test.** If adding a column to a table requires editing a business-rule function, the data-access boundary is not real. If changing an API's response format requires editing a domain rule, the delivery boundary is not real.

## 5. The cost model of a boundary

Every boundary costs something, permanently. This is why boundaries are drawn deliberately and sparingly.

| Cost | Paid | When |
|---|---|---|
| **A contract** | Every consumer | Immediately — the interface must be designed, documented, and kept stable |
| **A version** | Every change that breaks it | Whenever the requirement changes |
| **A failure mode** | Ops | The first time the other side is down — and there must be a defined behaviour |
| **A translation layer** | Every reader | Data crosses a boundary and must be mapped, in both directions |
| **A test double** | Every test | The boundary must be substitutable, or it is not testable in isolation |
| **Indirection** | Every reader | A name to learn, a file to jump to, a stack frame |
| **A deployment unit** (if the boundary is a process) | The team | Operating, monitoring, and rolling back a second thing |

**The rule that follows:** a boundary is justified when the change it contains is *likely* and the cost above is *smaller* than the cost of the changes crossing it. A boundary drawn around something that changes once a year is a permanent cost for an annual benefit.

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.7 states the same for abstraction: an abstraction is appropriate when it hides one decision genuinely likely to change, at one place, behind a stable interface. A boundary is that abstraction, at the architectural level.

**The strongest test:** *if this requirement never changes, is this boundary wasted?* If yes, it is speculative. Draw the boundary anyway **if** it is also the shape you would extract into a service later — then the thinking is not wasted (`modular-monoliths.md`).

## 6. Explicit over implicit

At the architectural level, everything load-bearing is stated.

| Implicit | Explicit |
|---|---|
| "The service validates the payload" | Which fields, against which schema, at which boundary, with which failure response |
| "We retry on failure" | Which errors, how many attempts, what backoff, and why the operation is idempotent |
| "The cache is invalidated on write" | Which writes, at what key, with what staleness window, and how a stale entry is detected |
| "Events are delivered reliably" | At-least-once or at-most-once, and what the consumer does with a duplicate |
| "It's eventually consistent" | How much, for which reads, and what the user sees while it converges |
| "The auth service handles authorization" | Every request, every object, deny by default, negative path exercised |
| "That module handles notifications" | Its public functions, its failure behaviour, and what a caller must not assume |

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.5: implicit behaviour — magic, hidden global state, conventions that only work if you read four other files — is a permanent tax. At the architectural level that tax is paid by every engineer who ever works on the system, and by the on-call engineer at 3am.

## 7. Consistency as a system property

A consistent design is predictable, and predictability is what makes it maintainable (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9).

| Consistency question | The defect when inconsistent |
|---|---|
| Does every module handle errors the same way? | Three error shapes and four logging conventions, so no handler can be written generically |
| Does every boundary validate the same way? | One validates at the edge, one in the domain, one not at all |
| Do all modules state their failure behaviour? | Some have a timeout, some block forever |
| Do all modules use the same naming for the same entity? | `user`, `customer`, `account` in three modules |
| Do all components follow the same dependency direction? | Two domains reaching into each other, which is a boundary that is not a boundary |

**Consistency with a genuinely harmful pattern is not a defence.** Raise it, be consistent until it is changed, and record the disagreement (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9).

## 8. Worked example — a bad boundary, fixed

### Before — a boundary drawn from the technical layer

```
src/
  controllers/        projectController.ts, userController.ts
  services/           projectService.ts, userService.ts, emailService.ts
  repositories/       projectRepository.ts, userRepository.ts
  models/             Project.ts, User.ts
  utils/              stringHelpers.ts, dateHelpers.ts, dbQuery.ts, sendMail.ts
```

The boundary follows the file's technical role. Consequences:

- `projectService.ts` imports `dbQuery` from `utils/` directly, so the data-access boundary does not exist.
- `projectController.ts` calls `projectService.createProject()` **and** `dbQuery` for the project's initial member row, so the atomicity of "create a project and add its owner" is enforced nowhere.
- `utils/` holds four unrelated responsibilities; there is no way to test the date logic without also importing the mail sender.
- To add a "project templates" feature, `projectController`, `projectService`, and `projectRepository` all change — three files for one concern.

The boundary test fails at every item: no single responsibility, no stated "must not know", no isolatable module, and no contract.

### After — a boundary drawn where change is contained

```
src/
  modules/
    projects/
      api.ts             # public interface: createProject, renameProject,
                         # archiveProject, listProjects, manageMembers
      domain.ts          # pure rules: name validation, membership invariants
      persistence.ts     # adapter implementing the module's storage port
      schema.ts          # the module's tables and their invariants
      __tests__/         # domain tests with no database, no HTTP
    users/
      api.ts  domain.ts  persistence.ts  schema.ts
  integrations/
    email/
      api.ts             # public interface: sendInvitation
      adapter.ts         # the provider's timeout, retry, and error translation
  http/
    routes.ts            # delivery: parse, authorize, call a module, map result
    errors.ts            # the single error shape the client sees
  platform/
    database.ts          # the connection and transaction helper
    jobs.ts              # the table and runner
```

What changed:

- **`projects` owns one responsibility.** Creating a project and adding its owner happens inside one transaction in `persistence.ts`, because the invariant lives in one module.
- **`email` owns the external dependency.** Its adapter is the only file that knows which provider is in use, and the only place with a timeout and a retry policy.
- **`http/routes.ts` knows no business rule**, and `projects/domain.ts` knows no request exists.
- **Each module is testable in isolation** — `projects/__tests__` runs against a fake storage port with no database and no HTTP.
- **Adding templates touches one module**, and the contract change is visible in `projects/api.ts`.

Two honest costs were accepted: a directory per module instead of a directory per role, and an explicit mapping from domain errors to HTTP errors in `http/errors.ts` that a controller-heavy shape would have made implicit. Both are cheaper than the incoherence they replaced.

## 9. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.7–2.9, §3 | The abstraction, consistency, and anti-overengineering authority |
| `RULEBOOK/CODE-QUALITY.md` §2 | The same boundary test applied to files and modules in code |
| `references/modular-monoliths.md` | The default shape these boundaries live inside |
| `references/microservices.md` | What happens if these boundaries become processes |
| `references/database-design.md` | Where state lives across these boundaries |
| `references/distributed-systems.md` | The cost if a boundary becomes a network |
| `RULEBOOK/DECISION-MAKING.md` §5 | Record the boundary and the rejected alternative |

## Failure modes

- **A boundary drawn from the org chart** or from the tutorial's folder layout.
- **A `utils/` or `helpers/` module** with four unrelated responsibilities.
- **A boundary with no stated contract**, which is crossed accidentally by the first change.
- **Domain code that imports the database adapter.**
- **Sideways dependencies between same-level modules.**
- **A boundary that mirrors the current implementation exactly** and will be wrong at the first requirement change.
- **Three error shapes and four logging conventions** across modules.
- **A boundary with no failure behaviour**, so the first outage invents one.
- **Explicit-vs-implicit confused with verbosity.** Explicit names are shorter than the archaeology they prevent.
- **Consistency with a harmful pattern**, defended by the word "consistent".