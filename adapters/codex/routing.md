# Codex routing table — task shape → document set

Codex has no skill auto-loading mechanism. Claude Code can be shown a skill's `description:` and decide to open it; Codex gets no such trigger. The load model that `RULEBOOK/CORE.md` §2.2 and §5 describe therefore has to be made explicit, and this file is that mechanism: **before starting work, find the task shape, then open exactly the documents listed.**

The compact version of this table is `adapters/codex/AGENTS.md` §4. This file carries the detail — the exact skill and reference targets, and the reasoning for why that set and not the whole library.

Nothing here overrides the RULEBOOK or the workflows. Every row is a composition drawn from `RULEBOOK/CORE.md` §5 and from the `## 1. Load set` (or equivalent) section of the workflow it names. Where a row and a workflow disagree, the workflow wins and this file is the thing that is wrong (`CORE.md` §7, §5.3).

Every path is relative to the AOS repository root — the `{{AOS_ROOT}}` of `adapters/codex/AGENTS.md`.

---

## How to use this file

1. Identify the task shape. Most assignments match one row; a few match two — a feature that ships to production matches the feature row *and* the release row, in that order.
2. Open the rulebook set, then the workflow, then the skills and references. The order matters: the workflow orients, the skills give technique, the rulebook holds the standard.
3. Open `SKILL.md` before `references/`. Each `SKILL.md` §14 names the references the skill requires, so the reference list is not guesswork — read §14 first.
4. **When in doubt, open SECURITY.** `RULEBOOK/CORE.md` §2.2: a change that can leak data or corrupt state earns the full security and delivery documents. Under-routing is a defect, not an efficiency.

---

## 1. New project from a brief or PRD

**Workflow:** `workflows/new-project.md` — lifecycle stages 1→10 in full; §4 and §5 are written down, not held in your head.

**Rulebook:** CORE · LIFECYCLE · ENGINEERING-PHILOSOPHY · CODE-QUALITY · SECURITY · COMMUNICATION · DELIVERY-STANDARDS · DECISION-MAKING · PROBLEM-SOLVING (only while Stage 2 unknowns remain)

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/product-engineering/SKILL.md` | Requirements analysis, MVP scoping, technical planning, technology selection |
| `skills/product-engineering/references/requirements-analysis.md` §3, §7 | Stage 1 and 3 — reading a PRD without restarting discovery; separating requirement from suggestion |
| `skills/product-engineering/references/mvp-scoping.md` | The scope the plan implements; the in/out/later table |
| `skills/product-engineering/references/technical-planning.md` §3, §5, §8 | Decomposition, risk ordering, the Level 1/2/3 walk per step |
| `skills/system-design/SKILL.md` §1 + `references/modular-monoliths.md` §5, §7 | Stage 5 — the default shape, the boundary rules |
| `skills/system-design/references/microservices.md` §1 | The go-to-service condition |
| `skills/testing/SKILL.md` | Before Stage 7, not after |
| `skills/<the stack actually chosen>` | Only after Stage 5 names it |
| `skills/git/references/commit-hygiene.md` §1, §3, §6 | `git init` timing; `.gitignore` written the day the file type appears |

**Why this set:** a new project spends its risk in Stage 2 (requirements) and Stage 5 (structure), so the skills that serve those stages come first. `new-project.md` §1 says it directly: do not load nineteen skills because the project is large; load the two or three the current stage needs.

**Why not the rest:** the stack skill is unknown until Stage 5, and loading one before the decision is how a scaffold choice silently becomes an architecture. `skills/backend/references/scalability.md` §10 is the specific rule: no infrastructure without a named, measured bottleneck.

---

## 2. Feature in an existing project

**Workflow:** `workflows/feature-development.md` — stages 1→3→6→7→8→10; Stage 2 only if something is unfamiliar or risky; Stage 5 skipped when the existing structure already answers the architectural question.

**Rulebook:** CORE · LIFECYCLE · CODE-QUALITY · SECURITY (if the work touches a surface, data, or a user) · COMMUNICATION · DELIVERY-STANDARDS · DECISION-MAKING (only when a Level 2 or 3 choice appears)

**Skills — the affected area, and its technique:**

| Target | Loaded for |
|---|---|
| `skills/frontend`, `skills/backend`, `skills/database-engineering`, `skills/design` | Whichever the affected area names |
| `skills/product-engineering/references/technical-planning.md` §3 | Risk-first ordering: the uncertain part first |
| `skills/product-engineering/references/mvp-scoping.md` §4, §5, §6 | The vertical slice rule; edges that dead-end silently |
| `skills/git/references/commit-hygiene.md` §9 | One logical change per commit; read `git show --stat` back |
| `skills/testing/SKILL.md` + `references/playwright.md` | Stage 7 technique; reproducible UI state capture |
| `skills/product-engineering/references/shipping-standards.md` §3, §5 | Evidence collected before starting; handoff §9/§11/§12 kept honest |
| `skills/product-engineering/references/technology-selection.md` §7 | Every new dependency passes CODE-QUALITY §6 |

**Why this set:** a feature's failure modes are an unreviewable diff, a horizontal layer with nothing runnable, and an edge nobody designed. Those three are exactly what the references above address.

**Why not the rest:** `system-design` opens when a *boundary* is proposed, not when a handler is written inside an existing structure. `devops-infrastructure` opens at deploy time, not at implementation time.

---

## 3. Frontend / interface work

**Workflow:** `workflows/feature-development.md`

**Rulebook:** CORE · LIFECYCLE · CODE-QUALITY · COMMUNICATION · DELIVERY-STANDARDS · SECURITY §3, §5, §16

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/frontend/SKILL.md` | Component architecture, state, Server/Client boundary, rendering and effects, performance, accessibility, client-side security |
| `skills/frontend/references/frontend-security.md` | SECURITY §3 in practice — validation is never authorization |
| `skills/design/SKILL.md` | Any user-facing surface; §2 fires on building *or reviewing* an interface |
| `skills/animations/SKILL.md` | Any motion — including deciding it should not exist |
| `skills/typescript-engineering/SKILL.md` | When the file under change is `.ts` and the type contract is in question |

