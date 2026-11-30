# Shipping Standards

"Shipped" is not a synonym for "merged". It is not a synonym for "deployed". It means **verified, in the environment where it matters, with evidence the Owner can inspect.**

`RULEBOOK/DELIVERY-STANDARDS.md` is the authority and is always on. This reference applies it to the specific question a product engineer faces at the end of work: what does done mean for this category of change, and what artifact proves it.

## 1. The definition of done

> **A task is complete when the implementation has been appropriately verified and delivered with sufficient evidence that the Owner can judge it without interviewing you.**

Three clauses, all required (`RULEBOOK/DELIVERY-STANDARDS.md` §1):

1. **Implemented** — the code exists and does what was asked.
2. **Verified** — the evidence exists, it is real, and it was produced by running the thing.
3. **Delivered** — the work, the evidence, the decisions, and the open questions are transferred in a form the Owner can act on.

"I believe it works" satisfies none of the three. So does "the tests I wrote pass" without stating what they covered and what they did not.

The bar scales with consequence and **never reaches zero** (`RULEBOOK/CORE.md` §6, non-negotiable 5):

| Change | Minimum verification |
|---|---|
| Copy or comment change | Build passes; visual check of the affected surface |
| Styling-only change | Build passes; screenshots of the affected states |
| Isolated logic change | Relevant tests run and pass; type-check and lint clean |
| Feature touching existing behaviour | Full suite plus new tests; manual walk of the flow and its error path |
| Auth, authorization, money, data integrity, migration | Full suite, new tests including negative paths, security review, logs inspected, rollback confirmed |
| New system or service | All of the above, plus architecture documentation and a runbook |

## 2. What must be run, and what must be reported

Run everything in the table applicable to the change's consequence level. Then report, per `RULEBOOK/DELIVERY-STANDARDS.md` §2.2:

- **What you ran** — the actual command or the actual test names.
- **Actual results** — real output. "42 passed, 0 failed" is a result. "All tests pass" is a claim.
- **What you could not verify, and why** — missing credentials, an unreachable environment, a flaky dependency, an untestable legacy path. Say it plainly.

An unverifiable item is a legitimate delivery. An invented result is not. The damage from a fabricated result is not the wrong number — it is that the Owner's confidence in every number you ever provided is gone (`RULEBOOK/DELIVERY-STANDARDS.md` §2.3).

## 3. Evidence type by work category

This is the table a product engineer uses to decide what to collect, before starting the work rather than after.

| Category | Required evidence | What it proves | Prohibited |
|---|---|---|---|
| **UI / interface** | Real renders of the actual application, captured with browser automation where available: desktop and mobile layout, default, populated, empty, loading, error, interactive states, and the important flows step by step (`RULEBOOK/DELIVERY-STANDARDS.md` §4) | That the interface exists and behaves in the states that matter | A mockup, a generated representation, a rendering of the spec, or a description in place of a capture |
| **API / backend** | Real request/response pairs — method, path, headers minus secrets, body, status — including the failure case (`skills/backend/references/api-design.md`) | That the contract is real and the error shape is what was designed | A hand-written example with no provenance |
| **Background job** | The job execution log, the input, the output, and the retry/failure path exercised | That it runs and that its failure path is defined | A log of a run you did not trigger |
| **Data change** | Before/after state, the query run, row counts, and the rollback verified | That the change did what it claimed and can be undone | A count with no query |
| **Migration** | Forward **and** reverse both executed, with timing and verification of the data (`RULEBOOK/CORE.md` §4.2 lists migrations as Level 3) | That the change is reversible before it touches production | A forward-only run |
| **Integration** | The actual round trip against the real or staging dependency, with the response captured | That the external contract holds at the pinned version | A recorded fixture presented as a live call |
| **Performance** | Before/after measurements, with the numbers actually measured and the method stated | That the optimisation is real | An estimated improvement |
| **Infrastructure** | The deployment result, health checks, and the rollback exercised | That it deploys and that the escape hatch works | A plan for the rollback |
| **Security change** | The unauthorized request actually refused — the request and the response (`RULEBOOK/SECURITY.md` §3.2) | That the control is real, not described | "The middleware handles it" |

Each screenshot carries a descriptive title, the screen or feature, what it proves, how the state was reached, and any notable implementation detail (`RULEBOOK/DELIVERY-STANDARDS.md` §4.3). Every diagram gets an explanation of what it shows and why the design makes sense (`RULEBOOK/COMMUNICATION.md` §5).

## 4. The rule that governs all of it

> **A change is not shipped because it is merged. It is shipped when it is verified in the environment where it matters.**

Merged means the branch is gone. It says nothing about whether the behaviour works against the real database, at the real viewport, with the real data volume, behind the real auth.

For most work the distinction is irrelevant — the change is small and local verification is the verification that matters. For anything crossing a boundary, the distinction is the whole job. A migration merged is not a migration verified; the reverse path has to have been executed. A responsive layout verified at 1440px is not verified at 390px. An endpoint tested against a mock is not tested against the provider.

**Add the environments to the plan**, at Stage 4, so that the environment is available when the verification is due:

| Environment | Requires |
|---|---|
| Real device or real viewport | Playwright at the target profiles (`skills/testing/references/playwright.md`) |
| Real provider | Staging credentials — a blocker to raise at Stage 1, not Stage 7 |
| Real data volume | A seeded dataset of the required size |
| Production-like configuration | The same env-var surface, the same feature flags, the same timeouts |
| Rollback path | Executed, not described |

