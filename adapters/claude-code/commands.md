# Slash commands — one keystroke per workflow

`workflows/` holds seven procedures. Remembering a path is a tax on every task; these commands remove it. Each command file is a short instruction that opens the matching workflow and the document set that workflow's own load section names.

**Install location:** `.claude/commands/<name>.md` in the project. `install.ps1` writes them, generating them from this file so there is one source of truth.
**Placeholder:** `{{AOS_ROOT}}` is the path from the project root to the AOS repository (e.g. `docs/aos`). `install.ps1` substitutes it.
**`$ARGUMENTS`** is whatever the user types after the command.

Every load list below matches the corresponding workflow's own load section. Where this file and a workflow disagree, the workflow wins.

---

## 1. `/new-project`

**File:** `.claude/commands/new-project.md`

```markdown
---
description: Start a new project from a brief, PRD, or feature request
argument-hint: [what is being built, or the path to the PRD]
---

Open `{{AOS_ROOT}}/workflows/new-project.md` and follow it.

$ARGUMENTS

Load set, in `RULEBOOK/CORE.md` §5.1 order:

    {{AOS_ROOT}}/RULEBOOK/CORE.md
    {{AOS_ROOT}}/RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md
    {{AOS_ROOT}}/RULEBOOK/ENGINEERING-PHILOSOPHY.md
    {{AOS_ROOT}}/RULEBOOK/CODE-QUALITY.md
    {{AOS_ROOT}}/RULEBOOK/SECURITY.md
    {{AOS_ROOT}}/RULEBOOK/COMMUNICATION.md
    {{AOS_ROOT}}/RULEBOOK/DELIVERY-STANDARDS.md
    {{AOS_ROOT}}/RULEBOOK/DECISION-MAKING.md
    {{AOS_ROOT}}/RULEBOOK/PROBLEM-SOLVING.md          only while Stage 2 unknowns remain

    {{AOS_ROOT}}/skills/product-engineering/SKILL.md
    {{AOS_ROOT}}/skills/product-engineering/references/requirements-analysis.md
    {{AOS_ROOT}}/skills/product-engineering/references/mvp-scoping.md
    {{AOS_ROOT}}/skills/product-engineering/references/technical-planning.md
    {{AOS_ROOT}}/skills/system-design/SKILL.md
    {{AOS_ROOT}}/skills/system-design/references/modular-monoliths.md

Load `{{AOS_ROOT}}/skills/testing/` before Stage 7, not after. Do not load nineteen
skills because the project is large; load the two or three the current stage needs.
The stack skill (frontend, backend, database-engineering, mobile-development,
blockchain) is loaded only after Stage 5 names it.

Stage 4 and Stage 5 are written down, not held in your head — on a new project they
are the plan and the design another engineer must be able to argue with.
```

**What it does.** Loads the new-project procedure with the full always-on set plus the planning and structure skills, and defers the stack skill until the architecture is decided.

**When to use it.** A new product, a new service, a greenfield repository, or a rewrite of something with no code to conform to. Not for a change to an existing, understood codebase — that is `/feature`.

---

## 2. `/feature`

**File:** `.claude/commands/feature.md`

```markdown
---
description: Build a feature inside an existing project
argument-hint: [the feature, or the issue/ticket]
---

Open `{{AOS_ROOT}}/workflows/feature-development.md` and follow it.

$ARGUMENTS

Load set:

    {{AOS_ROOT}}/RULEBOOK/CORE.md
    {{AOS_ROOT}}/RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md
    {{AOS_ROOT}}/RULEBOOK/CODE-QUALITY.md
    {{AOS_ROOT}}/RULEBOOK/SECURITY.md                if the work touches a surface, data, or a user
    {{AOS_ROOT}}/RULEBOOK/COMMUNICATION.md
    {{AOS_ROOT}}/RULEBOOK/DELIVERY-STANDARDS.md
    {{AOS_ROOT}}/RULEBOOK/DECISION-MAKING.md         only when a Level 2 or 3 choice appears

    the skills the affected area needs — open the SKILL.md for whichever of these the
    change actually touches, not all of them:
    {{AOS_ROOT}}/skills/frontend/SKILL.md
    {{AOS_ROOT}}/skills/backend/SKILL.md
    {{AOS_ROOT}}/skills/database-engineering/SKILL.md
    {{AOS_ROOT}}/skills/design/SKILL.md
    {{AOS_ROOT}}/skills/testing/SKILL.md

Four things must be known before the first line of code: the requirement, the
affected area (identified by reading the code), the acceptance conditions, and the
authority picture. If any is missing, you are at Stage 1 and Stage 3, not Stage 6.

Stage 7 is never skipped, only scaled. A handoff whose §9, §11, and §12 are empty on
work that had real unknowns has lost them.
```