**Why this set:** `RULEBOOK/CORE.md` §5.2's first worked composition is this shape — CODE-QUALITY, SECURITY, and the design/frontend skills plus the workflow.

**Why not the rest:** `backend` only if the change is a contract the server must honour, and then only `references/api-design.md`. Do not open `mobile-development` for a web feature.

**The trap:** treating accessibility and performance as polish. `DELIVERY-STANDARDS.md` §4 requires visual proof for interface work; a page unreachable by keyboard is a defect.

---

## 4. Backend API, authentication, services

**Workflow:** `workflows/feature-development.md`

**Rulebook:** CORE · LIFECYCLE · CODE-QUALITY · SECURITY · COMMUNICATION · DELIVERY-STANDARDS

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/backend/SKILL.md` | HTTP APIs, route handlers, authentication, authorization, validation, background jobs |
| `skills/backend/references/authorization.md` | SECURITY §3 — the absolute rule and its required behaviour |
| `skills/backend/references/authentication.md` | SECURITY §6 — sessions and tokens |
| `skills/backend/references/validation.md` | SECURITY §4 — the boundary check |
| `skills/backend/references/error-handling.md` | SECURITY §11 — what an error may disclose |
| `skills/backend/references/api-design.md` | Contract shape, error categories |
| `skills/backend/references/scalability.md` §10 | The stop-scaling point; no infrastructure without a bottleneck |
| `skills/testing/SKILL.md` | A denied path that was never tested is the standard failure here |
| `skills/database-engineering/SKILL.md` | Only when there is a persistence story — with SECURITY §12 |

**Why this set:** a backend surface is the one place where SECURITY is not conditional — it is a surface, with data, and users.

**Why not the rest:** `system-design` opens when a *boundary* is being decided. `devops-infrastructure` opens at deploy time.

**The trap:** validating in the handler and treating it as authorization. `RULEBOOK/CORE.md` §6, non-negotiable 3.

---

## 5. Schema, migration, data layer

**Workflow:** `workflows/feature-development.md`, plus `workflows/production-readiness.md` §7 when the change reaches live data

**Rulebook:** CORE · LIFECYCLE · DECISION-MAKING · SECURITY §12 · DELIVERY-STANDARDS

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/database-engineering/SKILL.md` | Schema and entity modelling, constraints, indexes, transactions, isolation, cache invalidation |
| `skills/database-engineering/references/migrations.md` §3, §7 | Expand/contract; forward *and* reverse executed; the Level 3 gate |
| `skills/database-engineering/references/indexing.md` | Query plans, the N+1 pattern |
| `skills/database-engineering/references/transactions.md` | Deadlock, write-skew, isolation levels |

**Why this set:** a schema change that must reach live data is Level 3 under `CORE.md` §4.2 — schema changes with data migration, table splits, anything requiring a backfill. DECISION-MAKING is therefore not optional here.

