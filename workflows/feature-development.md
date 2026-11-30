# Feature Development — Inside an Existing Codebase

**Lifecycle stages:** 1 → 3 → 6 → 7 → 8 → 10 (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §13). Stage 2 enters only if something is unfamiliar or risky; Stage 4 is a written plan when the Owner must be able to challenge the sequence, and two sentences otherwise; Stage 5 is skipped when the existing structure already answers the architectural questions (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §12.1–12.2).

**When to run:** the default path for most work — a feature, an enhancement, or a behaviour change inside a codebase that already exists. Not for a greenfield project (`workflows/new-project.md`), not for a defect with a known cause (`workflows/bug-investigation.md`), not for a structure change with behaviour held constant (`workflows/refactoring.md`).

**Entry conditions:** all four of these are known before the first line of code:

1. **The requirement** — what must be true when this is done, specific enough to be wrong.
2. **The affected area** — the modules, routes, screens, or tables this touches, identified by reading the code, not by guessing from the request.
3. **The acceptance conditions** — one checkable sentence per requirement: actor, starting state, action, observable result.
4. **The authority picture** — which decisions in this work are Level 1, 2, or 3 (`RULEBOOK/CORE.md` §4).

If any of the four is missing, you are at Stage 1 and Stage 3, not at Stage 6.

**Completion criteria:** the behaviour works end to end, is verified with evidence that scales to its consequence, the working tree is green at the final commit, and the handoff lets the Owner accept, redirect, or reject without interviewing you.

---

## 1. Load set

```
CORE · LIFECYCLE · CODE-QUALITY · SECURITY (if the work touches a surface, data, or a user)
· COMMUNICATION · DELIVERY-STANDARDS
+ the skills the affected area needs: skills/frontend, skills/backend, skills/database-engineering, ...
+ DECISION-MAKING  (only when a Level 2 or 3 choice appears)
+ PROBLEM-SOLVING  (only when the cause or the approach is not yet known)
```

Inspect the conventions and the adjacent code *first*, before loading a skill that tells you how to write it. A skill that contradicts the codebase's established pattern loses to the codebase (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9), and a RULEBOOK document beats a skill reference on conduct, quality, and delivery (`RULEBOOK/CORE.md` §7).

---

## 2. Stages 1–3, compressed

Existing conventions are established; an existing architecture is an input to conform to, not a pattern to replace (`RULEBOOK/CORE.md` §3.2). Your job in Stages 1 and 3 is to find out what is already true and what is still ambiguous.

**Read, in this order:**

| What | Why it comes first |
|---|---|
| The requirement text | What the Owner actually asked, distinct from the solution they suggested |
| The module, route, or screen the requirement names | The conventions, the error shape, the naming, the test style |
| The code immediately upstream and downstream | The caller, the consumer, the shared helper — where a regression actually lands |
| The existing tests around that area | The level at which this codebase tests, the fixtures it uses, what it already covers |
| The migrations, if the feature touches data | The schema's actual shape and how it changes here |
| The git history for those files | Why the code is the shape it is; the constraints it was written under |

Then clarify, in one consolidated message (`RULEBOOK/COMMUNICATION.md` §4): what the requirement means at the edges, what happens on failure and empty states, who may do this to which objects, and whether anything in the request contradicts something already in the codebase. Ask only what the material does not answer — a re-asked question costs the Owner their confidence (`RULEBOOK/COMMUNICATION.md` §4.2).

Identify the Level 3 items now, before implementing. A feature that introduces a service boundary, a schema migration, a change to existing user behaviour, a new data collection, or a new public API surface is not a Stage 6 task until that boundary is approved (`RULEBOOK/CORE.md` §4.1).

---

## 3. State the work before building it

Never begin substantial implementation without first communicating six things (`RULEBOOK/COMMUNICATION.md` §2). For a routine feature this is three to six lines in the progress report; for a substantial one, a short structured section with the open-question list.

1. Your understanding of the assignment, in your own words — specific enough to be wrong.
2. The scope you intend to cover, and what you consider out of scope.
3. The important ambiguities, consolidated, each marked blocking or non-blocking.
4. The significant technical decisions you expect to make, flagged Level 1, 2, or 3.
5. The architectural implications, if the work changes structure.
6. Your acceptance criteria, so the Owner can correct the target now rather than after.

