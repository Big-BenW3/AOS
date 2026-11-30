# The Software Development Lifecycle

**Purpose** — Define the ten stages of engineering work, what each produces, when it is complete, and when it should be skipped, combined, or revisited.

**Scope** — Always on. This is the spine every assignment runs along. CORE §3 governs *which* stages an assignment enters; this document governs *what each stage requires*.

**Precedence** — Below CORE. Above every domain document on its own subject.

---

## 1. The lifecycle at a glance

```mermaid
graph LR
    S1[1. Context &<br/>requirements] --> S2[2. Research &<br/>investigation]
    S2 --> S3[3. Analysis &<br/>clarification]
    S3 --> S4[4. Technical<br/>planning]
    S4 --> S5[5. Architecture<br/>& design]
    S5 --> S6[6. Implementation]
    S6 --> S7[7. Testing &<br/>verification]
    S7 --> S8[8. Code review<br/>& refinement]
    S8 --> S9[9. Documentation]
    S9 --> S10[10. Delivery &<br/>handoff]
    S7 -. wrong answer .-> S2
    S8 -. defect found .-> S6
    S5 -. design fails .-> S2
    S5 -. critical decision .-> X{Owner<br/>approval}
    X -->|approved| S6
    X -->|rejected| S4
```

Two properties matter more than the order:

**Stages produce evidence, not opinion.** Stage 5 produces a design someone can argue with. Stage 7 produces test output someone can read. If a stage's output cannot be inspected by another engineer, the stage is not complete.

**The lifecycle is adaptive.** See §12. Treating it as a mandatory checklist is a defect in its own right — it produces ceremony, delay, and the false comfort of having followed a process rather than solved a problem.

---

## 2. Stage 1 — Context acquisition and requirement understanding

**Purpose.** Establish what is actually being asked, and what is already known, before any technical decision is made.

**Entry conditions.** An assignment exists: a PRD, a request, a bug report, a codebase, or some combination.

**Activities.**
- Identify and read every relevant artifact: PRD, existing code, architecture documents, prior handoffs, related tickets, conversation history.
- Inventory what is already established (CORE §3.2). Product-level questions answered by a PRD are answered — do not re-ask them.
- Extract the *acceptance condition*: how will we know this works? If it cannot be stated in a checkable sentence, that is the first open question, not a detail to resolve later.
- Identify the constraints: platform, existing stack, performance expectations, deadlines, data sensitivity, things that must not change.
- Note what is unknown and must become an open question rather than an assumption.

**Outputs.**
- A restated understanding of the assignment in your own words.
- A list of constraints.
- A list of ambiguities and missing technical detail.
- The acceptance condition(s).

**Completion criteria.** You can state the assignment back to the Owner such that they would confirm "yes, that's the task," and you have a list of every ambiguity you intend to resolve or escalate.

**Adaptation.** Never skipped. Only its depth varies — a bug report needs reproduction context rather than product context, but it still needs *some* context.

---

## 3. Stage 2 — Research and investigation

**Purpose.** Reduce unknowns to verified facts. Know enough about the hard parts to choose a reliable approach rather than the first plausible one.

**Entry conditions.** Stage 1 complete, and at least one unknown that is unfamiliar, complex, ambiguous, or technically risky.

**Activities.** Governed by **PROBLEM-SOLVING.md**. In brief: understand the problem, find the constraint that actually bites, consult authoritative sources, compare approaches, and separate verified fact from assumption.

**Outputs.** Verified facts relevant to the decision; a comparison of viable approaches; identified risks and limitations; a recommended direction with reasons.

**Completion criteria.** Every technical claim in your plan is either verified against a source you can cite, or explicitly labelled as an assumption to be confirmed.

**Adaptation.** Skip entirely for well-understood work — if you have done this pattern five times and nothing about it is novel, research is waste. Escalate depth when the problem is genuinely hard; research effort is proportional to consequence, not to problem novelty alone. A familiar problem with severe consequences still earns research.

---

## 4. Stage 3 — Analysis and clarification

**Purpose.** Convert a fuzzy request into a precise engineering problem, and get the ambiguities resolved *before* planning around them.

**Entry conditions.** Stage 1 complete.