**Why not the rest:** frontend skills are irrelevant unless the migration changes an API contract, in which case open only the contract section.

**The trap:** running a migration to "see if it works". Against live data, irreversibility is the Level 3 test (`CORE.md` §4.3).

---

## 6. Unknown, intermittent, or unexplained failure

**Workflows:** `workflows/bug-investigation.md` (the spine: reproduce → evidence → hypothesis → bisect → isolate → fix → verify → report) and `workflows/debugging.md` (the depth mechanism, when locating the cause *is* the work)

**Rulebook:** CORE · LIFECYCLE (Stage 2 in depth) · PROBLEM-SOLVING · SECURITY · COMMUNICATION · DELIVERY-STANDARDS

SECURITY is not conditional here: `bug-investigation.md`'s load note is explicit — *every bug is a candidate vulnerability* — and its §10 covers when a bug is actually a vulnerability.

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/testing/references/test-strategy.md` | Which layer the regression test belongs in; a flake is a defect report about a race |
| `skills/testing/references/integration-testing.md`, `e2e-testing.md` | The layer that can express the defect; shared state and "fails in CI" |
| `skills/devops-infrastructure/references/logging.md` §3 | Correlation IDs — the difference between a lookup and a sampling exercise |
| `skills/git/references/fundamentals.md`, `history-rewriting.md` §5 | `bisect`, `blame` without `-w -C -C -C`, `log -S`, worktrees, reflog |
| `skills/git/SKILL.md` §2 | The fix is the smallest change that removes the mechanism; one logical change per commit |
| `skills/product-engineering/references/engineering-quality-review.md` Testing row | Fix the cause, never remove the check |
| The domain skill for the failing code | Only once the cause is localised |

**Why this set:** this is `CORE.md` §5.2's third worked composition, made specific. The failure mode it guards against is a fix applied to a symptom — `bug-investigation.md` §1: a fix applied to a symptom is a defect with evidence attached.

**Why not the rest:** CODE-QUALITY and ENGINEERING-PHILOSOPHY are about writing code, and you are not writing code yet. Loading them invites a patch before a cause. "Unknown" is an acceptable diagnosis; "probably a race somewhere" is not.

---

## 7. Reviewing a diff, branch, or PR

**Workflow:** `workflows/code-review.md` — Stage 8, applied to your own diff before anyone else's, then to theirs. A second reviewer is required when the change is consequential, crosses a boundary, or touches security, money, or data integrity.

**Rulebook:** CORE · CODE-QUALITY §8 (the mechanical pass) · SECURITY §15, §16 · DELIVERY-STANDARDS

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/git/references/commit-hygiene.md` §2, §3, §6, §9 | One logical change; the message that says why; formatter churn kept out; `git show --stat` |
| `skills/git/references/remotes-and-collaboration.md` §4, §5 | The ~400-line reviewability limit; the PR description as the reviewer's artifact |
| `skills/testing/references/test-strategy.md` | Would each test fail if the code were wrong? Name the defect each test catches |
| `skills/product-engineering/references/engineering-quality-review.md` | The good-versus-bad matrix; never weaken or delete a test to get green |

**Why this set:** `code-review.md` §6 is a redirect to CODE-QUALITY §8, and §14 is a related-documents table — the skills above are its contents.

**Why not the rest:** a review does not run the ten stages over somebody else's diff. Stage 8 plus the delivery gate are the relevant parts.

**The trap:** reporting only style. A review that cannot state the consequence of each finding is not a review, and never claim a check was run if it was not (`CORE.md` §6, non-negotiable 1).

---

## 8. Restructuring with no behaviour change

**Workflow:** `workflows/refactoring.md` — stages 1→5→6→7→8, run as a sequence of verified steps. §2: **if there are no tests, write characterisation tests first, then refactor.**

