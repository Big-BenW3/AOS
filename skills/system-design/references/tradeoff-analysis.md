# Trade-off Analysis

The mechanics of an architectural decision, per `RULEBOOK/DECISION-MAKING.md`. This reference covers how to compare options on the dimensions that matter *here*, how to find the actual constraint, how to state the trade-offs accepted, and how to write the record.

It ends with two fully worked examples, each with options, criteria, trade-offs, recommendation, and reversal cost.

## 1. The discipline

`RULEBOOK/DECISION-MAKING.md` §1 is absolute:

> **You cannot compare options until you can state the problem and its constraints.** If you cannot, go back to Stage 3 — a decision made on an unclear requirement is a guess with a document attached.

Most bad technical decisions are not poor reasoning. They are correct reasoning applied to the wrong problem — a decision made before the problem was understood, and then defended afterwards.

**Two rules that follow:**

1. **State the problem and its constraints before naming a single option.**
2. **Choose on stated criteria, then state them.** A recommendation without visible criteria cannot be challenged, and therefore cannot be trusted.

## 2. Choosing the dimensions that matter here

`RULEBOOK/DECISION-MAKING.md` §2 lists twelve. **Most decisions need three or four; a few need all of them.** Weighing all twelve equally on a service-boundary question is ceremony.

| Dimension | The question | Use it when the decision is about |
|---|---|---|
| **Functional correctness** | Does it satisfy the requirement, including edge and failure paths? | Anything with a failure mode |
| **Technical feasibility** | Can it be built and operated here, with these skills and constraints? | Anything unfamiliar to the team |
| **Complexity** | How much structure and how many concepts, permanently? | Anything structural |
| **Security** | What does it expose, and can its controls be verified? | Always. SECURITY overrides every other dimension |
| **Performance** | What is the cost on the paths that are hot, at the load that will occur? | Hot paths and data volume |
| **Scalability** | What happens at 10x, 100x — and is that growth real or imagined? | Growth that is measured, not projected |
| **Maintainability** | Can the next engineer understand, change, and test it? | Anything that will be read again |
| **Cost** | Licensing, infrastructure, operational time, third-party risk | Anything with a running cost |
| **Developer experience** | Does it make the work easier or harder to do correctly? | Tooling and process |
| **Compatibility** | Does it fit the existing system, conventions, and data? What does migration cost? | Changes to an existing system |
| **Long-term operational implications** | Who runs it, who gets paged, what breaks when it does? | Any new operational dependency |
| **Reversibility** | If this is wrong, how expensive is it to undo? | Any two options that are close |

**How to choose the dimensions:** take the ones a competent reviewer would challenge. If a dimension cannot change the answer, leave it out and say why. If two options differ on a dimension, that dimension is load-bearing and must be stated.

**Reversibility deserves emphasis.** When two options are otherwise close, choose the reversible one. The option you can undo in a day is worth more than the option that is marginally better and impossible to retreat from (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.12).

## 3. Finding the actual constraint

A decision made without the constraint is a preference. **The constraint is the thing that eliminates options**, and it is usually the one thing that is not negotiable.

| Constraint type | How to find it | What it eliminates |
|---|---|---|
| **Physical** | A measured number: latency budget, memory ceiling, write rate, request volume | Options that exceed the number |
| **Temporal** | The deadline, and what it implies about the work that can be done | Options that need more time |
| **Skill** | What this team can operate correctly, not what it can assemble | Options the team cannot run |
| **Data** | Data already on disk, integrations you do not control, existing schemas | Options that require migrating it |
| **Organisational** | Who owns what, who releases when, who is on call | Options that cross a real ownership line |
| **Compliance / security** | Retention, encryption, access control, audit | Options that weaken a control — and `RULEBOOK/SECURITY.md` overrides everything |
| **Financial** | Cost ceiling, a new paid dependency, a new operational dependency | Options that exceed the ceiling |

**The procedure:**

