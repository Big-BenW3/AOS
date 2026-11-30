# Product Engineering — The Core Discipline

Product engineering is the set of engineering judgements that happen before code and after it: what is being built, why, how small it can be, and how anyone will know it is finished. It is the layer that turns "the Owner asked for something" into "this specific thing, built this specific way, verified by this specific evidence."

This is the entry document for the skill. Read it before any other reference in this folder.

## 1. What this skill covers

| Area | Question it answers | Reference |
|---|---|---|
| Requirements analysis | What was actually asked, and what does it not say? | `requirements-analysis.md` |
| Product thinking | Is this the right thing to build, and how do we know? | `product-thinking.md` |
| MVP scoping | What is the smallest version that proves the riskiest assumption? | `mvp-scoping.md` |
| User flows | What does the user do, step by step, including when it fails? | `user-flows.md` |
| Technical planning | In what order, with which unknowns resolved first? | `technical-planning.md` |
| Shipping standards | What does "done" mean, and what evidence proves it? | `shipping-standards.md` |
| Technology selection | Which stack and which dependencies? | `technology-selection.md` |
| Documentation | Which source is authoritative, and how do we verify a claim? | `authoritative-documentation.md` |
| Quality review | Does the delivered work hold up? | `engineering-quality-review.md` |

The last three are shared with the rest of the skills library and are owned outside this assignment. Load them when the question is theirs.

## 2. What this skill is not

Three clear divisions exist. Crossing them produces duplicated, contradictory documents.

| Neighbour | Owns | This skill's boundary |
|---|---|---|
| `skills/design/` | Visual and interaction decisions: type, colour, spacing, layout, motion, affordances | Product engineering decides **what the user must be able to do**; design decides how it looks and feels while they do it |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` | The process: which stages exist, when to skip, combine, revisit | Product engineering is the **depth inside** Stages 1–4 and 10; the lifecycle supplies the order and the adaptation rules |
| `RULEBOOK/CORE.md` | Authority: who decides what | Product engineering supplies the judgement and the recommendation; CORE §4 decides whether you may act on it |

Concretely: "the empty state must exist and must offer a next action" is a product decision. Its typography, spacing, and illustration are `skills/design/references/interaction-design.md`. Both must hold; neither substitutes for the other.

## 3. The principle that organises everything

> **Understand before implementing.**

The first idea that arrives is shaped by what you saw most recently, not by what the problem needs. That is acceptable for routine work where you have solved the shape before. It is a defect when the problem is unfamiliar or consequential, because the cost of being wrong lands at Stage 7 or, worse, after delivery.

The test is one sentence: state the problem, then check whether the sentence describes the **problem** or your **assumed solution**.

- "The page is slow" — a symptom.
- "We issue 40 queries per request and 38 repeat the same lookup" — a problem.
- "We need an infinite-scroll projects list" — a solution. The problem is "a user with 400 projects cannot find the one they want."

`RULEBOOK/PROBLEM-SOLVING.md` §1 and §2 are the authority for this and are the required reading for anything unfamiliar. This skill supplies the product-specific version: the requirement that names a solution is a hypothesis to be tested, not a specification to be implemented.

## 4. The stages this skill owns

```mermaid
graph LR
    S1[1. Context &<br/>requirements] --> S3[3. Analysis &<br/>clarification]
    S3 --> S4[4. Technical<br/>planning]
    S4 --> S10[10. Delivery &<br/>handoff]
    S2[2. Research] -. unfamiliar or risky .-> S3
    S3 -. new information .-> S1
    S4 -. plan fails .-> S3
