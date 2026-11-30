# Technical Planning

Technical planning is Lifecycle Stage 4. It turns a precise problem into an ordered sequence of steps, each of which produces something inspectable and has a known way of being verified.

Its purpose is not to predict the future. It is to **front-load the risk**: do the uncertain part first, while there is still time to change course. A plan that puts the hardest unknown last has arranged for the discovery to arrive when it is most expensive.

## 1. What a plan is for

Three things, in order of importance:

1. **It makes the risk visible.** If the plan contains no uncertainty, either the work is genuinely routine or the uncertainty has not been looked for.
2. **It makes the work reviewable.** The Owner and any reviewer must be able to follow the sequence and challenge a step. A plan only you can read protects no one.
3. **It defines the checkpoints.** Each checkpoint is a point where someone can stop, look, and redirect cheaply.

`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§5 is the authority. Scale the artifact to the work: two sentences for a small task, a written plan when the Owner or a reviewer needs to follow and challenge it.

## 2. Decomposition into verifiable steps

Each step must produce something inspectable. The test: *after this step, what can someone look at, and what would they conclude from it?*

| Step granularity | Good | Bad |
|---|---|---|
| One step's output | A running test; a rendered screen; a migration applied and reversed; an endpoint returning real data | "Model layer" |
| One step's verification | "GET /health returns 200 with the build SHA" | "It works" |
| One step's duration | Hours to a day | Weeks â€” it is several steps |

Decompose by **verifiable outcome**, not by layer. "Add the schema, then the API, then the UI" is three layers that cannot be verified until all three exist. "A user can create a project and see it in the list" is one vertical step, verifiable at the end.

Rules for decomposition:

- **Stop when the step cannot be verified.** If you cannot say what would demonstrate it is done, split it again.
- **Stop when the step is bigger than a day.** Big steps are where uncertainty hides.
- **Keep related changes together, unrelated changes separate** (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§6). A plan that mixes a refactor with a feature is a plan nobody can review.
- **Write the step so its output is checkable** â€” a command, a URL, a rendered state, a test name.

## 3. Risk-first ordering

The LIFECYCLE rule: **do the uncertain part first, while there is still time to change course.**

Three kinds of risk, ordered by how much they cost to discover late:

| Risk | Example | Cost of late discovery |
|---|---|---|
| **Feasibility** | The external API does not support the filter we need | Architecture rework |
| **Integration** | The auth provider's redirect behaviour differs from the docs at our version | Schedule loss; the dependency cannot be changed |
| **Requirement** | "Archive" was never defined | Rework, and a Level 3 conversation |
| **Scale / performance** | The query is fine at 100 rows and not at 100,000 | Post-launch rewrite |
| **Unknown-unknown** | A library behaves differently than documented | Whatever has been built since |

**The procedure:**

1. List the steps in dependency order.
2. Mark every step that contains an assumption you cannot currently verify.
3. Move the marked steps as early as dependency order permits.
4. Where an assumption cannot be resolved without building something, make that thing a small step â€” a spike with a timebox and a decision attached (`RULEBOOK/PROBLEM-SOLVING.md` Â§4).

**A spike is not a step toward done.** It is a step toward knowing. Its output is a decision, and it must be timeboxed, or it becomes a prototype that gets shipped.

## 4. Per-step verification definitions

Every step carries its verification, written before the step is started. Otherwise "done" is decided by whichever interpretation is convenient when the step is finished.

```markdown
## Step 4 â€” Project creation endpoint

**Output:** `POST /api/projects` accepting `{ name: string }`, returning 201 with the
created project, or 409 on a name conflict for the same owner.
**Verification:**
- Test: `create_project_success` â€” POST with a valid name returns 201 and the row exists.
- Test: `create_project_conflict` â€” POST a duplicate name for the same owner returns 409
  and creates no second row.
- Test: `create_project_rejects_oversized_name` â€” a 121-character name returns 400 and
  the error body matches the shared error shape.
