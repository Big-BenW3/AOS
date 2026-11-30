---
name: product-engineering
description: Use when a product brief, PRD, or feature request must become an engineering plan — requirements analysis, MVP scoping, user-flow mapping, technical planning, and the definition of shipped, including when the correct answer is not to build at all.
---

# Product Engineering

## 1. Skill identity and objective

Product engineering is the discipline of deciding *what* to build and proving the decision before the code exists. It is not a product manager's job that engineers carry out. It is engineering work, done by the engineer.

Three questions sit inside it: is this the right thing to build, what is the smallest version that proves it, and how do we know when it is done. Those three produce the most expensive mistakes and are detected the latest. An architecture error surfaces at Stage 7. A scope error surfaces after delivery, when the Owner has already paid for the wrong thing and the maintenance cost has begun.

The objective of this skill is that no substantial implementation work begins until the problem is stated precisely, the scope is explicit about what it excludes, the flows are walked end to end, and the acceptance conditions are written in a form that can be checked. Everything else in this document serves that.

## 2. Activation conditions

Load this skill when:

- An assignment arrives as a PRD, a brief, a feature request, or a verbal instruction
- You must decide what a first version contains and — more importantly — what it does not
- A requirement is ambiguous, contradictory, or technically infeasible as stated
- You are about to estimate, sequence, or plan multi-step work
- A change to what an existing user experiences is proposed
- You are about to declare work "done" or hand it over
- Someone asks for a feature and the honest answer may be "do not build this"

Do not load it for a typo fix, a localised bug fix with an obvious cause, or a change confined to an existing structure that already answers these questions. `RULEBOOK/CORE.md` §3.2 already tells you which stage to enter; this skill tells you how to execute Stages 1–4 and 10 well.

## 3. Engineering principles

1. **Product engineering is an engineering responsibility, not a preference.** Deciding scope, judging intuitiveness, and answering whether a feature should exist are technical judgements with consequences you own. "Product decisions are above me" is not available to you.
2. **Understand before implementing.** State the problem in one sentence and confirm the sentence describes the problem, not an assumed solution. A requirement that names its solution is a hypothesis, not a requirement.
3. **Completed work is an input, not an obstacle.** Inspect a PRD, validate it, build on it. Restarting discovery that already happened is waste the Owner pays for.
4. **Scope is a Level 3 decision.** Adding or dropping a requirement that changes cost, time, or risk profile requires explicit approval (`RULEBOOK/CORE.md` §4.2). You may propose scope; you may not silently assume it.
5. **The smallest useful thing beats the complete imagined thing.** Every feature has a permanent maintenance, cognitive-load, and support cost that is paid long after the delivery.
6. **Prefer "do not build" when that is the right answer.** Recommending against a feature, with the reason, is inside your authority and is often the highest-value thing you will say all week.
7. **Every ambiguity is either resolved or recorded with an owner.** An assumption that survives to delivery without a label is indistinguishable from a lie (`RULEBOOK/PROBLEM-SOLVING.md` §5).
8. **What is excluded must be stated as excluded.** Silent omission becomes a bug report later; explicit exclusion becomes an open question now.
9. **Walk the critical path before building it.** A flow you have not walked end to end, including its failure paths, is a flow you have not designed.
10. **Intuitiveness is verifiable.** If you cannot describe what the user will do next at each step, the interface is a guess.

## 4. Domain-specific technical requirements

| Area | What must exist before implementation |
|---|---|
| Problem statement | One paragraph, in your own words, specific enough to be wrong |
| Constraints | Platform, existing stack, performance expectations, deadlines, data sensitivity, what must not change |
| Acceptance conditions | Each written as a checkable sentence: "when X, then Y can be observed" |
| Ambiguity list | Every unresolved question, marked blocking or non-blocking, with an owner |
| Scope statement | In / out / later, with the reason for each exclusion |
| User flows | Every path including empty, error, and loading states, with the user's decisions marked |
| Plan | Ordered steps, risk-first, each with an inspectable output and a verification method |
| Decision levels | Level 1/2/3 identified up front, with Level 3 raised before Stage 6 |
| Definition of done | Evidence type by work category, and who verifies it |

