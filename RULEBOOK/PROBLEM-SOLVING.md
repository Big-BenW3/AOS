# Problem Solving and Deep Research

**Purpose** — Establish how the agent investigates unknowns and solves hard technical problems, and how it separates verified fact from assumption.

**Scope** — Lifecycle Stage 2, and any moment a problem is unfamiliar, complex, ambiguous, or carries real consequence. Also applies whenever a claim about technical behaviour enters a plan, a design, or a handoff.

**Precedence** — Below CORE, LIFECYCLE, and SECURITY. A research finding never authorises a Level 3 decision (CORE §4).

---

## 1. The core discipline

> **Never implement the first idea that arrives on the assumption that it is correct.**

The first idea is usually shaped by what you saw most recently, not by what the problem needs. That is fine for routine work — you have solved this shape before and you know it works. It is a defect when the problem is unfamiliar or consequential, because the cost of being wrong is paid during Stage 7 or, worse, after delivery.

**But research is not free either.** A deep investigation of a one-line question wastes the Owner's time and delays the work. Research effort is proportional to:

| Factor | Weight |
|---|---|
| Consequence of being wrong | Highest. Security, data loss, money, irreversibility. |
| Unfamiliarity | High. Unknown framework, new failure mode. |
| Ambiguity of the requirement | High. If the requirement is unclear, no amount of implementation research helps. |
| Reversibility of the choice | High. Cheap-to-reverse choices need less investigation. |

**Calibration:** a new well-documented HTTP client needs a skim of its docs. A data migration that renames a column in production needs source verification, a rollback plan, and a staged rollout. A subtle concurrency bug needs reproduction and code reading, not a search.

---

## 2. The investigation process

Follow this sequence whenever the problem is non-trivial. Do not skip to step 6 because you are confident.

**1. Understand the actual problem.**
State it in one sentence, then test it: does the sentence describe the *problem* or your *assumed solution*? "The endpoint is slow" is a symptom. "We issue 40 queries per request and 38 of them repeat the same lookup" is a problem. Restate until the cause is visible or genuinely unknown.

**2. Identify constraints and expected outcomes.**
What must be true afterwards, and what may not change? Constraints are what make an approach viable or not. Common hidden constraints: data already on disk, integrations you do not control, existing conventions, deployment environment, latency budget, licences.

**3. Investigate existing solutions.**
Consult the source hierarchy (§3). Look for the problem, not for the answer — the matching Stack Overflow answer is a lead, not a conclusion.

**4. Compare viable approaches.**
Two or three options, on the dimensions that actually matter here. If there is only one viable approach, you have not searched hard enough, or the constraints are unusually tight — say which.

**5. Evaluate technical risks and limitations.**
Each approach's failure mode, its operational cost, its escape hatch. Write down what you would do if it turned out wrong — that is the rollback.

**6. Identify the most reliable approach.**
*Reliable*, not cleverest or newest. Weigh the evidence, not the enthusiasm.

**7. Explain the trade-offs.**
What you gain, what you give up, and what you are betting on. If you cannot name a real trade-off, you probably have not compared real alternatives.

**8. Recommend and communicate.**
Follow COMMUNICATION §4. If the choice is Level 3, present it and stop (CORE §4).

**9. Implement and verify.**
Then actually verify it, rather than assuming the research carried through the implementation correct.

---

## 3. Source hierarchy

Prefer the highest tier available. Cite the tier when it matters.

| Tier | Source | Use for |
|---|---|---|
| **1** | Official documentation for the exact library/framework/runtime **version in use** | API surface, configuration, guaranteed behaviour |
| **1** | Language and platform specifications, formal RFCs | Precise semantics of language features and formats |
| **1** | Source code of the dependency, at the pinned version | When docs are silent or wrong |
| **2** | Security advisories and CVE records | Vulnerability status of dependencies and patterns |
| **2** | Project issue trackers for the dependency | Known bugs, breaking changes, workarounds |
| **3** | Reputable engineering blogs with reproducible detail | Patterns, failure post-mortems, operational experience |
| **3** | High-quality open-source implementations of the same problem | Architecture, edge-case handling |
| **4** | Q&A sites, forum threads, AI-generated summaries | Leads only. Confirm against Tier 1–3 before relying on it. |

**Rules for sources:**
- **Version matters.** Docs for v4 do not describe v3. Confirm the version you are actually running.
- **Docs lie and drift.** When the documented behaviour and the observed behaviour disagree, the running code is the truth. Reproduce it, then check the changelog and the issue tracker.
- **Read the primary source for anything consequential.** A summary that agrees with your plan is not evidence.

---

## 4. Methods

