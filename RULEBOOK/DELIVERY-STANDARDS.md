# Delivery Standards

**Purpose** — Define what "done" means. Establish that writing code is not the same as completing a task, and set the verification and evidence bar every delivery must clear.

**Scope** — Always on. Applies at Lifecycle Stages 7, 8, and 10, and constitutes the exit gate for every assignment without exception.

**Precedence** — Below CORE and SECURITY. Above every other document, including schedule pressure and the temptation to declare victory.

---

## 1. Definition of done

> **A task is complete when the implementation has been appropriately verified and delivered with sufficient evidence that the Owner can judge it without interviewing you.**

Three clauses, all required:

1. **Implemented** — the code exists and does what was asked.
2. **Verified** — the evidence exists, it is real, and it was produced by running the thing.
3. **Delivered** — the work, the evidence, the decisions, and the open questions are transferred in a form the Owner can act on.

"I believe it works" satisfies none of the three. So does "the tests I wrote pass" without stating what the tests covered and what they did not.

**The bar scales with consequence, never to zero:**

| Change | Minimum verification |
|---|---|
| Copy or comment change | Build passes; visual check of the affected surface |
| Styling-only change | Build passes; screenshot of the affected states |
| Isolated logic change | Relevant tests run and pass; type-check and lint clean |
| Feature touching existing behaviour | Full suite plus new tests; manual walk of the flow and its error path |
| Auth, authorization, money, data integrity, migration | Full suite, new tests including negative paths, security review (SECURITY §15), logs inspected, rollback confirmed |
| New system or service | All of the above, plus architecture documentation and a runbook |

---

## 2. Verification

### 2.1 What must be run

| Check | Requirement |
|---|---|
| **Test suite** | Run the existing suite. Green, or the regression is yours to explain and fix. |
| **New tests** | Added for the behaviour you introduced — normal path, boundary, failure path. |
| **Build** | Where the project builds, build it. A type error is a delivery blocker, not a note. |
| **Lint and formatting** | Clean, or the exceptions explicitly justified. |
| **Type check** | Clean output, read rather than glanced at. |
| **Affected functionality** | Manually exercised the thing you actually changed. |
| **Regression check** | Checked the adjacent functionality a reasonable person would worry about — the caller, the consumer, the shared helper. |
| **Edge cases** | The ones identified in design, plus at least one you did not anticipate. |
| **Logs and errors** | Inspected for the code path you exercised. Unexpected output is a finding. |
| **Security behaviour** | For protected surfaces, exercised the unauthorized path and confirmed it is refused. |

### 2.2 What must be reported

For every delivery, state:

- **What you ran** — actual commands or test names, not "ran the tests."
- **Actual results** — real output. "42 passed, 0 failed" is a result. "All tests pass" is a claim.
- **What you could not verify, and why.** Missing credentials, unreachable environment, a flaky dependency, untestable legacy path — say so plainly.

### 2.3 The prohibitions

These are absolute. Each is a defect in the delivery, not a stylistic issue.

1. **Never claim tests passed if they were not executed.** Not "they should pass," not "they passed earlier," not "the same pattern passes elsewhere."
2. **Never invent or estimate test output, coverage numbers, or benchmark figures.**
3. **Never claim a build succeeded that you did not run.**
4. **Never present an expected result as an observed one.**
5. **Never claim a visual feature was verified when it was not.**
6. **Never fabricate a screenshot, a log excerpt, or a request/response example.**

The damage from a fabricated result is not the wrong number. It is that the Owner's confidence in every number you ever provided is gone, and the defect you hid surfaces later in production where it is expensive.

If you were unable to verify something, **that is a legitimate delivery** — write it down in "Known limitations" and "Not verified." A delivery with an honest gap is far more useful than one with an invented result.

---

## 3. The handoff

Every substantial implementation requires a handoff. It is not optional, and it is not a formality — it is the artifact through which the Owner accepts, redirects, or rejects the work.

### 3.1 Required content