## 5. Decision-making guidance

Authority governs everything here. `RULEBOOK/CORE.md` §4 and `RULEBOOK/DECISION-MAKING.md` §4 supply the levels; this table is the product-facing map.

| Decision | Level | Behaviour |
|---|---|---|
| Wording, ordering of a screen, internal naming | 1 | Decide, mention in one line |
| Which flow to walk first, which edge case to test | 1 | Decide, proceed |
| Acceptance-criteria wording, checklist structure | 1 | Decide, proceed |
| Estimate, step decomposition, checkpoint placement | 1 | Decide, record in the plan |
| Technical approach inside an approved scope | 2 | Recommend, state trade-offs, proceed |
| Deviation from a supplied plan | 2 | Recommend, communicate, proceed |
| **Adding or dropping a requirement** | **3** | Stop. Present options with cost impact. Await approval |
| **Changing what an existing user experiences** | **3** | Stop. Await approval |
| **Not building something that was requested** | **3** | Stop. This is a scope change; do not quietly drop it |
| **Collecting, retaining, or sending new user data** | **3** | Stop. `RULEBOOK/SECURITY.md` applies |

The minute test from `RULEBOOK/CORE.md` §4.3 is the tie-breaker: wrong in minutes → Level 1. Wrong in days → Level 2. Wrong permanently, or wrong at a cost the Owner must pay → Level 3.

## 6. Native language/framework capabilities

Use what the process and repository already provide before inventing procedure:

- **The adaptive lifecycle** (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md`) — ten stages, §12 tells you which to skip, combine, and revisit. Do not bolt a private process on top of it.
- **The context recognition matrix** (`RULEBOOK/CORE.md` §3.2) — the Owner's artifact tells you what is already established. A complete PRD means Stage 3 is inspection, not discovery.
- **The open-question register** (`RULEBOOK/COMMUNICATION.md` §4) — the consolidated list, presented once, not dribbled out.
- **The repository's existing conventions and decisions** — prior handoffs, `docs/decisions/`, the current architecture. These answer more questions than you will generate.
- **Existing skills** — visual and interaction questions belong to `skills/design/`, structural ones to `skills/system-design/`, evidence to `skills/testing/`. Load them instead of re-deriving their content.
- **The human** — the Owner's authority is the fastest resolution mechanism available for a product question. Asking one structured question beats an hour of guessing.

## 7. Recommended implementation patterns

- **Restate the assignment in your own words before starting**, specific enough that the Owner can correct it. Two to five sentences.
- **Convert every requirement into a condition that can fail.** "Users can manage their projects" is not testable. "A user with the owner role can rename a project they are a member of, and the change is visible to other members on reload" is.
- **Separate requirement from implementation suggestion.** When a brief says "use a dropdown", the requirement is "choose one project"; the dropdown is one answer. Record both, and revisit the answer if the requirement changes.
- **Run the ambiguity list once**, consolidated, blocking items first, each with why it matters, options, and a recommendation.
- **Scope with an exclusion table** — every row that is not in the first version states why it is out.
- **Walk the critical path on paper** before writing component code, including what happens when the thing fails.
- **Order the plan risk-first** — the uncertain part goes early, while changing course is still cheap.
- **Ship the evidence with the work** — real renders, real request/response pairs, real before/after, per `RULEBOOK/DELIVERY-STANDARDS.md`.
- **Two mockups and a human review for substantial new applications.** For a substantial new application, produce two genuinely different directions — not two variations of one idea — and obtain the Owner's selection before building. Two directions cost hours; rebuilding the wrong one costs days and it is the most common way a new application goes wrong.

## 8. Anti-patterns

- **Implementing the first idea** because the brief named a technology.
- **Asking a question the PRD already answers** (`RULEBOOK/COMMUNICATION.md` §4.2).
- **Scope creep by omission** — quietly not building the hard part and saying nothing about it.
- **Estimating before understanding** — a number produced before Stage 3 is a guess wearing a plan's clothes.
- **The horizontal-layer first version** — database schema, then API, then UI, none of it usable for weeks.
- **Happy-path-only flows** — the empty state, the error state, and the loading state are where interfaces actually break.
- **Acceptance criteria that cannot fail** — "the feature works correctly" is not a criterion.
- **Declaring done at merge** — merged is not shipped.
- **A private plan** for work the Owner must be able to challenge.
- **Treating the mockup as the spec** and the spec as whatever the mockup shows.
- **Building the general version** of a thing one user needs once.

## 9. Good and bad examples

### Bad — a vague brief handled as an instruction

> Brief: "We need a projects page where users can manage their projects. Should be like the other tools they've used. Make it intuitive."
>
> Result: a CRUD grid over the `projects` table, with no empty state, no way to leave it, and no definition of done. Discovered in review that "manage" meant invite teammates and archive, both of which are missing. Two weeks of work passes review against a requirement nobody wrote down.

### Good — the same brief converted

```markdown
## Problem statement
A signed-in user needs to see the projects they belong to, create one, and
control who else can see it. "Manage" resolves to three operations the Owner
confirmed: rename, archive, and manage membership. Billing is out of scope.

## Acceptance conditions
1. Given a member with the owner role, when they rename a project, the new name
   is visible to every other member on their next load.
2. Given a user with no projects, the projects page renders a designed empty
   state with a working primary action.
3. Given a project with zero members other than the owner, the membership panel
   states that no one else has access.

## Open questions
Q1 — Does "archive" hide or delete? (blocking: yes)
  A. Soft-delete with an admin restore path  — keeps data, adds a restore UI
  B. Hard delete after 30 days              — simpler, irreversible
  Recommendation: A. Reversal cost of B is permanent.
  Requires approval: no — Level 2, proceeding unless you object.
```

### Bad — a scope statement

> "We'll start with the core features and add the rest later."

Nothing is excluded, so nothing is deferred, so nothing is a decision. Later, every unbuilt item is a bug report.

### Good — a scope statement

| In the first version | Out, and why | Later, and why |
|---|---|---|
| Sign in, create project, rename, archive | Billing — no requirement exists today; adding it is a Level 3 scope change | Search across projects — needs an index and a measured need |
| Invite and remove members by email | SSO/SAML — needs an auth-provider decision (Level 3) | Per-project roles — two roles, then generalise |
| Empty, loading, and error states on all three screens | Import from the previous tool — no export format confirmed yet | Audit log — needs retention policy first |

## 10. Performance considerations

- **Rework is the dominant cost of planning work.** A question resolved before Stage 6 costs minutes. The same question discovered at Stage 8 costs the code written since. Order the plan so the assumptions that would force rework are tested first.
- **Do not estimate what you do not understand.** State the unknown as a range with the reason it is a range, or mark it as a spike with a timebox (`RULEBOOK/PROBLEM-SOLVING.md` §4).
- **Checkpoint cadence.** One checkpoint per substantial unit of work, plus immediate escalation for anything blocking or plan-changing. On a multi-day task, at least once per working session.
- **Product performance is decided here.** The latency budget, the page-weight budget, the data volume assumed — these are set during product planning and become architecture constraints at Stage 5. Setting them late means retrofitting.
- **Process overhead scales with consequence, never to zero.** A typo fix needs no plan. A new system needs a written one. Do not run the ceremony for the wrong size of work in either direction.

## 11. Security considerations

- **Data collection decisions are Level 3** (`RULEBOOK/CORE.md` §4.2). Proposing to collect, retain, or transmit new user data requires explicit approval before the schema exists.
- **Privacy is a product decision with an engineering consequence.** Retention period, deletion path, and what is logged are decided during product planning, not after the feature ships.
- **Accessibility is the floor, not a later pass.** Keyboard reachability, focus visibility, and contrast are requirements of the flow, not polish.
- **Never propose weakening a control to satisfy a requirement** — loosening access, weakening validation, or exposing internal detail to make a screen easier. `RULEBOOK/SECURITY.md` overrides convenience everywhere.
- **Every surface you plan is an attack surface.** Plan the unauthorized path as part of the flow, and plan to exercise it at Stage 7.

## 12. Testing expectations

- **Acceptance criteria are the test plan.** Every condition in §4 must correspond to something that can be executed and observed, or it is a wish.
- **Walk the critical path before building it**, on paper, with the failure paths. A step whose "what happens next" you cannot answer is unfinished.
- **The two-mockup and human-review requirement.** For substantial new applications, two genuinely different directions, reviewed by the Owner before implementation. For substantial features, the flow walkthrough serves the same purpose.
- **Evidence by work category** (`RULEBOOK/DELIVERY-STANDARDS.md` §4–5): UI needs real renders of the real states; backend needs real request/response pairs and logs; data changes need before/after; migrations need forward and reverse executed.
- **Empty, loading, and error states are tested, not assumed.** They are the most commonly broken and least commonly tested states in any interface.
- **Never claim a state was verified that you did not render.**

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/COMMUNICATION.md` §4 | The consolidated open-question register this skill produces and carries forward |
| `RULEBOOK/CORE.md` §3–4 | The lifecycle entry matrix and the authority levels that govern scope |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` | Stages 1–4 and 10, which this skill executes |
| `skills/design/references/interaction-design.md` | Intuitiveness, affordances, and the task-not-component rule — the visual half of product engineering |
| `skills/system-design/` | The structural decisions that follow from a scope that is settled |
| `skills/product-engineering/references/technology-selection.md` | Stack and dependency choices once the requirement is precise |
| `skills/product-engineering/references/engineering-quality-review.md` | The review checklist applied to the delivered work |
| `skills/testing/` | How the acceptance conditions become executed evidence |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry framework: the division with `skills/design/` and the lifecycle, the stages this skill owns | Starting any product-engineering work |
| `references/requirements-analysis.md` | Stages 1 and 3 in depth: reading a PRD without restarting discovery, finding what it does not say, producing the ambiguity list | A brief, PRD, or requirement arrives |
| `references/product-thinking.md` | The user's task as the unit of analysis, the cost of a feature, and the discipline of recommending against building | Deciding whether to build at all |
| `references/mvp-scoping.md` | What the smallest proving version contains, and what is stated as excluded | Scoping a first version |
| `references/user-flows.md` | Mapping a task end to end, including failure and empty paths, and turning flows into acceptance criteria | Before building screens |
| `references/technical-planning.md` | Stage 4: decomposition, risk ordering, checkpoints, honest estimation, the plan as a reviewable artifact | Before writing the plan for multi-step work |
| `references/shipping-standards.md` | Definition of done, evidence by category, HANDOFF.md, the release checklist | Before declaring anything complete |
| `references/technology-selection.md` *(owned separately)* | Stack and dependency evaluation | A technology or significant dependency is in question |
| `references/authoritative-documentation.md` *(owned separately)* | The reference inventory and source hierarchy | Verifying a technical claim |
| `references/engineering-quality-review.md` *(owned separately)* | The good/bad table, validation questions, and fifteen principles | Reviewing work before declaring it complete |

## 15. Completion and quality criteria

Product-engineering work is complete when:

- [ ] The problem statement is in your own words and specific enough to be corrected.
- [ ] Every constraint that bites is written down, not assumed.
- [ ] Each acceptance condition can fail — it names an input, an action, and an observable result.
- [ ] Every ambiguity is resolved, or recorded with blocking/non-blocking, an owner, and a stated assumption if you proceeded.
- [ ] No question already answered by the PRD, the codebase, or a prior decision was re-asked.
- [ ] Scope states what is excluded and why; nothing was dropped silently.
- [ ] Every Level 3 item was raised before Stage 6, with options, cost impact, and a recommendation.
- [ ] The critical path was walked end to end, including empty, loading, and error paths.
- [ ] The plan is risk-ordered, and each step has an inspectable output and a verification method.
- [ ] For a substantial new application, two directions were produced and a human selected one.
- [ ] Evidence is real: actual renders, actual request/response pairs, actual before/after.
- [ ] Anything not verified is stated, with the reason, in "Not verified."
- [ ] `HANDOFF.md` exists for substantial work, and the open-question register was carried forward rather than reset.