**What it does.** Loads the feature-delivery procedure with the implementation-quality standard and the domain skills selected by the affected area.

**When to use it.** The default command for most work — anything adding or changing behaviour in a project that exists.

---

## 3. `/investigate`

**File:** `.claude/commands/investigate.md`

```markdown
---
description: Diagnose a reported symptom before fixing it
argument-hint: [the symptom, error, or report]
---

Open `{{AOS_ROOT}}/workflows/bug-investigation.md` and follow it. When the cause is
not yet known and locating it *is* the work, also open
`{{AOS_ROOT}}/workflows/debugging.md`.

$ARGUMENTS

Load set:

    {{AOS_ROOT}}/RULEBOOK/CORE.md
    {{AOS_ROOT}}/RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md      Stage 2 in depth
    {{AOS_ROOT}}/RULEBOOK/PROBLEM-SOLVING.md                      the method
    {{AOS_ROOT}}/RULEBOOK/SECURITY.md                             every bug is a candidate vulnerability
    {{AOS_ROOT}}/RULEBOOK/COMMUNICATION.md
    {{AOS_ROOT}}/RULEBOOK/DELIVERY-STANDARDS.md

    {{AOS_ROOT}}/skills/testing/references/test-strategy.md        which layer the regression test belongs in
    {{AOS_ROOT}}/skills/devops-infrastructure/references/logging.md  correlation IDs
    {{AOS_ROOT}}/skills/git/references/fundamentals.md            bisect, blame, log -S, worktrees
    {{AOS_ROOT}}/skills/git/SKILL.md                               one logical change per commit
    {{AOS_ROOT}}/skills/product-engineering/references/engineering-quality-review.md

A symptom tells you where to look; a cause tells you what to change. A fix applied to
a symptom is a defect with evidence attached. "Unknown" is an acceptable diagnosis;
"probably a race somewhere" is not — it is speculation wearing a diagnosis's clothes.

If a test was deleted, weakened, skipped, or retried-until-green to get the suite
green, the fix is not done.
```

**What it does.** Loads the investigation spine and the debugging depth mechanism, with the security posture that treats every bug as a candidate vulnerability.

**When to use it.** "It returns 500 intermittently", "the total is off by one cent", "users report X". Any report where the cause is not yet known.

---

## 4. `/debug`

**File:** `.claude/commands/debug.md`

```markdown
---
description: Debug a specific, reproducible failure
argument-hint: [the failure, stack trace, or command that reproduces it]
---

Open `{{AOS_ROOT}}/workflows/debugging.md` and follow it. It ends by handing a located
cause back to `{{AOS_ROOT}}/workflows/bug-investigation.md` §6, where the fix is made
and verified.

$ARGUMENTS

Load set:

    {{AOS_ROOT}}/RULEBOOK/CORE.md
    {{AOS_ROOT}}/RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md      deep Stage 2
    {{AOS_ROOT}}/RULEBOOK/PROBLEM-SOLVING.md                      §8 — problem-solving vs debugging
    {{AOS_ROOT}}/RULEBOOK/SECURITY.md
    {{AOS_ROOT}}/RULEBOOK/COMMUNICATION.md
    {{AOS_ROOT}}/RULEBOOK/DELIVERY-STANDARDS.md                   verification scaled to the change

    {{AOS_ROOT}}/skills/testing/SKILL.md                          the reproduction
    {{AOS_ROOT}}/skills/devops-infrastructure/references/logging.md   structured instrumentation
    {{AOS_ROOT}}/skills/devops-infrastructure/references/deployment.md  roll back before debugging production

Change one thing at a time. Record the experiments, and record the cause — including
"we never found the root cause". Attaching a debugger to a live process serving users
is a Level 3-shaped action: roll back first, then investigate, because a rollback
preserves the evidence and debugging does not.
```

