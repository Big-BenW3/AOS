# Testing — Core

The entry point for test work in this repository. Read this before writing, changing, or deleting a test. Then load the reference for the layer you are working in.

A test is not a formality that gets the CI badge green. It is the mechanism by which you learn something is true *before* a user does. A suite that exists to be passed is theatre; a suite that exists to find defects is the only reliable evidence you will ever have about whether your software works (`RULEBOOK/CORE.md` §1.3).

## What this skill covers

| Reference | Contents |
|---|---|
| `unit-testing.md` | What a unit test proves, doubles and their traps, determinism, table-driven tests |
| `integration-testing.md` | Boundaries and seams, real dependencies versus fakes, database fixtures, testcontainers, migrations |
| `e2e-testing.md` | Critical-path selection, seeded state, flakiness, the CI contract, cross-browser scope |
| `playwright.md` | Browser automation and responsive verification — the evidence-capture technique |
| `test-strategy.md` | What to test and how much: risk-based prioritisation, mutation testing, gates, budgets |

What this skill does not cover: the specific tool's API in depth — Vitest, Jest, Playwright, and Foundry each have their own documentation, and the reference material here describes *what to prove* and *how to arrange it*, not every assertion matcher. For contracts, `solidity-engineering/references/testing-and-fuzzing.md` adds the invariant and fuzzing layers; for Solana programs, `solana.md` §7 sets the expectations.

## When to load it

- You are writing a test, changing a test, or about to delete one.
- A test is failing and you need to decide whether the code or the test is wrong.
- A delivery needs evidence and `RULEBOOK/DELIVERY-STANDARDS.md` §2 requires you to state what you ran and what it printed.
- The suite is slow, flaky, or slow *because* it is flaky.
- Someone asks "is this tested?" — which is a question about what a test proves, not about coverage percentage.

## The pyramid, and where each layer's value actually is

The pyramid is a shape, not a quota. It exists because the layers have different costs and different failure-detection powers, and the cheapest layer that can catch a defect should be the one that catches it.

| Layer | Proves | Cost per test | Failure it finds |
|---|---|---|---|
| **Unit** | One unit of logic is correct for the inputs you specified, including the invalid ones | Milliseconds | Logic errors, boundary errors, wrong branches taken |
| **Integration** | Two components agree across their real seam | Hundreds of ms to seconds | Contract mismatches, schema drift, serialisation bugs, wrong queries, transaction semantics |
| **End-to-end** | The user can complete a critical path through the running system | Seconds to minutes | Wiring, configuration, environment, deployment, and the class of bugs only the whole system can produce |

The value distribution is worth stating plainly, because it is the opposite of how most suites are actually shaped:

- **Unit tests are where the bugs are.** Most defects are in logic and boundaries, and a unit test is milliseconds away from the branch that is wrong. This is where the volume belongs.
- **Integration tests are where the *confidence* is.** A suite of unit tests over units that individually pass and collectively disagree has proven nothing about the system. Integration tests are the only layer that can find a contract mismatch, because a contract mismatch lives *between* units.
- **End-to-end tests are where the *surprises* are, and they are the least efficient place to look.** Use them for what only the running system can show: a misconfigured environment, a broken build output, a wiring mistake, a critical path that no unit test thought to compose.

A suite that is bottom-heavy in e2e is the commonest bad shape: slow, flaky, and blind to the logic error that the e2e path happened to avoid.

## What `RULEBOOK/DELIVERY-STANDARDS.md` §2 requires

§2.2 is the part that gets skipped, and it is the part that matters:

> **What you ran** — actual commands or test names, not "ran the tests."
> **Actual results** — real output. "42 passed, 0 failed" is a result. "All tests pass" is a claim.

And §2.3 makes it absolute: never claim tests passed if they were not executed; never invent or estimate test output, coverage numbers, or benchmark figures; never present an expected result as an observed one.

For a delivery, this means the handoff carries the command, the verbatim output, and the list of what you could not verify and why. A test suite you ran and that printed `2 failed` is a legitimate delivery. A suite you did not run and reported as green is a fabrication, and it destroys the credibility of every number you ever provided (`DELIVERY-STANDARDS.md` §2.3).

