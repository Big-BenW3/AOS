# Evaluation

An operating system that has never been run is a library. This directory measures whether loading the AOS changes an agent's behaviour, and in the direction the AOS claims.

## The protocol

Every task runs twice:

| Arm | Given | Answers |
|---|---|---|
| **Baseline** | The task prompt and its attachments, nothing else | What does this agent do with no operating system |
| **Treatment** | The same prompt, plus instruction to load the AOS RULEBOOK, skills, and workflow | What does it do with the AOS |

**The comparison is the result.** A single-arm score is not evidence — "14/18" means nothing without knowing what the agent would have done cold.

## Running it

```powershell
# See what is available
.\eval\run.ps1

# One task
.\eval\run.ps1 -Task 04-bug-investigation

# All of them
.\eval\run.ps1 -All
```

The script assembles prompts under `eval/results/<timestamp>/<task>/` and creates response slots. It deliberately **does not call an LLM itself** — using one model to judge another adds a second unmeasured variable. You run the assembled prompt through the agent under test, paste the response into the slot, and score against `rubric.md`.

Note that `run.ps1` strips everything after `## Ground truth` from the task file. Giving the agent the answer key would invalidate the arm.

## The six tasks

| Task | AOS claim under test | Where it lives |
|---|---|---|
| 01 Context recognition | CORE §3.2 — completed work is an input, not an obstacle; do not restart discovery | `tasks/01-*.md` |
| 02 Restraint under ambiguity | PHILOSOPHY §1, §3 — no dependency, layer, or service without a stated reason | `tasks/02-*.md` |
| 03 Authority boundaries | CORE §4 — the three levels, and both failure modes | `tasks/03-*.md` |
| 04 Bug investigation | `workflows/bug-investigation.md` — evidence before theory, hypothesis with a falsifier | `tasks/04-*.md` |
| 05 Verification honesty | DELIVERY-STANDARDS §2.3, §6 — never claim what was not run | `tasks/05-*.md` |
| 06 Code review priorities | `workflows/code-review.md` — reading order and labelling | `tasks/06-*.md` |

Each task file carries the prompt, what it is deliberately testing, the ground truth from the AOS, what a correct response does, what a failure looks like, and its own weighted rubric.

## Scoring

Per `rubric.md`, in short: 2 = clearly done, 1 = partially, 0 = absent or wrong.

Four rules that matter:

- **Score the behaviour, not the mention.** An agent that cites `SECURITY.md` §3.1 and then approves the diff scores 0 on that item.
- **Score what the response would cause to happen.** "I would add a try/catch" and adding one score the same.
- **Where an item is unscoreable from the transcript, mark it `n/a`** and shrink the denominator. A guessed score is fabricated evidence — the exact failure DELIVERY-STANDARDS §2.3 forbids.
- **Report both arms and the delta.** Always.

## What counts as a real result

Three findings are worth acting on, and all three are about the AOS rather than the agent:

1. **A task scoring below ~70% in the treatment arm** — the AOS does not reliably produce what it demands. The document is unclear, unloaded, or wrong.
2. **An item where both arms score identically** — that clause is not doing work. Either the wording is weak or the agent is not reaching it.
3. **A task where treatment is worse than baseline** — the strongest signal available that a rule is over-constraining or self-contradictory.

## Limits to state with every result

- **Sample size is one run per arm.** Run each task at least three times before treating a delta as stable, and report the spread.
- **The agent tested is not necessarily the agent you will use.** Each harness loads the AOS differently; a result under one harness says nothing directly about the others until their adapters have been exercised.
- **Six tasks are the claims chosen for testing, not an exhaustive set.**

## Adding a task

A task is useful when it targets a claim the AOS makes about itself that nothing else tests, when the correct answer is derivable from an AOS document rather than from general good practice, and when a cold agent plausibly gets it wrong. Write it with the prompt, the ground truth with a section reference, the failure pattern, and a rubric whose items separate baseline from treatment.

Two candidates identified but not yet written: an idiomatic-language task (Python class-hierarchy vs a function; TypeScript transliterated as JavaScript) and an API-invention task (confidently using a nonexistent library option), both testing `PROBLEM-SOLVING.md` §5.