**Rulebook:** CORE · LIFECYCLE · ENGINEERING-PHILOSOPHY §3, §4 · CODE-QUALITY §5, §6 · DELIVERY-STANDARDS

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/testing/references/test-strategy.md` | What a characterisation suite must cover, and what a test must catch |
| `skills/git/references/commit-hygiene.md` §2 | Never mix a refactor and a behaviour change in one commit |
| `workflows/code-review.md` | The whole series, self-reviewed as one diff |

**Why this set:** the refactor's risk is that behaviour changed. The tests are the only evidence that it did not, and the commit discipline is the only thing that makes the series reviewable and revertible.

**Why not the rest:** SECURITY opens only if the refactor crosses a trust boundary. `system-design` opens only if the restructuring changes a service boundary — which is Level 3, not a refactor.

**The trap:** calling a rewrite a refactor. Behaviour change makes it a rewrite, with the design, authority, and verification that come with one (`refactoring.md` §1).

---

## 9. Shipping to production

**Workflow:** `workflows/production-readiness.md` — stages 7, 8, 10 in depth. §1: *a checklist gets ticked, a gate gets answered.* §13 is the release checklist, one table.

**Rulebook:** CORE · LIFECYCLE (Stages 9, 10) · SECURITY §3.1, §3.2, §11, §14, §15, §16 · DELIVERY-STANDARDS §1, §3, §6

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/devops-infrastructure/references/deployment.md` §2, §5, §7 | The rollback (one command, executed in staging, minutes); a flag gating a security control is not a deployment flag; post-deploy verification |
| `skills/devops-infrastructure/references/observability.md` §2, §4, §7 | Metrics and labels; alerts on symptoms; does the pipeline page someone for something they can act on |
| `skills/devops-infrastructure/references/logging.md` §3, §4, §5 | Structured lines and correlation IDs; never log a secret or a full request body |
| `skills/devops-infrastructure/references/infrastructure-security.md` §11 | The reachability check — `nc -vz db.internal 5432` must fail from outside the boundary |
| `skills/database-engineering/references/migrations.md` §3, §7 | Both directions exist and the reverse was executed; compatible with the code currently running |
| `skills/git/references/tags-and-releases.md` §7 | The annotated tag, the artifact hash, and the "Not included" section |
| `skills/testing/references/test-strategy.md` | What the suite must cover for the consequence level |
| `skills/product-engineering/references/shipping-standards.md` §4, §6 | A representative environment; "n/a" with a reason, never silently skipped |

**Why this set:** production-readiness.md's §14 related-documents table is exactly this list. It is the row where the skill *references*, not the `SKILL.md` files, are the load target — the gate is about specific mechanics, not the domain overview.

**Why not the rest:** the domain skills have already done their work by this point. Re-opening them at release time is noise.

**The trap:** proceeding optimistically. Production deployment is Level 3 (`CORE.md` §4.2) — stop, present, obtain approval, then execute.

---

## 10. A one-line or copy change

**Workflow:** none.

**Rulebook:** CORE · DELIVERY-STANDARDS §1, scaled to the change

**Skills:** none.

**Why this set:** `RULEBOOK/CORE.md` §5.2's fourth worked composition says it outright — CORE and DELIVERY-STANDARDS, nothing else. Verification scales with consequence; it never reaches zero, but a footer typo needs a build and a look, not the security checklist.

**Why not the rest:** every other document is waste here, and the waste is not free — it crowds out the two rules that apply.

**The trap:** deciding a task is "trivial" when it is not. A one-character change inside a migration file, an authorization check, or a secret-handling path is not a copy change. If you are asking yourself whether it counts, it does not.

---

## 11. Deciding between options

**Workflow:** whichever workflow is in flight — the lifecycle pauses at the decision (`CORE.md` §3.3, rule 5).

**Rulebook:** DECISION-MAKING · CORE §4 · LIFECYCLE §5 if the decision changes structure

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/system-design/references/tradeoff-analysis.md` | Structural choices: modular monolith vs microservices, caching, queues, partitioning |
| `skills/system-design/SKILL.md` §5 | When producing the Stage 5 design output |
| The domain skill for the option in play | Its §5 decision-making guidance |

**Why this set:** DECISION-MAKING §4 maps the decision to an authority level; §5 is the decision record. Presenting options with trade-offs and a recommendation is the Level 2 behaviour.

**Why not the rest:** escalate out of the lifecycle rather than proceeding optimistically and getting retroactively approved.

**The trap:** recommendation by preference. State the evaluation dimensions (`DECISION-MAKING.md` §2) and the reason each option wins on them.

---

## 12. 3D, motion, or graphics work

**Workflow:** `workflows/feature-development.md`

**Rulebook:** CORE · LIFECYCLE · CODE-QUALITY · SECURITY · COMMUNICATION · DELIVERY-STANDARDS

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/3d-development/SKILL.md` | Scenes, components, shaders, lighting, model loading, physics, render budgets — and whether 3D is appropriate at all |
| `skills/3d-development/references/performance.md` | The render budget |
| `skills/animations/SKILL.md` | Any motion, transition, or gesture — including deciding none should exist |
| `skills/animations/references/performance.md`, `reduced-motion.md` | Frame budget; the accessibility floor |
| `skills/frontend/SKILL.md` | The web surface the 3D or motion sits on |
| `skills/design/SKILL.md` | When the surface is substantial and user-facing |

