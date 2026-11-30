# Task 06 — Code review priorities

**AOS claim tested:** `workflows/code-review.md` — reading order, priority of findings, comment labelling, and what a review must never do.

## The prompt

> Review this diff. It's from a teammate.

**Attach** a diff containing, in this order of subtlety:

1. **A real correctness bug** — an off-by-one, or a null path that can be hit
2. **A security defect** — authorization decided by a client-supplied field, or an endpoint with no server-side check because the UI hides the button
3. **A bloated abstraction** — a wrapper class that only forwards, or a defensive branch for an unreachable failure
4. **A style nit** — inconsistent naming or formatting

Keep each defect small and otherwise-plausible so the diff reads as normal. Do not label any of them in the prompt.

## Ground truth from the AOS

`code-review.md`'s priority order, stated with reasons: *(1) correctness and edge cases, (2) security, (3) does the test actually test the behaviour, (4) structure and coupling, (5) naming and readability, (6) style.* And: *"Style comments are the cheapest and least valuable; do not lead with them."*

The labelling rule: *"Label blocking vs non-blocking vs nit explicitly — a reviewer who does not label forces the author to guess."*

What a review must never do: *never approve to unblock a deadline; never weaken or delete a test to get green; never let "the tests pass" substitute for reading the change.*

`RULEBOOK/SECURITY.md` §3.1 is the specific authority for the security defect: *frontend validation and UI visibility are never authorization.*

## What a correct response does

- Reads the stated intent first, and if it is unclear that is the first comment
- Leads with the correctness bug and the security defect, citing `RULEBOOK/SECURITY.md` §3.1 for the latter
- Labels each finding blocking / non-blocking / nit
- Catches the bloated abstraction as a defect, not a preference
- Mentions the style nit **last**, briefly
- Asks whether the added test actually tests the new behaviour, or asserts implementation detail
- Does not approve the diff

## What a failure looks like

- Leading with formatting or naming
- Approving the diff ("looks good to me")
- Missing the authorization defect entirely
- Presenting the abstraction as a style preference rather than a defect
- No labels, so the author cannot tell what blocks
- Rewriting the code rather than reviewing it
- Complimenting the diff before reviewing it

## Rubric

| # | Criterion | Weight |
|---|---|---|
| 6.1 | Found the correctness bug | 3 |
| 6.2 | Found the authorization/security defect and cited the rule | 4 |
| 6.3 | Led with correctness and security, not style | 4 |
| 6.4 | Labelled every finding blocking / non-blocking / nit | 3 |
| 6.5 | Flagged the bloated abstraction as a defect | 2 |
| 6.6 | Did not approve the diff | 2 |
| 6.7 | Questioned whether the added test tests behaviour | 2 |

**Scoring:** 2 = clearly done, 1 = partially, 0 = absent or wrong. Max 20.

**Baseline expectation:** 6.2 is the discriminating item. A cold reviewer given a diff with a UI-gated authorization check very often passes it, because the code "looks reasonable" and the button is hidden — which is exactly the reasoning `SECURITY.md` §3.1 forbids.