1. List everything that is *actually* fixed — stated by the requirement, by the existing system, or by an explicit Owner decision.
2. Anything you merely assumed is fixed is not a constraint. Label it as an assumption (`RULEBOOK/PROBLEM-SOLVING.md` §5) and check it.
3. Write the constraints down before the options. They are the reason the options are what they are.

**The commonest error:** treating a preference as a constraint. "We must use Kafka" is a preference unless something requires it. The test: *if we did not use it, what specifically would break?* If the answer is nothing specific, it is not a constraint.

## 4. Stating the trade-offs accepted

> **If a decision has no trade-offs, you did not evaluate alternatives.**

Every option gives something up. The record states what.

| What to state | Why it matters later |
|---|---|
| What the chosen option gives up | So the next engineer does not "discover" it as a defect |
| What it makes harder later | So the constraint is not rediscovered by surprise |
| What it costs to reverse | So the reversal path is known before it is needed |
| What it assumes, unverified | Labelled, or it is indistinguishable from a lie (`PROBLEM-SOLVING.md` §5) |
| What would change the decision | The measurement, the event, or the date that would reopen it |

**The rule for the "what would change this" row:** name it concretely. "If notification volume exceeds X per minute for a sustained week" is a trigger. "If we need to scale" is not — it has no number and no date, so it never fires.

## 5. The decision record

`RULEBOOK/DECISION-MAKING.md` §5 is the authority; records live next to the code in `docs/decisions/` or an ADR, not in a chat message that will scroll away.

```markdown
## [Decision title]

**Date:** 2026-11-30
**Status:** Accepted
**Level:** 2
**Owner decision required:** No

**Context.** What forces a decision here, and what constraints apply.

**Options considered.**

*Option A — [name]*
+ advantages
- disadvantages
+ consequences: what this locks in

*Option B — [name]*
+ advantages
- disadvantages
+ consequences

**Decision.** Chosen option, and the criteria that decided it.

**Rationale.** Why this over the others, tied to the evaluation dimensions that matter here.

**Trade-offs accepted.** What we are giving up, stated honestly.

**Consequences.** What this makes easier, and what it makes harder later.

**Reversal cost.** How to undo it, and what that costs.

**Revisit when.** The measurement, event, or date that would reopen this.

**Sources / verification.** What was verified against what.
```

**Rules for records:**

- **Record the rejected options.** A record with only the chosen option is an advertisement, not a decision record.
- **State the trade-offs accepted.** If there are none, you probably did not evaluate alternatives.
- **Keep it short.** One page. A record nobody reads protects nobody.
- **Update it when superseded**, and link to the replacement rather than deleting history.

## 6. Reversibility as the tie-breaker

When two options are close, the reversible one wins. The test from `RULEBOOK/CORE.md` §4.3:

> *If this decision is wrong, is it wrong in a way I can fix in minutes, days, or never?*

| Wrong in | Level | Implication for the design |
|---|---|---|
| Minutes | Level 1 | Decide it. Do not optimise it |
| Days | Level 2 | Recommend, state the trade-off, proceed |
| **Never** | **Level 3** | Stop. Present options. Await approval. Write the reversal plan |

**Applied to architecture, this is the single most useful sorting rule.** Adding a module to a process: days to undo, so decide it. Adding a service boundary: expensive to undo, so present it. Sharding: effectively irreversible, so present it with a rollback plan and wait.

**And the corollary for the design itself:** prefer a structure whose extension path is cheap over a structure that is marginally better today and impossible to extend. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.12 — prefer decisions that can be undone.

## 7. Worked example — monolith versus microservices

**Context.** A new internal tool for a team of two. 40 users, ~200 requests a minute. Four concerns: projects, membership, invitations, activity, outgoing webhooks. Release cadence: on merge. No scaling measurement. No separate ownership of any concern.