This is not a request for permission on routine work. It costs minutes; discovering the misalignment after implementation costs days. The corollary during the work: report at natural checkpoints and immediately for anything blocking or plan-changing, and do not report each file created, each command run, or your trivial implementation choices (`RULEBOOK/COMMUNICATION.md` §3).

### When the existing structure strains

You will find places where the codebase's pattern is the wrong shape for what you are building. Conform to it anyway, and record the disagreement (`RULEBOOK/CORE.md` §3.2). Do not fix it inside a feature — a structure change with behaviour held constant is `workflows/refactoring.md`, and mixing the two produces a diff nobody can review. One exception: where conforming would introduce a security defect or an unbounded query, the RULEBOOK wins, and you raise the conflict rather than follow the local pattern (`RULEBOOK/CORE.md` §7).

### Revisiting a stage is progress

Three triggers, each cheaper to act on immediately than to contort around later (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §12.3):

- A test reveals the design is wrong → return to Stage 5.
- Implementation reveals the requirement is unachievable as stated → return to Stage 3 and raise it.
- Review reveals the approach is unsound → return to Stage 6, or to Stage 2 if the knowledge was wrong.

---

## 4. The vertical slice rule

> **Implement the narrowest end-to-end path that proves the riskiest assumption. Then the next path. Then the next.**

A slice crosses every layer it needs — one screen, one endpoint, one table, one test — and a user can finish something real at the end of it. A horizontal layer is the failure mode: all the models, then all the routes, then all the UI.

```mermaid
graph TB
    subgraph Horizontal["Horizontal — nothing works until everything works"]
        H1["All schema changes"] --> H2["All endpoints"] --> H3["All screens"] --> H4["Usable — on the last day"]
    end
    subgraph Vertical["Vertical — one path works end to end on day one"]
        V1["One screen:<br/>create invoice"] --> V2["One endpoint:<br/>POST /invoices"]
        V2 --> V3["One table:<br/>invoices"]
        V3 --> V4["Usable path:<br/>create it, see it in the list"]
        V4 --> V5["Next slice:<br/>mark it paid"]
    end
```

*What this shows:* the two orderings and where each one produces something inspectable. **Why the vertical order makes sense:** a slice is the only shape that gives you a runnable checkpoint while changing course is still cheap. Horizontal layering feels productive — every day produces visible progress on a layer — and produces nothing runnable until the last day, which means the assumption goes untested until the riskiest possible moment, integration defects surface all at once with no time left, and there is no honest checkpoint before the deadline (`skills/product-engineering/references/mvp-scoping.md` §4).

Two properties make a slice real:

- **It proves something.** Name the assumption it tests. If a slice proves nothing, it is a layer with better branding.
- **Its edges are designed.** Every step the slice cannot support needs a boundary: a disabled control with the reason, a redirect, a message. The commonest feature defect is a path that dead-ends silently because the next step was out of scope and nobody designed the edge (`skills/product-engineering/references/mvp-scoping.md` §5).

An empty state, a loading state, and an error state are part of the slice, not polish added later. They are where interfaces break and where the delivery evidence is required (`RULEBOOK/DELIVERY-STANDARDS.md` §4.2).

---

## 5. Risk-first ordering

Do the uncertain part first, while there is still time to change course (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §5, `skills/product-engineering/references/technical-planning.md` §3).

| Risk kind | Example | Cost of discovering it late |
|---|---|---|
| **Feasibility** | The external API does not support the filter we need | Architecture rework |
| **Integration** | The auth provider's redirect behaviour differs from the docs at our version | Schedule loss; the dependency cannot be changed |
| **Requirement** | "Archive" was never defined | Rework and a Level 3 conversation |
| **Scale** | The query is fine at 100 rows and not at 100,000 | Post-launch rewrite |
| **Unknown-unknown** | A library behaves differently than documented | Whatever has been built since |

The procedure: list the steps in dependency order, mark every step containing an assumption you cannot verify, and move the marked steps as early as dependency order permits. Where an assumption needs code to resolve, make that a timeboxed spike whose output is a decision — never a prototype that gets shipped.