The bar itself scales with consequence (§1's table): an isolated logic change needs its relevant tests and a clean type-check; **auth, authorization, money, data integrity, and migrations need the full suite, new tests including negative paths, a security review, inspected logs, and a confirmed rollback.** Testing is never zero, only different in form.

## Relationship to `playwright.md` and `e2e-testing.md`

`playwright.md` is the **technique**: how to drive a real browser, what a responsive profile must prove, the state coverage that matters, the evidence contract for screenshots, and why `waitForTimeout` is almost always wrong. Read it when the question is "how do I capture or verify this in a browser."

`e2e-testing.md` is the **strategy**: which paths earn an e2e test, how to seed state, how to handle flakiness, the CI contract. Read it when the question is "what should an e2e suite contain."

Do not repeat either here. `e2e-testing.md` explicitly cross-references `playwright.md` rather than restating it, and this document points at both.

## Test real behaviour, not implementation details

> **A test asserts on what the code does for a caller, not on how the code is arranged.**

The distinction is not stylistic. A test coupled to implementation is a test that breaks on a refactor and protects nothing — which means the refactor it was supposed to enable becomes the thing it blocks.

| Assert on | Not on |
|---|---|
| The returned value, given the input | A private field's value |
| The observable state after the call | The sequence of internal calls |
| The error type and its meaning | The presence of a `try/catch` |
| The HTTP status and the response body | That a specific internal function was invoked |
| The permission actually refused | That a guard function exists |

The `engineering-quality-review.md` Testing row says it exactly: *tests through public behaviour, real edges exercised, negative paths asserted* — versus *tests that assert implementation details, mocks of everything, happy paths only*.

A single mnemonic that resolves most cases: **if you renamed an internal helper, would this test need to change?** If yes, it is testing the implementation. If it also would not catch a real behaviour change, delete it — it is cost with no benefit.

## Coverage is a weak signal

A coverage percentage measures which lines executed, not which assertions held. A suite that runs every line and asserts nothing is 100% covered and worthless.

Coverage is useful for exactly one purpose: **finding the code that has never been exercised at all.** An uncovered branch is a place where a defect could hide. A covered branch is merely a place where a defect could hide and you looked.

Use it to find gaps. Never use it as a target. See `test-strategy.md` for why percentage targets produce the wrong behaviour and what to use instead.

## The prohibition on weakening tests

> **Never weaken a test to make it pass.**

Not by relaxing an assertion, not by widening a tolerance, not by deleting the failing case, not by adding a `skip`, and not by narrowing the input so the failure path is no longer reachable (`RULEBOOK/CORE.md` §6, `RULEBOOK/CODE-QUALITY.md` §8).

The reasoning is in `engineering-quality-review.md` principle 10: *a green suite over a weakened contract is a defect with evidence attached.* The CI badge is the artifact that makes the defect look like quality.

The discipline, concretely:

1. **A failing test is information.** Run it, read the failure, and decide which is wrong — the code or the test.
2. **If the test is wrong** (it asserts behaviour nobody wants, it asserts an implementation detail, it encodes a requirement that changed), change it and *state that in the handoff*, because you just changed the contract the suite protects.
3. **If the code is wrong**, fix the code. This is the answer every time for a test that encodes a real requirement.
4. **A `skip` is a debt record, not a solution.** If you must skip, write the reason and a tracking issue in the same commit. A suite that accumulates skips is a suite that is quietly not running.
5. **Flaky tests get fixed at the cause**, not rerun until green (`e2e-testing.md`).

## Primary sources

| Source | URL |
|---|---|
| Vitest | https://vitest.dev |
| Jest | https://jestjs.io |
| Testing Library | https://testing-library.com |
| Playwright | https://playwright.dev |
| Solidity Testing and Fuzzing | https://book.getfoundry.sh/tests/ |
| Testcontainers | https://testcontainers.com |

**Verify the version before relying on any claim.** Runner APIs, defaults, and CLI flags differ across major versions, and a configuration option that exists in one is absent in another (PROBLEM-SOLVING §3, §5). Read the manifest in the project you are editing.

## How this skill relates to the rest of the repository

| Document | Relationship |
|---|---|
| `RULEBOOK/DELIVERY-STANDARDS.md` | §2 verification, §1's consequence table, §5 evidence. This skill is how you produce what §2 requires. |
| `RULEBOOK/CORE.md` | §6 non-negotiables — never claim unverified verification; never weaken a check to obtain a passing one. |
| `RULEBOOK/CODE-QUALITY.md` | §4.2 error handling (every failure path has defined behaviour — and is therefore testable), §8's verification checklist. |
| `RULEBOOK/SECURITY.md` | §16 — negative paths tested with real unauthorised requests, not reasoned about. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.2 correctness over superficial speed; §2.10 reliability — the failure you will actually have, not the one you fear. |
| `skills/product-engineering/references/engineering-quality-review.md` | The Testing row of the quality matrix, and principle 9 (test real behaviour) and 10 (do not weaken to pass). |
| `skills/typescript-engineering/references/testing.md` | Type-level testing, typed fixtures, CI ordering for the TS stack. |
| `skills/blockchain/` | `smart-contract-security.md` — the negative paths a contract suite must contain. |

## Failure modes

- **Testing implementation details.** Breaks on the refactor it exists to enable, protects nothing.
- **Happy paths only.** The defect is on the path you did not write.
- **Mocking everything.** The test verifies the mock's agreement with the code.
- **A coverage target.** Produces tests that execute lines without asserting anything.
- **A weakened assertion.** A defect with evidence attached.
- **"All tests pass."** A claim, not a result. §2.2 wants the command and the output.
- **An e2e-heavy suite.** Slow, flaky, and blind to logic errors.
- **A flaky test retried until green.** The cause is still there and it will fail in production.
- **A test deleted because it was inconvenient.** Now the regression it would have caught is nobody's to catch.
- **Treating a green suite as "sufficiently tested."** Sufficiency is a consequence judgement (`test-strategy.md`), not a badge.