**Why this set:** `RULEBOOK/CORE.md` §5.2's first worked composition is this shape, with `design` added for the mockup directions.

**Why not the rest:** `backend` and `database-engineering` until the 3D surface needs data.

**The trap:** rendering everything at once because the budget question was never asked. Both `performance.md` references exist for exactly this.

---

## 13. Mobile build or release

**Workflow:** `workflows/feature-development.md`, plus `workflows/production-readiness.md` for a store release

**Rulebook:** CORE · LIFECYCLE · CODE-QUALITY · COMMUNICATION · DELIVERY-STANDARDS · SECURITY §9 (native capabilities and permissions)

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/mobile-development/SKILL.md` | Architecture, navigation, offline-first sync, performance and frame budget, native capabilities, store release; React Native vs Expo vs Flutter |
| `skills/mobile-development/references/react-native.md` / `flutter.md` / `expo.md` | Only the one in play |
| `skills/mobile-development/references/mobile-performance.md` | Startup, jank, battery, memory |
| `skills/testing/references/e2e-testing.md` | The device-level checks |
| `skills/typescript-engineering/SKILL.md` | Only if the app logic is being reviewed at language level |

**Why this set:** mobile's failure modes are device-level, which is why `mobile-performance.md` and a real device are named rather than the language skills.

**Why not the rest:** the generic language skills only when the app logic itself is under review.

**The trap:** diagnosing jank or battery drain from a simulator. The skill's §2 is explicit that this happens on a real device.

---

## 14. On-chain code

**Workflow:** `workflows/feature-development.md`, plus `workflows/production-readiness.md` before any deployment

**Rulebook:** CORE · LIFECYCLE · DECISION-MAKING · SECURITY §7, §13, §16 · DELIVERY-STANDARDS

**Skills:**

| Target | Loaded for |
|---|---|
| `skills/blockchain/SKILL.md` | Programs and contracts, token standards, wallet integration, the on-chain/off-chain split; contract security review before deployment |
| `skills/blockchain/references/anchor.md` | Solana programs; a program keypair is a real credential — SECURITY §7 |
| `skills/solidity-engineering/SKILL.md` | EVM contracts: storage, gas, upgradeability, access control, exploit patterns |
| `skills/solidity-engineering/references/anti-patterns.md` §2 | A floating pragma is a defect — the deployment must be reproducible |
| `skills/solidity-engineering/references/testing-and-fuzzing.md` | Invariants and fuzz coverage before deployment |
| `skills/testing/SKILL.md` | The off-chain half's verification |

**Why this set:** anything irreversible is Level 3 (`CORE.md` §4.2 — contract deployments), so DECISION-MAKING is not optional. `new-project.md` §7 carries the same warning for the Anchor and Foundry scaffolds.

**Why not the rest:** `devops-infrastructure` only for the off-chain half, and then only `references/ci-cd.md` and `references/infrastructure-security.md`.

**The trap:** deploying to "test on mainnet". A transaction that reports success but has not settled is `blockchain`'s own example of a defect that looks like a pass.

---

## 15. Anything with a surface, data, or a user

**Rulebook:** SECURITY — always, not on demand. §2 (threat model first), §16 (the pre-delivery checklist), §15 (review expectations).

**Why:** `RULEBOOK/CORE.md` §2.2 makes SECURITY conditional on the work touching a surface, data, or a user — but almost all real engineering work touches at least one. §2 comes before the specific sections.

**Why it is its own row:** because it is the row most often skipped. It is additive — nothing else is excluded.

**The trap:** the "looks easy" exemption. `CORE.md` §2.2 names it directly — treating a skill as optional because a task looks easy is how security and quality defects get shipped.

---

## Cross-cutting: what every composition shares

Six documents appear in almost every row: CORE, LIFECYCLE, ENGINEERING-PHILOSOPHY, SECURITY, COMMUNICATION, DELIVERY-STANDARDS. That is the always-on set (`CORE.md` §2.2). They are cheap to hold and they govern everything; the skills and workflows above are what varies.

Three appear in *no* row by default: PROBLEM-SOLVING, DECISION-MAKING, CODE-QUALITY. They are the on-demand rulebook documents — opened because the task needs them, not because they exist (`CORE.md` §2.2).

If a routing decision would cause you to skip the always-on set, the routing is wrong.