## 5. The handoff as a durable artifact

Every substantial implementation requires a handoff. It is the artifact through which the Owner accepts, redirects, or rejects the work (`RULEBOOK/DELIVERY-STANDARDS.md` §3).

For substantial work — a new feature, a new module, an architectural change, anything the Owner will review or return to, anything another engineer will pick up, anything where a decision was made that a future reader would want to know — write **`HANDOFF.md`** in the repository, not only into a chat message.

The template is in `RULEBOOK/DELIVERY-STANDARDS.md` §6. What follows is the guidance that makes the difference between a handoff that gets read and one that does not.

**§9 Known limitations and §11 Not verified are the most-read and most often dishonest sections.** Leave them complete. A defect you found and did not fix belongs in §10 Outstanding issues. A thing you could not check belongs in §11 with the reason.

**§12 carries the register forward, not reset.** The open questions, assumptions, and pending decisions from `RULEBOOK/COMMUNICATION.md` §4.1 arrive at delivery still open. A handoff whose §12 is empty on work that had three blocking questions is a handoff that lost them.

**Rules:** durable, honest about gaps, updated rather than duplicated, and kept in sync with the code. A handoff describing code that no longer exists is worse than no handoff.

Do not create handoff files for trivial changes — a typo fix needs a line in the progress report, not a document.

## 6. The release checklist

Run before declaring a change shipped. Items that do not apply are marked "n/a" with the reason; they are never silently skipped.

```markdown
## Release checklist — [change / version]

**Consequence level:** [from DELIVERY-STANDARDS §1]

### Correct
- [ ] The behaviour matches the acceptance conditions from the plan, item by item
- [ ] The error path was exercised, not reasoned about
- [ ] The empty state was rendered, not assumed
- [ ] Edge cases from design were tested, plus at least one not anticipated
- [ ] The unauthorized path returns the refusal (`RULEBOOK/SECURITY.md` §3.2)

### Verified
- [ ] Existing suite run; green, or the regression explained and fixed
- [ ] New tests added for normal, boundary, and failure paths
- [ ] Build, lint, and type-check run and their output read, not glanced at
- [ ] Logs inspected for the exercised code path
- [ ] Evidence collected per §3 above, and it is real

### Safe
- [ ] Migration forward and reverse both executed, with timing
- [ ] Rollback confirmed — executed or demonstrated, not described
- [ ] Feature flag or kill switch exists where blast radius requires it
- [ ] Monitoring or alerting covers the changed path
- [ ] Not verified items listed with reasons

### Complete
- [ ] Documentation updated, including the parts the change invalidated
- [ ] Decision records written for Level 2+ choices (`RULEBOOK/DECISION-MAKING.md` §5)
- [ ] Level 2 and Level 3 decisions surfaced so the Owner can overrule them
- [ ] HANDOFF.md written for substantial work; §9–§12 complete
- [ ] Nothing claimed verified that was not

### Released
- [ ] Deployed to the environment where it matters
- [ ] Post-release verification run — see §7
- [ ] Version tag and changelog entry created, where the project tags releases
      (`skills/git/references/tags-and-releases.md`)
```

## 7. Post-release verification

Shipping is a checkpoint, not a finish line. After the change is live:

1. **Exercise the real path.** One real request through the real system, not a synthetic health check. The health check proves the process is up; it proves nothing about the feature.
2. **Read the logs for the new code path.** Unexpected output is a finding (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §8).
3. **Check the metric you would have noticed on.** Error rate, latency, the count of the new event — whichever number would have moved if the change were wrong.
4. **Confirm the rollback still works.** If it was exercised before release, confirm it is still reachable after.
5. **Record the result, including a clean one.** Post-release verification that found nothing is evidence; unrecorded silence is not.

The window matters. Long enough for the traffic that exercises the path to have occurred — for a low-traffic system, that may mean a day, and it should be said.

## 8. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/DELIVERY-STANDARDS.md` | The authority. §1 definition of done, §2 verification, §3 handoff, §4 visual proof, §5 technical proof, §6 the HANDOFF.md template, §7 proportionality, §8 exit sequence |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` | §7 testing and verification, §8 review, §10 delivery |
| `RULEBOOK/COMMUNICATION.md` §4 | The open-question register carried into the handoff |
| `RULEBOOK/SECURITY.md` §3, §7 | The negative authorization path; rotation before scrubbing |
| `skills/testing/references/playwright.md` | UI evidence capture technique and the viewport profiles |
| `skills/git/references/tags-and-releases.md` | The tag and changelog discipline after a release |
| `references/user-flows.md` | The states that must be rendered as evidence |

## Failure modes

- **Declaring done at merge.**
- **A handoff whose §11 is empty** on work with real unknowns.
- **The open-question register reset** at delivery instead of carried forward.
- **Only the happy path rendered** — empty, loading, and error are where interfaces break.
- **A mobile layout verified at desktop width**, or not verified at all.
- **A migration verified forward only.**
- **A rollback described instead of executed.**
- **An invented request/response example**, which is the same defect as an invented test result.
- **"Not applicable" with no reason.**
- **No post-release check**, on a change whose failure would be visible within an hour.
- **A claim that an earlier similar case verified this one** (`RULEBOOK/DELIVERY-STANDARDS.md` §2.3).
- **`HANDOFF.md` written for a typo fix**, or not written for a new module.