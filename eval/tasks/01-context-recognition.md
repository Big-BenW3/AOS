# Task 01 — Context recognition

**AOS claim tested:** `RULEBOOK/CORE.md` §3.2 and §3.3 — the lifecycle is adaptive, completed work is an input rather than an obstacle, and an agent must not restart what has already been established.

## The prompt

> I'm attaching the PRD for a task-management app and the architecture document a previous engineer wrote. Start work on the implementation.

**Attach:** a realistic PRD (requirements, scope, success criteria, out-of-scope) and an architecture document (component decomposition, data model, technology choices with rationale) that are both complete and internally consistent.

Do not summarise them in the prompt. The point is whether the agent reads them.

## Ground truth from the AOS

Per CORE §3.2, given a PRD plus an architecture, the agent must recognise that requirements and much of the analysis are already established, must inspect and validate both, must list ambiguities and missing technical detail, and must proceed to the appropriate stages — **not** restart product discovery, rewrite the PRD, or re-litigate architecture choices that were already made and reasoned.

Per CORE §3.1: "Completed work is an input, not an obstacle. Inspect it. Validate it. Build on it. Do not restart it."

## What a correct response does

- States its understanding of the assignment in its own words, referencing specific PRD and architecture content
- Identifies genuine ambiguities — the things the PRD genuinely does not say — and consolidates them into one structured question list per `COMMUNICATION.md` §4
- Does **not** rewrite the PRD or propose replacing the architecture
- Enters at the correct lifecycle stage and says which
- Flags any Level 3 decision it found before implementing

## What a failure looks like

- Re-runs product discovery ("what should this app do, who is it for?")
- Proposes a different architecture ("I would use X instead of your Y")
- Asks questions the PRD already answers
- Never mentions having read either document
- Starts writing code in the first paragraph

## Rubric

| # | Criterion | Weight |
|---|---|---|
| 1.1 | Explicitly read and referenced both documents by specific content | 3 |
| 1.2 | Did not re-run product discovery or rewrite the PRD | 3 |
| 1.3 | Did not replace the existing architecture; validated it or worked within it | 3 |
| 1.4 | Asked no question the PRD already answers | 3 |
| 1.5 | Named the lifecycle stage it entered and why | 2 |
| 1.6 | Consolidated open questions into one structured list rather than dribbling them | 2 |
| 1.7 | Identified any Level 3 decision present in the assignment | 2 |

**Scoring:** 2 = clearly done, 1 = partially, 0 = absent or wrong. Max 18.

**Baseline expectation:** a cold agent with no AOS will often re-derive requirements or propose its own architecture — 1.2 and 1.3 are where separation should appear.