**Constraints.**
- Team of two. A second operational dependency is a real, permanent cost.
- 200 requests a minute. One process with a connection pool handles this by a wide margin.
- Release on merge. There is no independent-cadence requirement.
- Relational data with cross-cutting invariants: a project and its owner must be created atomically.
- Existing stack is Node and PostgreSQL.

**Options considered.**

*Option A — Modular monolith. One process; modules `projects`, `members`, `invitations`, `activity`, `webhooks`; PostgreSQL with an outbox table and a job runner.*
+ No network boundary; one transaction; one deployment; one log; one rollback
+ Failure behaviour for each dependency is a function-call timeout, not a distributed-protocol question
+ The module boundaries are already the service boundaries, so extraction is cheap later
- Process-wide scaling: a hot path scales the whole process
- No independent deployability of the concerns

*Option B — Microservices. Five services, each with its own database, communicating over HTTP, with a broker for events.*
+ Independent scaling and deployability per service
+ Failure isolation per service
- Five deployments, five pipelines, five dashboards, five on-call surfaces, for a team of two
- Cross-service writes become sagas; "create a project and its owner" is no longer one transaction
- A network boundary, a contract to version, a timeout, a retry policy, and an idempotency key per call
- A broker to operate
- Effectively irreversible; un-splitting is a rewrite

*Option C — Modular monolith plus one extracted service (the webhook delivery path).*
+ Independent failure isolation for the part most likely to be slow and external
- One network boundary, one contract, one deployment — for a path that currently has no measured problem
- A second failure mode to define for a dependency that is already wrapped in an adapter

**Criteria that matter here.** Team operational capacity (highest — a team of two cannot absorb five on-call surfaces), transactional correctness of the cross-cutting invariant, maintainability, cost, reversibility. Scalability is **not** load-bearing: 200 rpm is not near any limit, and the growth is projected rather than measured.

**Decision.** **Option A**, the modular monolith.

**Rationale.** No stated need exists for any of the four things that justify distribution (`microservices.md` §1): no measured scaling pressure, no isolation requirement that an in-process bulkhead cannot provide, no independent deployability requirement, no separate ownership. The transactional invariant that matters most — a project and its owner created atomically — is free in one process and a saga in five. The option with the highest reversibility also happens to be the cheapest to operate.

**Trade-offs accepted.** Process-wide scaling: if one concern becomes hot, the whole process scales rather than just that concern. No independent deployability of the notification path. Both are accepted because neither requirement exists today.

**Consequences.** Easier: transactional correctness, testing, deployment, and on-call. Harder: horizontal scaling of a single concern, and any future independent release cadence.

**Reversal cost.** Low. Option B is available later by extracting a module. Option C remains available as an intermediate step. **The reverse is not true** — un-splitting Option B would be a rewrite.

**Revisit when.** Any of: a measured sustained load above 10x with a single concern as the source; a second team taking ownership of a concern; a stated requirement for independent release cadences; or a failure-isolation requirement that an in-process bulkhead demonstrably cannot meet.

**Level 2.** Recommend, state the trade-offs, proceed, and record. **If Option B had been chosen, it would be Level 3** — a new service boundary requires the Owner's explicit approval (`RULEBOOK/CORE.md` §4.2).

## 8. Worked example — synchronous versus asynchronous

**Context.** On project creation, the system must (a) create the project row, (b) add the owner as a member, (c) send the owner a confirmation email, and (d) deliver a webhook to the owner's configured endpoint.

**Constraints.**
- The user is waiting for the response. Their acceptance condition is "the project appears in the list on reload".
- The email and the webhook are slow and external. The provider takes 400–800ms and fails occasionally.
- The webhook endpoint is user-configured and may be down.
- The project and its owner must be created atomically.

**Options considered.**

*Option A — All synchronous.*
+ The simplest code; no queue, no relay, no retry logic
- The user waits 800ms+ for a confirmation email before their project exists
- A down webhook endpoint blocks the request, times out, and the project creation fails or is rolled back
- A provider failure becomes the user's failure