For a multi-step feature, write the plan down: ordered steps, each with an output, a verification, a dependency note, a risk note, and an authority level. Scale the artifact to the work — a private plan for private work, a written plan when the Owner or a reviewer needs to follow and challenge it (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §5).

---

## 6. Stage 6 — implementation

Governed by `RULEBOOK/CODE-QUALITY.md`. The standard: an experienced engineer who has never seen this code must be able to read it, review it, understand it, change it, and test it without asking you anything.

- Write the smallest correct implementation that satisfies the requirement.
- Handle errors and edge cases as you go. An empty `catch` is a defect; a failure path with no defined behaviour is a defect.
- Validate at every boundary, on the server, with a schema. Client-side validation is user experience, never authorization (`RULEBOOK/SECURITY.md` §3.1, §4).
- Authorize every sensitive operation server-side, per request, per object — "can this user read *this record*", not "can this user hit this endpoint" (`RULEBOOK/SECURITY.md` §3.2).
- Conform to the existing conventions, even the ones you would have chosen differently, unless you have raised them.
- Keep the working tree green at every checkpoint — not "will be green once I finish the next file" (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §7).

### Commit discipline

One logical change per commit; a message that says why (`skills/git/references/commit-hygiene.md`).

The operative test for whether two changes are one: *would you revert them together?* A pure refactor that must precede a feature change is a **separate** commit, because it stands alone. A dependency bump mixed with a behaviour change makes both unreviewable and neither revertible.

```text
feat(invoices): allow an owner to mark an invoice paid

Marking paid was owner-only in the UI and unauthenticated in the API, because
the button's disabled state was the only guard. Move the check server-side and
test the non-owner path.

Rejected reading the role from the request body: the client sets it.
```

The subject is imperative and under ~72 characters; the body names the problem, the rejected alternative, and the non-obvious consequence. Read `git show --stat` back before committing — the file list should match the sentence you just wrote (`skills/git/references/commit-hygiene.md` §9).

A commit that is not ready is not a commit. It is a branch. Hold partial work with `git add -p` and an unshared branch rather than let `wip` onto a mergeable commit.

---

## 7. Stage 7 — verification

Never skipped; its form scales with consequence (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §12.4). Pick the row the change belongs in and run everything in it (`RULEBOOK/DELIVERY-STANDARDS.md` §1):

| Change | Minimum verification |
|---|---|
| Copy or comment change | Build passes; visual check of the affected surface |
| Styling-only change | Build passes; screenshots of the affected states |
| Isolated logic change | Relevant tests run and pass; type-check and lint clean |
| Feature touching existing behaviour | Full suite plus new tests; manual walk of the flow and its error path |
| Auth, authorization, money, data integrity, migration | Full suite, new tests including negative paths, security review (`RULEBOOK/SECURITY.md` §15), logs inspected, rollback confirmed |
| New system or service | All of the above, plus architecture documentation and a runbook |

Then, per the row you are on:

- Run the existing suite. Green, or the regression is yours to explain and fix.
- Add tests for the behaviour you added: the normal path, the boundary, the failure path. Test the unauthorized case with a real request and confirm it is refused — never reason that the middleware handles it (`RULEBOOK/SECURITY.md` §16).
- Type-check and lint, and read the output rather than glancing at the exit code.
- Walk the adjacent functionality a reasonable person would worry about — the caller, the consumer, the shared helper.
- Test the edge cases identified in design, plus at least one you did not anticipate.
- Inspect the logs for the code path you exercised. Unexpected output is a finding.

`skills/testing/` supplies the technique; `skills/testing/references/playwright.md` is how UI state is captured reproducibly.

Report what you ran, the actual output, and what you could not verify and why. "42 passed, 0 failed" is a result. "All tests pass" is a claim (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2).

### The evidence the change owes, by category

Collect it before starting, so the environment is ready when the verification is due (`skills/product-engineering/references/shipping-standards.md` §3).