- Manual: `curl` the endpoint against the local database and paste the request/response.
**Depends on:** Step 2 (schema), Step 3 (auth middleware).
**Risk:** none new â€” the pattern exists in `tasks` already.
**Level:** 1.
```

Four parts, each doing work:

- **Output** â€” what exists at the end, specific enough to be checked.
- **Verification** â€” how it will be checked, named before it is written. This is what stops "I think it works" from becoming the completion criterion.
- **Depends on** â€” makes the sequencing explicit and shows what can be parallelised.
- **Risk** â€” states what could go wrong and therefore whether the ordering is right.
- **Level** â€” the authority level of the decisions inside this step.

## 5. Checkpoint selection

A checkpoint is a place where someone other than you could look and tell you to change direction. Choose them by these criteria:

| Criterion | Why |
|---|---|
| After a risk step completes | The uncertainty has just been resolved; the rest of the plan may now change |
| After a vertical slice runs end to end | The first point at which the product can be used and judged |
| Before a Level 3 decision's dependent work | Never build past an unapproved critical decision |
| At a natural integration boundary | Where two components meet and either could be wrong |
| Before an irreversible step | A migration, a credential rotation, a deletion â€” see `RULEBOOK/CORE.md` Â§4.2 |
| On a schedule | For multi-day work, at least once per working session (`RULEBOOK/COMMUNICATION.md` Â§3) |

Too few checkpoints and the Owner discovers a wrong assumption after the work is done. Too many and they stop reading, which is worse (`RULEBOOK/COMMUNICATION.md` Â§1). Roughly one per substantial unit of work, plus immediate escalation for anything blocking or plan-changing.

## 6. Honest estimation

Estimate the parts you understand with a number. Estimate the parts you do not understand with a **labelled unknown**, not a number.

| Situation | Honest output |
|---|---|
| Understood, done before | "4 hours â€” same pattern as the existing tasks endpoint" |
| Understood, new code | "1 day, Â±50%" |
| Not understood | "Unknown. Requires a 2-hour spike to determine whether the provider supports server-side filtering at this version. I will report after the spike." |
| Depends on a decision not yet made | "Cannot estimate until Q2 is answered; the two answers differ by roughly a factor of three" |

**The rules:**

- **Never produce a number for an unknown.** A fabricated estimate is a plan-shaped lie, and it will be treated as a commitment.
- **Estimate the path, not the happy path.** Include the error handling, the empty states, the tests, and the migration. The commonest estimation error is counting the code and forgetting the work.
- **Include the work you have not thought of yet.** It exists, and it is usually 20â€“40% of the total. Say so.
- **Revise the estimate when reality contradicts it**, and say that you are revising it (`RULEBOOK/COMMUNICATION.md` Â§3).
- **Record the estimate against the plan**, so the next plan can be calibrated against what actually happened.

## 7. Dependency and sequencing

Three kinds of dependency, and only the first forces an order.

| Dependency | Kind | Effect |
|---|---|---|
| B needs something A produces | **Hard** | Sequential. A must finish first. |
| B is easier if A is done first | **Soft** | Ordering preference. State the benefit. |
| A and B touch the same files | **Conflict** | Sequence to keep each change reviewable; unrelated changes stay separate. |

Where the order is genuinely free, order by risk. Where a step has no dependency and no risk, its position is a Level 1 decision â€” put it wherever keeps the diffs clean and say so in one line.

**Watch for the hidden dependency:** a step that needs a decision, a credential, a dataset, or a response from a third party. Those do not appear in the code and are the usual reason a plan slips. Put them in the plan as explicit blockers with an owner.

## 8. Identify the Level 1/2/3 decisions up front

`RULEBOOK/CORE.md` Â§8 requires this before implementation, not after. Walk the plan and mark each decision.

```markdown
## Decisions surfaced by this plan

- **Level 1:** file layout under `src/projects/`, helper extraction, index on
  `projects(name)` (new table â€” DECISION-MAKING Â§4 row "data model detail" is Level 2;
  an index on a column created in this change is Level 1, mentioned in one line).
- **Level 2:** invite email as transactional mail from a scheduled queue rather than
  inline â€” recommend, state the trade-off, proceed. Recorded in docs/decisions/.
- **Level 3:** none. No new service boundary, no fundamental technology change, no
  schema migration, no change to existing user behaviour, no new data collected.
```

If the plan contains a Level 3 item, the plan is **not ready to execute**. Raise it, present options with implications and a recommendation, and obtain approval (`RULEBOOK/CORE.md` Â§4.1). The lifecycle pauses; it does not proceed optimistically and get retroactively approved (`RULEBOOK/CORE.md` Â§3.3 rule 5).

The most common planning failure is a Level 3 decision embedded in a step and never named â€” a new service boundary introduced as "the worker", a schema migration introduced as "adjusting the table", a data-collection change introduced as "storing the invite token".

## 9. The plan as a reviewable artifact

`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§5: a private plan for private work, a written plan when the Owner or a reviewer needs to be able to follow and challenge it.

**A plan is reviewable when another engineer could:**

- Follow the sequence and see why it is in that order.
- Point at a specific step and say "this is wrong, and here is why."
- See what each step's done-ness check is.
- Tell which steps contain unapproved critical decisions.
- Find the estimate and the assumptions behind it.

A plan that can only be met with approval is too vague to plan from. This is the same test the LIFECYCLE applies to a design (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§6): the only possible feedback must not be "looks fine".

**Keep it alive.** When a step's outcome differs from the plan, update the plan and say so. A stale plan is worse than no plan, because it is believed.

## 10. Worked plan â€” a small feature, risk-ordered