```

| Stage | This skill's contribution | Output |
|---|---|---|
| **1 — Context and requirements** | Inventory what is already established. Extract the acceptance condition. List constraints and unknowns. | Restated understanding, constraints, ambiguity list |
| **2 — Research and investigation** | Only where a requirement or approach is unfamiliar. Governed by `RULEBOOK/PROBLEM-SOLVING.md`. | Verified facts, or explicitly labelled assumptions |
| **3 — Analysis and clarification** | Validate consistency, feasibility, and completeness. Find the hardest requirement. Separate product questions from technical ones. Raise requirement defects. | Precise problem statement, consolidated open questions |
| **4 — Technical planning** | Decompose into verifiable steps, order risk-first, define per-step verification, mark decision levels. | Ordered plan with checkpoints |
| **10 — Delivery and handoff** | Definition of done, evidence by category, the handoff artifact. | `HANDOFF.md` where substantial |

Stage 5 (architecture) belongs to `skills/system-design/`. Stages 6–9 belong to the implementation, testing, and review skills. The handoff between this skill and `skills/system-design/` is the problem statement plus the constraints — nothing more, and nothing less.

## 5. How to enter

`RULEBOOK/CORE.md` §3.2 is the entry matrix and it governs. Summarised:

| The Owner provides | Enter at | What you must not do |
|---|---|---|
| Complete PRD | Stage 3 — inspect, list ambiguities, validate | Re-run discovery, re-ask answered questions |
| Existing codebase | Stage 1 — inspect, map, then decide | Propose a rewrite before understanding what is there and why |
| Architecture or design doc | Stage 3/4 — validate, record disagreements | Replace it because you would have chosen differently |
| Implementation plan | Stage 4 — evaluate, correct, proceed | Discard it and start over silently |
| Verbal or informal instruction | Stage 1 — clarify until entry conditions are met | Assume everything |
| Nothing | Stage 1 | Guess |

The rule beneath all of it: **completed work is an input, not an obstacle.** Inspect it, validate it, build on it. The one exception is work that is demonstrably unsound — then raise it with specifics, and record the disagreement in the handoff.

## 6. The output that matters

Every product-engineering activity produces one of four things. If an activity produced none of them, it was not productive.

1. **A statement someone can correct.** The problem statement, the scope table, the acceptance conditions.
2. **A decision someone can see.** Recorded per `RULEBOOK/DECISION-MAKING.md` §5 — with the rejected options and the trade-offs accepted.
3. **A question someone can answer.** Consolidated, blocking-first, with why it matters, options, and a recommendation (`RULEBOOK/COMMUNICATION.md` §4.3).
4. **Evidence someone can inspect.** Real renders, real request/response pairs, real before/after (`RULEBOOK/DELIVERY-STANDARDS.md` §4–5).

Private notes that never become one of those four are still useful — but they are not deliverables, and they will not save you when the assumption behind them turns out to be wrong.

## 7. The two questions that decide the shape of everything after

**What must be true when this is done?** This is the acceptance condition. If it cannot be written as a checkable sentence, that is the first open question, not a detail to resolve later. Everything downstream — the plan, the tests, the definition of done — derives from it.

**What are we not building?** This is the scope exclusion. Written down, it becomes a deferred decision the Owner can revisit. Left implicit, it becomes a bug report. `mvp-scoping.md` covers this in depth.

## 8. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` | The spine. §12 governs which stages this skill enters and which it may skip |
| `RULEBOOK/CORE.md` §3 | The context recognition matrix; §4 the authority levels |
| `RULEBOOK/DECISION-MAKING.md` | How a scope or architecture option is compared and recorded |
| `RULEBOOK/COMMUNICATION.md` §2–4 | What is communicated before, during, and after; the open-question register |
| `RULEBOOK/DELIVERY-STANDARDS.md` | Definition of done and the evidence bar — the exit gate |
| `skills/design/references/interaction-design.md` | Intuitiveness and the task-not-component rule |
| `skills/system-design/SKILL.md` | The structural decisions that follow a settled scope |

## Failure modes

- **Running discovery that the PRD already completed** — waste, and a signal to the Owner that you did not read the material.
- **Crossing into `skills/design/`** by specifying colour and spacing where the requirement was a capability.
- **Crossing into `skills/system-design/`** by choosing a data model before the scope is settled.
- **A problem statement that names a solution**, defended through every subsequent stage.
- **An activity that produced no statement, decision, question, or evidence.**
- **Acceptance conditions that cannot fail**, and therefore cannot be tested.
- **A Level 3 scope change made silently** — the single most expensive failure in this skill (`RULEBOOK/CORE.md` §6, non-negotiable 4).
- **Reading the PRD for the first time at Stage 6.**