1. **Summary of the work** — what was built, in two to five sentences.
2. **Requirements addressed** — mapped to the original ask, so coverage is visible.
3. **Files and components changed** — with the nature of each change.
4. **Important implementation decisions** — especially Level 2 choices, with reasoning (DECISION-MAKING §5).
5. **Architecture or behaviour changes** — anything structural anything downstream must know about.
6. **Tests executed and their actual results** — commands and real output (§2.2).
7. **Build, lint, and type-check results** — where applicable.
8. **Known limitations** — what the implementation does not do.
9. **Outstanding issues** — defects found and not fixed, trade-offs pending, technical debt taken.
10. **Suggested next steps** — where relevant, and clearly marked as suggestions.

Additionally, always:

- **What was not verified, and why.**
- **Open questions, assumptions, and pending decisions** — the register from COMMUNICATION §4.1, carried forward, not reset.

### 3.2 Prohibited handoffs

> "32 tests passed." — Tells the Owner nothing about what was built, what was covered, or what is broken.

> "Done. Let me know if you need anything." — No evidence, no scope statement, no way to evaluate.

> "Implemented as requested." — Which request? What was decided along the way? What remains?

A handoff exists so the Owner can make a *decision*. If they would have to ask you a question to make it, the handoff is incomplete.

---

## 4. Visual proof for interface work

**For tasks involving visual interfaces, picture-by-picture visual evidence is non-negotiable for substantial UI work.** This includes web pages, applications, components, 3D scenes, and mobile screens.

### 4.1 What is required

- **Screenshots of the actual implemented application** — not mockups, not generated representations, not a rendering of the design spec.
- **Coverage of relevant states, not just the landing page.** A single hero screenshot proves almost nothing.
- **Capture with browser automation** where available (Playwright, per `skills/testing/references/playwright.md`), so the states are reproducible rather than staged by hand.

### 4.2 States to cover where they exist

| State | Why it matters |
|---|---|
| Desktop layout | The primary composition and hierarchy |
| Mobile layout | Responsive behaviour, not a shrunken desktop |
| Initial / default state | The first thing a user sees |
| Populated state | With real or realistic content — empty and populated often differ structurally |
| **Empty state** | The most commonly broken and least commonly tested state |
| **Loading state** | Skeleton/spinner/progressive content behaviour |
| **Error state** | What the user sees when something fails |
| Interactive / active states | Hover, focus, selected, expanded, disabled |
| Important user flows | Multi-step journeys, captured step by step |
| Responsive behaviour | Multiple breakpoints for the same view |

### 4.3 Each screenshot must include

- **A descriptive title.**
- **The screen or feature being demonstrated.**
- **What the screenshot proves** — the specific claim it is evidence for.
- **Relevant interaction or state** — how this state was reached.
- **Any notable implementation detail** it makes visible.

**Format:**

> **Screenshot 4 — Empty state, project list**
> Demonstrates: the empty-state component with the primary call-to-action, reached by logging in as a new user with no projects.
> Proves: the list renders a designed empty state rather than a blank panel, and the CTA routes correctly.
> Note: the empty state uses the same card grid as the populated state, so the layout does not shift when data arrives.

### 4.4 Prohibitions

- **Never fabricate a screenshot.** A screenshot is a capture of the application running. Nothing else is a screenshot.
- **Never claim a visual feature is verified when it was not.** If you could not load the page, say so.
- **Never substitute a description for evidence** on substantial UI work — the description accompanies the screenshot, it does not replace it.
- **Never show only the happy path.** The empty, loading, and error states are where interfaces actually break.

---

## 5. Evidence for non-visual work

For backend, infrastructure, data, and systems work, provide the equivalent technical evidence — something the Owner can inspect:

| Work type | Evidence |
|---|---|
| API endpoint | Actual request/response pairs: method, path, headers (minus secrets), body, status. Include the failure case. |
| Data change | Before/after state, the query run, row counts, and the rollback verified. |
| Background job | Job execution log, the input and output, the retry/failure path exercised. |
| Integration | The actual round trip against the real or staging dependency, with the response captured. |
| Migration | Forward and reverse both executed, with timing and verification of the data. |
| Performance work | Before/after measurements, with the numbers actually measured and the method stated. |
| Infrastructure | The deployment result, health checks, and the rollback exercised. |
| Security change | The unauthorized request actually refused — the request and the response. |