**Assignment.** "Add project archiving. Owners archive from the project list and from the details page. Members see an Archived section they can restore from."

**Risk assessment before sequencing:**

| Risk | Kind | Where |
|---|---|---|
| Archive semantics â€” hide, or delete after N days? | Requirement | Must be resolved before any step; blocking |
| Does an archived project disappear for members, or move to a section? | Requirement | Blocking |
| The list query currently has no filter on `archived_at`; adding one at 300 rows is untested | Scale | Low, but checkable |
| Restore is a state change with no existing precedent in the codebase | Feasibility | None â€” it is an UPDATE |

**The plan:**

```markdown
## Plan â€” Project archiving

**The riskiest assumption this tests:** an owner can archive and restore a project,
and a member sees it move rather than disappear. Blocking question D1/D2 resolved
first (soft-delete with restore; members see an Archived section).

**Level 3 decisions:** none. Adding a nullable column without a backfill is a schema
change but not a restructuring or a migration â€” Level 2, recommend, proceed, record.
If the Owner wants a purge job with a retention window, that becomes Level 3 and
I will stop and raise it.

| # | Step | Output | Verification | Risk |
|---|---|---|---|---|
| 1 | Add `archived_at timestamptz null` + partial index | Migration, applied and reversed | Migration up and down both run; `\d projects` shows the column; index exists | Low |
| 2 | `POST /api/projects/:id/archive` + `/restore` | Two endpoints | Tests: owner 200, non-owner 403, non-member 404, second archive 200 (idempotent), restore-then-archive round trip | Low |
| 3 | Authorization: archive is owner-only | Middleware + test | The unauthorized path actually returns 403 â€” request and response pasted | Medium â€” authorisation |
| 4 | Project list: split into Active and Archived | Rendered page | Renders both sections, both empty states, and the no-archived case | Medium â€” state surface |
| 5 | Details page: archive/restore controls, disabled reason non-owners | Rendered page | Owner sees the control; member sees it disabled with the reason; 390px layout | Low |
| 6 | Full walkthrough + regression | Evidence | All four sections of `user-flows.md` Â§5 states for both screens; existing suite green | â€” |

**Risk ordering rationale.** Step 3 is the authorization work and it goes before the
UI steps, because authorisation is easier to get right when it is the only thing
being changed. Step 4 has the largest state surface and would be the most expensive
to redo, so it follows the endpoints rather than preceding them.

**Checkpoints.**
- After Step 2: the endpoints exist and are authorised; the Owner can curl them.
- After Step 4: the first screen is usable and reviewable â€” stop here if the
  Archived-section semantics are wrong.
- Before Step 6: all visual evidence captured.

**Estimate.** Step 1: 1h. Step 2: 3h (pattern exists). Step 3: 2h. Step 4: 4h Â±50% â€”
the state surface is the unknown, and there are four states. Step 5: 2h. Step 6: 3h.
**Not included in the estimate:** anything D3 (invite semantics) turns out to need;
the regression suite runtime; and 25% for work not yet identified. If Step 4 exceeds
a day I will report it before continuing.
```

That plan is reviewable: the ordering has a stated reason, the unknowns are named, the levels are marked, and the first thing built is the cheapest thing that could invalidate the whole scope.

## 11. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§5 | The stage this reference executes; Â§12.2 the combination paths |
| `RULEBOOK/CORE.md` Â§4 and Â§8 | The authority levels, and identifying critical decisions before Stage 6 |
| `RULEBOOK/DECISION-MAKING.md` Â§4â€“5 | Which level a decision is; the record |
| `RULEBOOK/PROBLEM-SOLVING.md` Â§4 | Spikes and timeboxes |
| `RULEBOOK/COMMUNICATION.md` Â§2â€“3 | What is communicated before and during; checkpoint cadence |
| `references/mvp-scoping.md` | The scope the plan implements |
| `references/requirements-analysis.md` | The problem statement the plan starts from |
| `skills/system-design/` | Stage 5 â€” the structure that follows an approved plan |

## Failure modes

- **A plan ordered by convenience** rather than by risk.
- **The hardest unknown last**, where discovering it is most expensive.
- **Steps that cannot be verified**, so "done" is decided by interpretation.
- **Estimates produced for work not understood** â€” a commitment shaped like a fact.
- **A Level 3 decision embedded in a step** and never surfaced.
- **A private plan** for work the Owner must be able to challenge.
- **A horizontal plan** â€” schema, then API, then UI, with no runnable checkpoint until the end.
- **A stale plan** that no longer describes what is being built.
- **A spike without a timebox or a decision**, which becomes a prototype that gets shipped.
- **A hidden dependency** â€” a credential, a dataset, a third-party response â€” never written down.
- **Checkpoints so frequent the Owner stops reading them.**