**What it does.** Loads the debugging method for a failure you can reproduce, with the reproduction and one-thing-at-a-time obligations stated explicitly.

**When to use it.** You have a failing test, a stack trace, or a reproduction. If you do not, use `/investigate`.

---

## 5. `/review`

**File:** `.claude/commands/review.md`

```markdown
---
description: Review a diff, branch, or PR against the standard
argument-hint: [the diff, branch, PR, or file range]
---

Open `{{AOS_ROOT}}/workflows/code-review.md` and follow it.

$ARGUMENTS

Load set:

    {{AOS_ROOT}}/RULEBOOK/CORE.md
    {{AOS_ROOT}}/RULEBOOK/CODE-QUALITY.md          §8 — the mechanical pass
    {{AOS_ROOT}}/RULEBOOK/SECURITY.md               §15 review expectations, §16 the pre-delivery checklist
    {{AOS_ROOT}}/RULEBOOK/DELIVERY-STANDARDS.md

    {{AOS_ROOT}}/skills/git/references/commit-hygiene.md          one logical change; a message that says why
    {{AOS_ROOT}}/skills/git/references/remotes-and-collaboration.md  PR size; the description as the reviewer's artifact
    {{AOS_ROOT}}/skills/testing/references/test-strategy.md       would each test fail if the code were wrong?
    {{AOS_ROOT}}/skills/product-engineering/references/engineering-quality-review.md

Self-review is never skipped at any size. A second reviewer is required when the
change is consequential, crosses a boundary, or touches security, money, or data
integrity. A diff past roughly 400 lines is skimmed, not reviewed — split it.

Report findings with severity and consequence. Never weaken or delete a test to get
green. Never claim a check was run if it was not (`RULEBOOK/CORE.md` §6, non-negotiable 1).
```

**What it does.** Loads the review procedure, the quality enforcement layer, and the security review expectations — plus the reviewability limits that decide whether the diff can be reviewed at all.

**When to use it.** Before requesting review, before merging, or when asked to review someone else's work.

---

## 6. `/refactor`

**File:** `.claude/commands/refactor.md`

```markdown
---
description: Restructure code without changing behaviour
argument-hint: [what to restructure, and the constraint]
---

Open `{{AOS_ROOT}}/workflows/refactoring.md` and follow it.

$ARGUMENTS

Load set:

    {{AOS_ROOT}}/RULEBOOK/CORE.md
    {{AOS_ROOT}}/RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md
    {{AOS_ROOT}}/RULEBOOK/ENGINEERING-PHILOSOPHY.md     §3 anti-overengineering, §4 the floor
    {{AOS_ROOT}}/RULEBOOK/CODE-QUALITY.md                §5 avoiding bloat, §6 dependency discipline
    {{AOS_ROOT}}/RULEBOOK/DELIVERY-STANDARDS.md

    {{AOS_ROOT}}/skills/testing/references/test-strategy.md   what a characterisation suite must cover
    {{AOS_ROOT}}/skills/git/references/commit-hygiene.md      never mix a refactor and a behaviour change in one commit

The precondition: a test suite that proves the current behaviour, or characterisation
tests written first. **If there are no tests, write characterisation tests first, then
refactor.** Without that, it is not a refactor — it is a rewrite with a refactor's
name, and a rewrite needs its own design, its own authority level, and an honest
statement that behaviour may change.

Behaviour is held constant, and a test suite proves it. Every step is committed with
the tests green, and the whole series is self-reviewed as one diff
(`{{AOS_ROOT}}/workflows/code-review.md`).
```

**What it does.** Loads the refactoring procedure with the anti-overengineering rules and the behaviour-preservation obligation.