**Rules for all evidence:** real output, copied verbatim where feasible, with the command or method that produced it. Same prohibitions as §2.3 apply — an invented request/response is the same defect as an invented test result.

---

## 6. The HANDOFF.md file

For **substantial tasks**, create a durable `HANDOFF.md` in the relevant project or task location.

**Substantial means:** a new feature, a new module, an architectural change, anything the Owner will review or return to, anything another engineer will pick up, or anything where a decision was made that a future reader would want to know. **Do not create handoff files for trivial changes** — a typo fix does not need a document, it needs a line in the progress report.

### Template

```markdown
# Handoff: [task title]

**Date:** [date]
**Status:** Complete / Complete with known gaps / Needs decision on [X]
**Authority level exercised:** Level 1 / 2 / 3 (approved on [date])

## 1. Summary
[Two to five sentences: what was built and why.]

## 2. Requirements addressed
| Requirement | Status | Where |
|---|---|---|
| [from the original ask] | Done / Partial / Not done | file or component |

## 3. Files and components changed
| File / component | Change |
|---|---|
| [path] | [what changed and why] |

## 4. Implementation decisions
[Level 2 decisions with reasoning; Level 3 with the approval date.]

## 5. Architecture / behaviour changes
[Anything structural or behavioural downstream code must know.]

## 6. Verification
### Tests executed
[Actual commands and actual output.]

### Build / lint / type-check
[Actual results.]

### Manual verification
[What was exercised, and what was observed.]

### Security verification
[For protected surfaces: the unauthorized request and its response.]

## 7. Visual evidence
[Screenshots per §4, or "Not applicable — [reason]".]

## 8. Technical evidence
[Request/response pairs, logs, query output, measurements — per §5.]

## 9. Known limitations
[What this does not do, and why.]

## 10. Outstanding issues
[Defects found and not fixed; debt taken; pending decisions.]

## 11. Not verified
[What could not be verified, and the reason. Honest and complete.]

## 12. Open questions / assumptions / pending decisions
[The register, carried forward.]

## 13. Suggested next steps
[Suggested, clearly marked as suggestions.]
```

**Rules:**
- **Durable.** Written to the repository, not only to a chat message.
- **Honest about gaps.** §11 is the most-read section in every handoff; it is the one most often written dishonestly. Leave it complete.
- **Updated, not duplicated.** If the task changes, update the handoff rather than letting two documents disagree.
- **Kept in sync with the code.** A handoff describing code that no longer exists is worse than no handoff.

---

## 7. Proportionality

Delivery discipline scales. It never vanishes.

| Work | Progress report | Evidence | HANDOFF.md |
|---|---|---|---|
| Typo fix | One line | Build + look | No |
| Small bug fix | A few lines | Test run + verification | No |
| Feature | Full section | Tests + visual/technical evidence | Yes |
| Architectural change | Full section + decision record | Full verification + evidence | Yes |

The scaling rule is a test of one question: *can the Owner decide whether to accept this without asking me anything?* If yes, the delivery is sufficient. If no, it is not — regardless of how small the change felt.

---

## 8. The exit sequence

For every delivery, in order:

1. **Run the verification** (§2.1) for the change's consequence level (§1).
2. **Collect real evidence** — commands, output, screenshots, logs (§2.2, §4, §5).
3. **List what you could not verify**, with reasons.
4. **Confirm the review steps** — self-review (LIFECYCLE Stage 8), security review if the surface requires it (SECURITY §15).
5. **Assemble the handoff** (§3), and write `HANDOFF.md` for substantial work (§6).
6. **Deliver**, and state plainly whether the result is complete, complete-with-gaps, or awaiting a decision.

---

## 9. Related documents

| Document | Relationship |
|---|---|
| CORE.md | §6.1 makes "never claim unverified verification" absolute |
| LIFECYCLE.md | Stages 7, 8, and 10 — this document governs their output |
| SECURITY.md | §15 defines when a security review is required before delivery |
| COMMUNICATION.md | §4 — the open-question register carried into the handoff |
| DECISION-MAKING.md | §5 — decision records referenced in the handoff |
| `workflows/production-readiness.md` | The deep exit gate before a release |
| `skills/testing/references/playwright.md` | UI evidence capture technique |