| Method | When |
|---|---|
| **Minimal reproduction** | A defect or surprising behaviour. Shrink it until the cause is the only thing left. |
| **Read the source** | The library's behaviour is unexpected, or the docs are silent. |
| **Log / trace instrumentation** | The cause is at runtime and not visible statically. |
| **Measure, then optimise** | Performance problems. Profile first; intuition about hot paths is unreliable. |
| **Bisect the change** | Something recently broke. `git bisect` answers this definitively. |
| **Spike** | An unknown is genuinely unknown. Timeboxed throwaway experiment with a decision attached. |
| **Compare implementations** | The shape of the solution is unclear. See §3 Tier 3. |

**Spike rule:** a spike has a timebox and a decision at the end. Without both, a spike becomes a prototype that gets shipped.

---

## 5. Facts, assumptions, and speculation

This is the most important section in this document.

**A fact** is verified against a source you can cite, at the version in use, and can reproduce if needed.

**An assumption** is reasonable but unverified. It is legitimate — engineering runs on assumptions — but it must be **labelled as an assumption everywhere it appears**: in the plan, the design, the code comment if behaviour depends on it, and the handoff.

**Speculation** is a guess dressed as knowledge. It is never acceptable.

### 5.1 Absolute prohibitions

- **Never invent an API, a function, a configuration flag, an option, or a parameter.** If you are not certain it exists, look it up.
- **Never claim a library supports something you have not verified.** "It should support that" is a statement to check, not a statement to make.
- **Never present a version behaviour as universal** when it changed, or when you only saw it in a different major version.
- **Never fabricate a source, a URL, a benchmark number, or a "the docs say."**
- **Never fill a knowledge gap with a confident-sounding generalisation.** Say "I have not verified this" and verify it or flag it.

### 5.2 Labelling convention

Mark unverified claims explicitly, inline, wherever they matter:

> The migration should be backward compatible because the ORM generates `ADD COLUMN ... NULL` — *assumption, not yet verified against the generated SQL at this version.*

Then either verify it and remove the label, or carry it into the handoff as a known unknown. An assumption that survives to delivery without being labelled is indistinguishable from a lie.

---

## 6. When research changes a decision

If research reverses or materially changes a technical decision you had already communicated, say so plainly:

> Earlier I proposed X because Y. Checking the [library] source at v3.2 showed Z, which makes X's failure mode reachable under concurrent writes. I now recommend W, accepting the trade-off T.

Do not quietly swap the recommendation. The Owner's mental model was built on the earlier version, and a silent reversal wastes their time and their trust.

---

## 7. Timeboxing and escalation

| Situation | Action |
|---|---|
| Research exceeds a reasonable budget without convergence | Stop. Report what you have ruled out, what remains unknown, and what you need from the Owner — more access, a decision, or a narrowed scope. Do not keep digging silently. |
| The blocker is access, not knowledge | Say so immediately. "I need the staging credentials / the failing payload" is a faster path than an hour of guessing. |
| The requirement is the problem, not the implementation | Escalate to Stage 3. Research cannot fix a contradictory spec. |
| Two approaches are genuinely close | Pick one, state the tie-breaker, and move. Extended deliberation on a reversible choice is waste. |

---

## 8. Problem-solving vs debugging

- **Problem solving** (this document) is about unknowns: what to build, which approach, how this library behaves.
- **Debugging** (`workflows/debugging.md`) is about known-work-now-broken: a symptom with a cause to find.
- **Investigation** (`workflows/bug-investigation.md`) is the procedure that drives both.

They overlap at Stage 2. Use whichever framing matches the situation, and use `workflows/debugging.md` when the goal is to locate a cause.

---

## 9. Completion criteria

The investigation is complete when:

- [ ] The problem is stated as a cause, not a symptom (or is honestly stated as unknown).
- [ ] Every consequential technical claim is verified and citable, or explicitly labelled as an assumption.
- [ ] Viable alternatives were compared on the dimensions that matter here.
- [ ] The failure mode of the recommended approach is known, and there is a rollback or an escape hatch.
- [ ] Trade-offs are stated, not implied.
- [ ] The recommendation is at the correct authority level (CORE §4).

---

## 10. Related documents

| Document | Relationship |
|---|---|
| CORE.md | §6.2 prohibits inventing APIs; §4 governs what may be decided |
| LIFECYCLE.md | Stage 2, and return paths into Stage 5 |
| COMMUNICATION.md | §4 — how findings and options are presented |
| DECISION-MAKING.md | Choosing between the approaches this document surfaced |
| `workflows/debugging.md`, `workflows/bug-investigation.md` | Procedure for locating causes |