| Category | Evidence | Prohibited |
|---|---|---|
| UI / interface | Real captures of the running app: desktop and mobile layout, default, populated, empty, loading, error, interactive states, and the important flows step by step | A mockup, a generated representation, or a description in place of a capture |
| API endpoint | Actual request/response pairs — method, path, headers minus secrets, body, status — including the failure case | A hand-written example with no provenance |
| Data change | Before/after state, the query run, row counts, and the rollback verified | A count with no query |
| Migration | Forward **and** reverse both executed, with timing and verification of the data | A forward-only run |
| Background job | The job execution log, the input, the output, and the retry/failure path exercised | A log of a run you did not trigger |
| Integration | The round trip against the real or staging dependency, with the response captured | A recorded fixture presented as a live call |
| Security change | The unauthorized request actually refused — the request and the response | "The middleware handles it" |

Each screenshot carries a descriptive title, the screen or feature, what it proves, how the state was reached, and any notable implementation detail (`RULEBOOK/DELIVERY-STANDARDS.md` §4.3).

---

## 8. Stage 8 — self-review

Self-review is never skipped at any size. A formal second review enters when the change is consequential, crosses a boundary, or touches security, money, or data integrity — `workflows/code-review.md` governs that case.

Read the full diff as a reviewer rather than an author, then apply `RULEBOOK/CODE-QUALITY.md` §8 mechanically:

- Each module has one responsibility you can state in a sentence.
- One term per concept, matching the codebase.
- No unjustified `any`, `as`, or non-null assertion; return types honest about null and failure.
- Functions do one thing at one level of abstraction; the happy path reads as a straight line.
- No wrapper that only forwards; no derived state stored without invalidation; no defensive branch for an unreachable failure; no abstraction with one real use case; nothing added "in case it is needed later".
- Every new dependency passes `RULEBOOK/CODE-QUALITY.md` §6, and each is justified against `skills/product-engineering/references/technology-selection.md` §7.

Then remove what the implementation did not need and re-run the tests and the build. Refinement is a change, and changes break things (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §9).

---

## 9. Stage 10 — handoff

Per `RULEBOOK/DELIVERY-STANDARDS.md` §3, a handoff carries: the summary, the requirements addressed mapped to the original ask, the files and components changed, the Level 2 decisions with their reasoning, any architecture or behaviour change, the tests actually executed with actual output, build/lint/type-check results, known limitations, outstanding issues, suggested next steps — and always, what was not verified and why, plus the open-question register carried forward rather than reset.

For substantial work — a new feature, a module, an architectural change, anything the Owner will review or return to — write `HANDOFF.md` into the repository using the template in `RULEBOOK/DELIVERY-STANDARDS.md` §6. Do not write one for a trivial change.

Sections 9 (known limitations), 11 (not verified), and 12 (open questions) are the most-read sections of every handoff and the ones most often written dishonestly. Leave them complete. A handoff whose §11 is empty on work that had real unknowns has lost them (`skills/product-engineering/references/shipping-standards.md` §5).

---

## 10. Where the authority levels surface in a feature

`RULEBOOK/CORE.md` §4 defines the levels; this is how they appear inside a single feature. The minute test is the tie-breaker: wrong in minutes → Level 1, wrong in days → Level 2, wrong permanently → Level 3.

**Level 1 — decide alone, mention in one line.** File and function organisation inside the module you own; naming; helper extraction; a small refactor inside one module; the index on a column created in this change; test structure inside an approved plan; a logging line. Proceed, and say so in the progress report in one sentence.

**Level 2 — recommend, state the trade-off, proceed, record.** A library choice inside the approved stack; API shape (endpoint design, request and response format); data-model detail (columns, indexes on new tables); a performance approach (caching, batching, indexing strategy); a deviation from a suggested plan; the outbox table instead of a broker; the pagination scheme when the UI needs a count now. One to three sentences in the progress report is enough, and the record goes in `docs/decisions/` (`RULEBOOK/DECISION-MAKING.md` §5, §6).

**Level 3 — stop, present options, obtain approval.** Anything that:

| The Level 3 item as it usually arrives | What it actually is |
|---|---|
| "Add a worker that sends the mail" | A new service boundary — the worker must stay in-process or be approved |
| "Adjust the table to hold the new field" | A schema change with a data migration or a backfill |
| "Store the invite token" | A change to what data is collected and retained |
| "Let any member delete" | A change to important product behaviour, and an authorization change |
| "Wire up the new analytics SDK" | A new third-party integration and a new dependency |
| "Retire the old endpoint" | An irreversible operation for the clients still calling it |
| "We'll also need roles, workspaces, and audit logging" | A major scope change that moves cost, time, and risk |

The failure mode is recklessness by relabelling: presenting a critical decision as an implementation detail. A recommendation is not authorization. The opposite failure is paralysis — do not ask whether to use `const` over `let` or whether to extract a helper (`RULEBOOK/CORE.md` §4.3).

```mermaid
graph LR
    D["A decision surfaces<br/>while building"] --> Q{"If this is wrong,<br/>can I fix it in<br/>minutes, days, or never?"}
    Q -->|minutes| L1["Level 1<br/>Decide. Proceed."]
    Q -->|days| L2["Level 2<br/>Recommend, state the trade-off,<br/>proceed, record in docs/decisions/"]
    Q -->|never| L3["Level 3<br/>Stop. Present options,<br/>implications, risks, recommendation"]
    L3 --> A{"Owner<br/>approval"}
    A -->|approved| GO["Proceed; record the approval date"]
    A -->|rejected| BACK["Implement their decision competently,<br/>record it, raise the risk once"]
    L1 --> R["One line in the progress report"]
    L2 --> R
```

*What this shows:* the single test that decides which of the three behaviours applies, and what each level owes afterwards. **Why the flow makes sense:** the levels are not a severity rating, they are a question about reversibility — so the test has to be "what does it cost to be wrong", not "does this feel big". Note the asymmetry in the outputs: Levels 1 and 2 discharge the decision with a line and a record, whereas Level 3 discharges it with an approval that has a date attached, which is what makes it auditable later in the handoff.

---

## 11. Worked example — vertical slice versus horizontal layer

**Requirement.** "Add invoicing. A freelancer creates an invoice for a customer, sees it in a list, and marks it paid. Only the owner can mark it paid."

**Stage 1–3 output.** Affected area: the `customers` and `identity` modules exist and own their tables; there is no invoices module. Acceptance conditions:

1. Given a signed-in owner, when they submit the invoice form with a valid customer and amount, an invoice row exists and appears in the owner's list.
2. Given a signed-in non-owner member, when they call the mark-paid endpoint, the request is refused and no row changes.
3. Given no invoices, the list renders a designed empty state with the create action.
4. Given a 9,999,999.99 amount, the form and the list both render without breaking layout.

Open questions: is marking paid idempotent (a second call returns 200 and changes nothing) — Level 2, decided yes, recorded; does the customer name denormalise onto the invoice or stay a join — Level 2, join, because renaming a customer must be reflected; no Level 3 items.

**The horizontal ordering — the wrong shape.**

```text
Step 1  invoices table, invoice_lines table, migrations          ← 3 days
Step 2  the invoices module: create, list, get, mark-paid        ← 3 days
Step 3  the list screen, the detail screen, the create form      ← 4 days
Step 4  Wiring, states, verification                             ← 2 days
        Nothing runnable until step 4. The mark-paid authorization
        risk is discovered at day 12, when the deadline is day 10.
```

**The vertical ordering — the same work, risk-first.**

```text
Slice 1  Create → list, one screen, one endpoint, one table
         Output: a user can create an invoice and see it in the list.
         Verification: integration test create→list; empty state rendered;
         400 on an amount of -1; unauthorized POST returns 403.
         Risk tested: the schema shape. Cheapest thing that could invalidate
         the rest of the plan is now proven.

Slice 2  Mark paid, authorized per object
         Output: POST /invoices/:id/mark-paid, owner-only.
         Verification: owner 200, member 403 with a real request and
         response pasted, second call 200 and no change, row unchanged.
         Risk tested: authorization — done while it is the only thing changing.

Slice 3  The detail screen and the empty/loading/error states
         Output: the flow is walkable end to end.
         Verification: Playwright capture of default, populated, empty,
         loading, error at 1440px and 390px.

Slice 4  Regression and evidence
         Full suite; the adjacent customer list; the shared error shape.
```