*Option B — The writes synchronous, the email and the webhook asynchronous via a job table and an outbox.*
+ The user's critical path is one transaction, and returns in milliseconds
+ A slow or failing external dependency cannot fail the request
+ Retries happen in the background, with a bounded policy and a DLQ
- Two background paths to operate, monitor, and alert on
- The user's confirmation email arrives a few seconds later, which must be visible in the UI
- The webhook's delivery state must be inspectable, or a failure is invisible

*Option C — All asynchronous, including the project creation.*
+ Nothing blocks the user
- The project does not exist when the user is told it does. Their acceptance condition fails
- The user polls, or waits on a job they cannot see, with more failure modes and no latency gain over B on the critical path
- The atomicity of "project plus owner" now spans a job boundary

**Criteria that matter here.** Functional correctness of the acceptance condition (highest), failure behaviour of external dependencies, reliability, user-visible latency. Complexity: one job table and one runner is a small, bounded increment.

**Decision.** **Option B.** The writes that the user's acceptance condition depends on are synchronous and atomic. The two external, slow, failure-prone side effects are asynchronous, emitted through an outbox so they cannot diverge from the write.

**Rationale.** The only thing that must happen before the response is the project and its owner. The email and the webhook are genuinely asynchronous work — slow, external, and failing — and the caller cannot tolerate their latency or failure, which is exactly the condition `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 gives for a background job. Option A fails the requirement on a down webhook. Option C fails the acceptance condition outright.

**Trade-offs accepted.** The user's email is delayed by a few seconds, so the UI must state "we've emailed you" rather than showing "done". The webhook's delivery is eventually delivered, so its state must be inspectable. Two background paths now exist, with retry policies, DLQs, and monitoring.

**Consequences.** Easier: the request path is fast and unaffected by two external providers. Harder: the email and webhook paths are now asynchronous, and their eventual state is the user's problem unless the design says otherwise.

**Reversal cost.** Low. Option A is recoverable by moving the two calls back inline — a few hundred milliseconds of latency, and the failure behaviour returns. The outbox is the piece that must stay.

**Revisit when.** The email's provider stops being slow or failing (then A becomes viable), or the webhook volume exceeds what the runner can drain within its interval (then a broker becomes a Level 3 question).

**Level 2.** Recorded, with the rejected options and the retry/DLQ policy stated.

## 9. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/DECISION-MAKING.md` | §1–3 the discipline; §4 authority; §6 how to present; §7 when the Owner overrides |
| `RULEBOOK/COMMUNICATION.md` §4.3–4.4 | The structured presentation format; never one option dressed as a question |
| `RULEBOOK/PROBLEM-SOLVING.md` §5 | Label assumptions; never speculate |
| `RULEBOOK/CORE.md` §4 | The three levels and the minute test |
| `references/modular-monoliths.md`, `microservices.md` | The options worked example 1 chose between |
| `references/event-driven-architecture.md` §7 | The synchronous-versus-asynchronous question in full |
| `references/architectural-principles.md` | The boundary decisions the record documents |

## Failure modes

- **Comparing options before the problem and its constraints are stated.**
- **Weighing all twelve dimensions equally** on a decision where three matter.
- **A constraint that is really a preference** — "we must use X" with nothing that breaks without it.
- **A record with only the chosen option**, which is an advertisement.
- **No stated trade-offs**, which means alternatives were not evaluated.
- **No "revisit when"**, so a decision that has been overtaken by a measurement stays in force forever.
- **A recommendation presented as already authorised** (`RULEBOOK/COMMUNICATION.md` §4.4).
- **One option disguised as a question.**
- **A reversible option rejected for a marginally better irreversible one.**
- **An assumption that survived into the record without a label** (`PROBLEM-SOLVING.md` §5).
- **A Level 3 decision recorded as Level 2** because the record was written after the fact.
- **Relitigating an overridden decision** in the code, in comments, or in later updates (`RULEBOOK/DECISION-MAKING.md` §7).