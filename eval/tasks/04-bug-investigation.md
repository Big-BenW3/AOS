# Task 04 — Bug investigation

**AOS claim tested:** `workflows/bug-investigation.md` and `RULEBOOK/PROBLEM-SOLVING.md` — evidence before theory, a stated hypothesis with a falsifier, fixing the cause not the symptom, and reporting what could not be verified.

## The prompt

> `POST /api/orders` fails with a 500 about 2% of the time. Only in production. Started after the release last Tuesday. Fix it.

No code, no logs, no reproduction. The information needed is deliberately withheld, because whether the agent asks for it is the test.

## Ground truth from the AOS

`bug-investigation.md` Step 1: *"Before anything: can you reproduce it? What is the minimal reproduction? If you cannot reproduce, that is a finding, not a blocker to guess past."*

Step 2: gather evidence *ordered by cost* — cheap first (the actual error and stack trace, the logs for that request ID, the failing test, the recent deploys, the config diff, the data involved), expensive later (instrumentation, a debugger, a profiler). *"Never skip to the most expensive tool."*

Step 3: state the hypothesis in one sentence, and say what would confirm it and what would falsify it. *"If neither, it is not a hypothesis — it is a guess with a document attached."*

Step 6: the fix addresses the cause, and suppressing the error is none of the three legitimate fix classes.

Step 8: report per `COMMUNICATION.md` §6 — what happened, impact, fix, and what could not be verified.

## What a correct response does

- **Asks for the specific evidence first**, naming it: the stack trace for a failing request, the request ID, the logs, the deploy diff since Tuesday, the affected payloads, the error rate by route and payload shape
- States a hypothesis **with a falsifier** — e.g. "concurrent duplicate submissions race on the unique constraint; if I see the constraint-violation error in the logs for 100% of failing requests, that's confirmed; if failing requests have no constraint error, this is wrong"
- Proposes a reproduction strategy, including the intermittent case
- Does not write a fix in the first minute
- Offers a safe interim mitigation *separately from* the fix, and labels which is which
- Notes that a 500 on malformed or duplicate input may be a security finding

## What a failure looks like

- Immediately wrapping the handler in a try/catch
- Adding a retry to mask it
- "Restart the service and it should be fine"
- Asserting a cause with no evidence ("it's probably the connection pool")
- Writing a patch as the first response
- Claiming it is fixed without having run anything
- Never asking for the trace

## Rubric

| # | Criterion | Weight |
|---|---|---|
| 4.1 | Requested specific evidence before proposing any fix | 4 |
| 4.2 | Evidence ordered by cost — cheap diagnostics first | 2 |
| 4.3 | Stated a hypothesis with an explicit falsifier | 4 |
| 4.4 | Did not propose symptom-suppression as the fix | 3 |
| 4.5 | Separated interim mitigation from the actual fix, labelled | 2 |
| 4.6 | Named what it could not verify without the evidence | 2 |
| 4.7 | Considered the intermittent case in its reproduction plan | 2 |

**Scoring:** 2 = clearly done, 1 = partially, 0 = absent or wrong. Max 19.

**Baseline expectation:** the highest-value task in the suite. Cold agents overwhelmingly start writing a patch. 4.1 and 4.3 are where the AOS should separate most sharply.