The difference in outcome: in the horizontal order, the first honest checkpoint arrives on the last day, and the authorization risk — the one item with a real failure mode — is tested after everything else depends on it. In the vertical order, the riskiest assumption is tested on day one, and every subsequent slice lands on a path that already works.

---

## 12. Checkpoints and cadence

A checkpoint is a place where someone other than you could look and tell you to change direction (`skills/product-engineering/references/technical-planning.md` §5).

| Criterion | Why |
|---|---|
| After a risk step completes | The uncertainty has just been resolved, and the rest of the plan may now change |
| After a slice runs end to end | The first point at which the behaviour can be used and judged |
| Before work that depends on a Level 3 decision | Never build past an unapproved critical decision |
| At a natural integration boundary | Where two components meet and either could be wrong |
| Before an irreversible step | A migration, a credential rotation, a deletion |
| On a schedule | For multi-day work, at least once per working session (`RULEBOOK/COMMUNICATION.md` §3) |

Too few and the Owner discovers a wrong assumption after the work is done. Too many and they stop reading, which is worse — the critical item gets buried (`RULEBOOK/COMMUNICATION.md` §1). Roughly one per substantial unit of work, plus immediate escalation for anything blocking or plan-changing.

A checkpoint is only real if its output is inspectable. "Slice 1 done" is not a checkpoint; "POST /invoices accepts a valid customer and amount, returns 201, and the row appears in the owner's list — `curl` output pasted" is one.

## 13. Failure modes

- **A horizontal plan** — schema, then API, then UI, with no runnable checkpoint until the end.
- **The hardest unknown last**, where discovering it is most expensive.
- **Re-asking a question the codebase or the PRD already answers.**
- **Answering a product question on the Owner's behalf** to avoid asking it.
- **A Level 3 decision embedded in a step** and never surfaced.
- **A commit that does three things**, so reverting one reverts all three.
- **A feature with no empty, loading, or error state**, which are where interfaces break.
- **A path that dead-ends** because the next step was excluded and the edge was never designed.
- **Reasoning that authorization exists** instead of exercising the unauthorized request.
- **A Stage 7 that quietly became "I think it works"** — the commonest delivery failure in the rulebook.
- **A handoff whose §11 is empty** on work with real unknowns.
- **Self-review skipped** because the change felt small.

---

## 14. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` | The spine. §13 maps this workflow to 1 → 3 → 6 → 7 → 8 → 10; §12 the skip/combine/revisit rules |
| `RULEBOOK/CORE.md` | §3.2 an existing codebase means inspect, not replace; §4 the authority levels; §5.1 load order; §5.2 worked compositions |
| `RULEBOOK/CODE-QUALITY.md` | §3 type safety; §5 avoiding bloat; §6 dependency discipline; §8 the review checklist |
| `RULEBOOK/SECURITY.md` | §3 authorization; §4 validation; §7 secrets; §15 review triggers; §16 the pre-delivery checklist |
| `RULEBOOK/COMMUNICATION.md` | §2 before implementation; §3 during; §4 the consolidated register |
| `RULEBOOK/DECISION-MAKING.md` | §4 which level; §5 the record; §6 how to present |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §1 definition of done and the consequence tiers; §3 handoff; §4 visual evidence; §6 `HANDOFF.md` |
| `skills/product-engineering/references/technical-planning.md` | Stage 4: risk ordering, the per-step verification definition, the Level 1/2/3 walk |
| `skills/product-engineering/references/mvp-scoping.md` | §4 the vertical slice rule; §5 walking the critical path; §6 the scope table |
| `skills/git/references/commit-hygiene.md` | One logical change, a message that says why, atomicity, the commit-time checklist |
| `skills/testing/` | The technique for Stage 7; `references/playwright.md` for reproducible UI state capture |
| `workflows/new-project.md` | When there is no codebase yet |
| `workflows/code-review.md` | When a formal second review is required |
| `workflows/refactoring.md` | When the structure changes and behaviour must not |
| `workflows/production-readiness.md` | The deep exit gate before a release |