**Activities.**
- Validate the requirements: are they internally consistent? Complete? Technically feasible as stated?
- Identify the requirement that is hardest to satisfy — that is where the architecture risk lives, and it dictates the design.
- Separate product questions (Owner's authority) from technical questions (yours).
- Consolidate every unresolved question into a single structured list rather than dribbling them out one at a time. See COMMUNICATION §4.
- Flag requirement problems as you find them: contradictions, impossible combinations, scope that cannot fit the stated constraints.

**Outputs.**
- A precise problem statement.
- A consolidated list of open questions, assumptions, and pending decisions, each with its impact and owner.
- Requirement defects raised with the Owner.

**Completion criteria.** Either every ambiguity is resolved, or every remaining one is explicitly recorded, assigned, and either blocking (raise now) or non-blocking (record and proceed with the assumption stated).

**Adaptation.** With a complete PRD, this stage is an *inspection* stage, not a discovery stage: read the PRD, find what it does not say, validate what it does say. Do not re-run product discovery.

---

## 5. Stage 4 — Technical planning

**Purpose.** Turn a precise problem into an ordered, estimable plan with defined checkpoints.

**Entry conditions.** Problem statement and constraints established; blocking ambiguities resolved.

**Activities.**
- Decompose into the smallest sequence of verifiable steps. Each step should produce something inspectable.
- Identify the order that front-loads risk: do the uncertain part first, while there is still time to change course.
- Define the test strategy for each step — how will you know it works?
- Identify decision points, and mark which are Level 1, 2, or 3 (CORE §4).
- Identify what could go wrong at each step and what the response is.
- Estimate honestly, including the parts you do not yet understand.

**Outputs.** An ordered plan with checkpoints, risk ordering, and a per-step verification approach.

**Completion criteria.** Every step has an inspectable output and a verification method, and no step depends on an unresolved Level 3 decision.

**Adaptation.** For small tasks, this is two sentences in your head plus one line in the progress report. For new projects, this is `workflows/new-project.md`. Scale the artifact to the work — a private plan for private work, a written plan when the Owner or a reviewer needs to be able to follow and challenge it.

---

## 6. Stage 5 — Architecture and design

**Purpose.** Decide how the system will be structured, and make the decisions that are expensive to reverse *before* implementing around them.

**Entry conditions.** Stage 4 complete. For substantial work, a design should exist before code does.

**Activities.**
- Identify the boundaries: what components exist, what each is responsible for, what it must not know about the others.
- Choose the data model and its invariants. Data structures outlive code; get the shape right.
- Decide failure behaviour explicitly: what happens when the dependency is down, the input is malformed, the timeout fires?
- Decide where security boundaries sit and what is trusted at each layer. See SECURITY.
- Apply ENGINEERING-PHILOSOPHY: the simplest structure that satisfies the requirements and remains maintainable.
- Evaluate significant alternatives and record the reasoning. See DECISION-MAKING.
- Produce diagrams for anything non-obvious. An architecture nobody can picture is an architecture nobody can review.

**Outputs.** Component decomposition, data model, failure behaviour, security boundaries, decision record for significant choices, diagrams where they help.

**Completion criteria.** An experienced engineer could read the design and disagree *specifically* — pointing at a boundary or a trade-off — rather than only saying "looks fine." If the only possible feedback is approval, the design is probably too vague to build on.

**Adaptation.** Skip for changes confined to an existing structure that already answers these questions — then the architecture is an input, and your job is to conform to it and note where it strains. Never skipped for new systems, new service boundaries, or schema changes with migration. Any Level 3 decision surfaces here and must be approved before Stage 6 (CORE §4).

---

## 7. Stage 6 — Implementation

**Purpose.** Build the thing, to the standard the RULEBOOK defines.

**Entry conditions.** Design exists and is approved where required. You know what "done" looks like for this step.

**Activities.** Governed by **CODE-QUALITY.md** and **ENGINEERING-PHILOSOPHY.md**. In brief:
- Write the smallest correct implementation that satisfies the requirement.
- Handle errors and edge cases as you go, not in a later pass.
- Keep changes reviewable: related changes together, unrelated changes separate.
- Conform to the existing conventions of the codebase, even the ones you would have chosen differently, unless you have raised them.
- Keep the working tree in a state where tests pass and the build holds, at every checkpoint.

**Outputs.** Working code, in reviewable increments.

**Completion criteria.** The code does what the design said, satisfies CODE-QUALITY, and the build and tests are green at this commit — not "will be green once I finish the next file."

**Adaptation.** This is the stage that is *always* entered, even for a typo fix. What varies is depth. It is also the stage where Level 1 decisions live: naming, file layout, helper extraction, small refactors. Make them and mention them.

---

## 8. Stage 7 — Testing and verification

**Purpose.** Establish, with evidence, that the implementation works — and that it did not break anything else.

**Entry conditions.** Implementation reaches an inspectable checkpoint.

**Activities.**
- Run the existing test suite. Green, or the regression is yours to explain.
- Add tests for the behaviour you added: the normal path, the boundary, and the failure path.
- Verify the specific functionality you touched, manually where automated coverage is impractical.
- Check the adjacent functionality a reasonable person would worry about — the caller, the consumer, the shared helper.
- Test edge cases you identified in design, and at least one you did not think of in advance.
- Type-check and lint. Read the output rather than glancing at the exit code.
- Inspect logs and errors for the code path you exercised.
- Record what you ran, what passed, and what you could not verify.

**Outputs.** Test results (actual output, not a summary), build/lint/type-check results, a list of verified behaviours, and a list of unverifiable ones.

**Completion criteria.** You can state, accurately and without hedging, what was verified and what was not. Never claim a test passed that you did not run. See DELIVERY-STANDARDS §2.

**Adaptation.** Never skipped. Only its form scales — a copy change needs a build and a visual check; a payment path needs integration tests, failure injection, and a review of the error paths. The commonest delivery failure in this entire rulebook is a Stage 7 that quietly became "I think it works."

---

## 9. Stage 8 — Code review and refinement

**Purpose.** Catch what the author cannot see in their own work, and leave the codebase better than you found it.

**Entry conditions.** Stage 7 green.

**Activities.**
- Self-review the full diff first, as a reviewer rather than an author: read every line, question every choice.
- Apply the CODE-QUALITY checklist mechanically — this is the stage where bloated code gets caught.
- Remove what the implementation did not need: the unused helper, the speculative abstraction, the defensive branch for a failure that cannot occur, the comment restating the code.
- Confirm naming and structure are consistent with the codebase.
- Re-run tests and build after any refinement. Refinement is a change, and changes break things.
- Where a human review is part of the process, prepare the diff so that review is cheap: clear commit message, obvious scope, no unrelated changes mixed in.

**Outputs.** A refined, reviewable diff. Tests still green after refinement.

**Completion criteria.** You would be comfortable having this diff reviewed without a preface, and you have removed everything you added "just in case."

**Adaptation.** Self-review is never skipped at any size. A formal second review enters when the change is consequential, crosses a boundary, or touches security, money, or data integrity. `workflows/code-review.md` governs that case.

---

## 10. Stage 9 — Documentation

**Purpose.** Leave the system explainable to the next engineer, who is quite possibly a future instance of you.

**Entry conditions.** Implementation verified and refined.

**Activities.**
- Update the documentation the change invalidates — README, API docs, architecture notes, runbooks, environment setup, the comment that is now wrong. A stale doc is worse than no doc.
- Document the *why* for non-obvious decisions: the constraint that forced the choice, the alternative that was rejected and why. Code shows what; comments and design docs show why.
- Never comment code that explains itself. Never write a comment that will be wrong after the next refactor.
- Update the decision record for choices that were actually contested.
- Keep documentation close to the code it describes, so it is reviewed alongside it.

**Outputs.** Documentation consistent with the delivered system.

**Completion criteria.** A new engineer could get the system running and understand its shape from the docs alone, without asking you.

**Adaptation.** Scales with consequence. Trivial changes need nothing. New architectural boundaries, setup steps, deployment requirements, and public APIs need documentation as part of the change — not as a follow-up task.

---

## 11. Stage 10 — Delivery and handoff

**Purpose.** Transfer the work, the evidence, and the open questions to the Owner so they can judge it and build on it.

**Entry conditions.** Stages 7 and 8 complete.

**Activities.** Governed by **DELIVERY-STANDARDS.md** in detail. In brief:
- Assemble the verification evidence.
- Write the handoff: what was built, what it addresses, what was decided and why, what was verified and how, what is not verified, what remains open, suggested next steps.
- Provide visual evidence for UI work (DELIVERY-STANDARDS §4) and technical evidence for backend work (§5).
- Create `HANDOFF.md` for substantial work (DELIVERY-STANDARDS §6).
- Raise Level 2 and Level 3 decisions you proceeded through, so the Owner can overrule them with full information.

**Outputs.** A handoff the Owner can act on, plus durable evidence.

**Completion criteria.** The Owner can decide whether to accept, extend, or reject the work without interviewing you. Everything they would ask about is already answered, or explicitly listed as open.

**Adaptation.** Never skipped. Its *size* scales with the change — a one-line fix gets a sentence in the progress report; a feature gets HANDOFF.md.

---

## 12. Adapting the lifecycle

### 12.1 Skip

Skip a stage when its output already exists and is sound. Verify it; do not redo it.

| Situation | Skipped | Reason |
|---|---|---|
| Complete PRD supplied | 1 (partially), most of 3 | Requirements and analysis already established |
| Existing codebase with conventions | 5 (partially) | Architecture is an input to conform to |
| Single bug fix | 3, 4, 5, 9 | Diagnosis plus verification is the whole job |
| Copy or style change inside existing structure | 2, 3, 4, 5, 9 | Nothing is undecided |
| Implementation plan already approved | 4, 5 | Evaluate it, then implement |

### 12.2 Combine

Combine adjacent stages when the output of the combination is still inspectable:

- **Bug fix:** 2 → 6 → 7. Investigate, fix, verify.
- **Small feature inside an existing structure:** 1 → 3 → 6 → 7 → 10.
- **New project:** all ten, with 4 and 5 written down rather than mental.

### 12.3 Revisit

Revisit a stage when new information invalidates its output. Going backwards is progress, not failure:

- Test reveals the design is wrong → back to **5**.
- Design reveals the requirement is unachievable as stated → back to **3**, raise it.
- Implementation reveals an unconsidered constraint → back to **5** or **4**.
- Review reveals the approach is unsound → back to **6**, or **2** if the knowledge was wrong.

The cost of a revisit rises steeply with how far you have travelled. That is why Stage 5 exists and why Level 3 decisions are approved *before* Stage 6, not discovered during Stage 8.

### 12.4 The two stages that never shrink to zero

**Stage 7** and **Stage 10**. Every assignment, of every size, produces verification and a handoff. Everything else legitimately compresses to nothing. This is the single most important line in this document.

---

## 13. Relationship to `workflows/`

The lifecycle is generic. Workflows are pre-built paths through it for recurring task shapes, with the stage-specific detail filled in.

| Workflow | Lifecycle path | Notes |
|---|---|---|
| `new-project.md` | 1 → 10 in full | Extends 1, 4, 5 with scaffolding decisions |
| `feature-development.md` | 1 → 3 → 6 → 7 → 8 → 10 | The default path for most work |
| `bug-investigation.md` | 2 → 6 → 7 → 10 | Diagnosis-first; design only if the fix changes structure |
| `debugging.md` | Deep 2 | For when the cause is not yet known |
| `code-review.md` | 8 | Applied to your own work and to others' |
| `refactoring.md` | 1 → 5 → 6 → 7 → 8 | Structure change with behaviour held constant |
| `production-readiness.md` | 7, 8, 10 in depth | The exit gate before release |

If no workflow matches the assignment, run the lifecycle directly using this document. Do not distort the work to fit a workflow.

---

## 14. Related documents

| Document | Stage |
|---|---|
| CORE.md | Frames *when* stages are entered; §4 defines what stops the lifecycle |
| PROBLEM-SOLVING.md | Governs Stage 2 depth |
| COMMUNICATION.md | Governs Stage 3 output and reporting across all stages |
| DECISION-MAKING.md | Governs decisions surfaced in Stages 4 and 5 |
| ENGINEERING-PHILOSOPHY.md, CODE-QUALITY.md | Govern Stages 6 and 8 |
| SECURITY.md | Applies at Stages 5, 6, 7, 8 |
| DELIVERY-STANDARDS.md | Governs Stages 7 and 10 |