**When to use it.** Restructuring, extracting, renaming at scale, splitting modules. Not for a rewrite — that is a Level 3 decision.

---

## 7. `/release`

**File:** `.claude/commands/release.md`

```markdown
---
description: Prepare and ship to production
argument-hint: [what is shipping, and to where]
---

Open `{{AOS_ROOT}}/workflows/production-readiness.md` and follow it. A checklist gets
ticked; a gate gets answered. Every item in §13 gets evidence, or an explicit
reasoned "not applicable".

$ARGUMENTS

Load set:

    {{AOS_ROOT}}/RULEBOOK/CORE.md
    {{AOS_ROOT}}/RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md      Stages 9 and 10
    {{AOS_ROOT}}/RULEBOOK/SECURITY.md                            §3.1, §3.2, §11, §14, §15, §16
    {{AOS_ROOT}}/RULEBOOK/DELIVERY-STANDARDS.md                   §1, §3, §6 — the HANDOFF.md template

    {{AOS_ROOT}}/skills/devops-infrastructure/references/deployment.md            rollback, ordering, post-deploy verification
    {{AOS_ROOT}}/skills/devops-infrastructure/references/observability.md         metrics, alerts on symptoms
    {{AOS_ROOT}}/skills/devops-infrastructure/references/logging.md               structured logs, correlation IDs
    {{AOS_ROOT}}/skills/devops-infrastructure/references/infrastructure-security.md  the reachability check
    {{AOS_ROOT}}/skills/database-engineering/references/migrations.md             expand/contract, forward and reverse
    {{AOS_ROOT}}/skills/git/references/tags-and-releases.md                       the annotated tag and the release note
    {{AOS_ROOT}}/skills/testing/references/test-strategy.md                       coverage for the consequence level
    {{AOS_ROOT}}/skills/product-engineering/references/shipping-standards.md      n/a with a reason, never silently skipped

Rollback is one command, pointing at the previous immutable artifact, executed in
staging as part of this change, and fast. A rollback that requires a database change
is not a rollback. A flag gating a security control is not a deployment flag — it is
a weakened control and it is Level 3.

Production deployment is a Level 3 decision (`RULEBOOK/CORE.md` §4.2). Stop and
obtain explicit approval before executing it. State what is knowingly shipping
incomplete; the defect is not the incompleteness, it is that it was discovered later.
```

**What it does.** Loads the production-readiness gate, the security and delivery checks, and the infrastructure mechanics that make a rollback real.

**When to use it.** Cutting a release, deploying to production, or passing a readiness gate.

---

## Command set at a glance

| Command | Workflow it opens | Core skill reference | Never skip |
|---|---|---|---|
| `/new-project` | `workflows/new-project.md` | `skills/product-engineering` | Stage 7, Stage 10 |
| `/feature` | `workflows/feature-development.md` | the affected-area skill | Stage 7 |
| `/investigate` | `workflows/bug-investigation.md` | `skills/testing/references/test-strategy.md` | the reproduction |
| `/debug` | `workflows/debugging.md` | `skills/testing/SKILL.md` | the reproduction |
| `/review` | `workflows/code-review.md` | `skills/git/references/commit-hygiene.md` | the security checklist |
| `/refactor` | `workflows/refactoring.md` | `skills/testing/references/test-strategy.md` | behaviour preservation |
| `/release` | `workflows/production-readiness.md` | `skills/devops-infrastructure/references/deployment.md` | the rollback plan |

## Notes on the command files themselves

- **Frontmatter.** `description:` is what appears in the slash-command menu. `argument-hint:` is a reminder of what to type. Both are harness presentation, not AOS content.
- **`allowed-tools:`** may be added to a command file in recent Claude Code versions to pre-approve a tool set for that command. Verify it against your installed version before relying on it; if it is unsupported, the command still works without it.
- **If a named document is missing**, say so out loud rather than substituting something you have not read. Substituted content is the failure mode `RULEBOOK/CORE.md` §6, non-negotiable 2 exists to prevent.
- **Commands are not a substitute for the load model.** They name the documents; the model still decides, per `CORE.md` §2.2, whether the task needs the ones listed as optional.