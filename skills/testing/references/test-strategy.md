# Test Strategy

Deciding **what to test and how much** is a judgement, not a percentage. This document is the framework for making it: rank by consequence, spend where the cost/benefit favours it, and stop when the remaining risk is acceptable — which is a different stopping point for a currency formatter and for a payment settlement path.

The layers are in `unit-testing.md`, `integration-testing.md`, `e2e-testing.md`, and `playwright.md`. This document decides how many of each, and when you are done.

## The pyramid's distribution, and why it is a guide

The shape — many unit tests, fewer integration tests, very few end-to-end tests — follows from cost and detection power, not from a quota.

| Layer | Share of the suite | Runs | Finds |
|---|---|---|---|
| Unit | The large majority | Every change, in parallel, milliseconds | Logic, boundaries, wrong branches |
| Integration | A meaningful minority | On merge, hundreds of ms to seconds each | Contract mismatches, schema drift, transaction semantics |
| End-to-end | A handful — single digits to low double digits for most applications | On merge and on demand, minutes each | Wiring, environment, deployment, whole-system surprises |

The proportions are a **guide, not a law**, and they bend for exactly one reason: **where the risk actually sits.** A pure computation library can be nearly all unit tests. A payments service needs a materially larger integration share, because its risk is at the seam with the payment provider and the ledger, not inside its functions. A thin client application over a well-tested API may have more e2e tests than integration tests, because the risk is in the wiring.

The shape bends; the *principle* does not. **Every defect should be caught by the cheapest layer that can catch it.** An e2e test catching a logic error means a unit test is missing. An integration test asserting a pure function means the layer is doing the wrong work.

## Risk-based prioritisation

Rank by consequence. The question is not "how likely is this to break?" but "what happens when it does?"

| Rank the failure | Consequence |
|---|---|
| Money moves, or a balance changes | Irreversible. Users lose funds; you may not be able to reverse it |
| Authorization or authentication | A stranger reads or controls someone else's data |
| Data integrity — writes, migrations, retention | Corrupted state that outlives the incident |
| A core user journey | The product's primary promise is unfulfillable |
| Secondary or cosmetic | Someone is annoyed; the system is not harmed |

Test the top of that list first, furthest, and with the most negative paths. Test the bottom if it is cheap. The bottom never justifies the top's attention, and a schedule that runs out of time should run out at the bottom.

`RULEBOOK/DELIVERY-STANDARDS.md` §1's table encodes exactly this ranking, and it is the authority:

> Auth, authorization, money, data integrity, migration → **full suite, new tests including negative paths, security review, logs inspected, rollback confirmed.**

That is not a guideline for those workloads; it is the minimum.

## The cost/benefit of a test

Before writing a test, run it through four questions:

1. **What defect would this catch?** If you cannot name one, you do not have a test — you have a ritual.
2. **Can a cheaper test catch it?** If a unit test can, write the unit test.
3. **What does this test cost to keep?** A test coupled to implementation breaks on every refactor; a slow test slows every run; a flaky test erodes trust in the whole suite.
4. **Will it be run?** A test that gets skipped does not exist.

The benefit side is not linear. The first test for a unit catches most of its defects. The fifth added case catches the boundary. The twentieth re-tests a path the first nineteen cover, and costs as much as any of them.

Write the test that catches the defect you can name, then stop and re-read the code. The next defect is usually in the code, not in the test plan.

## What deserves a test, and what does not

**Deserves a test:**

| Test this | Because |
|---|---|
| Every branch of a decision that affects a user-visible outcome | The untaken branch is where the defect is |
| Every boundary — zero, one, max, empty, off-by-one | Boundaries are where implementations break |
| Every failure path that has defined behaviour | A failure path with defined behaviour must be verified to have it |
| Every authorization decision, with the negative path | `SECURITY.md` §3.2, §16 — verify the denial, not just the grant |
| Every arithmetic operation on money or quantity | Rounding and overflow are the whole risk |
| Every serialisation at a boundary | Wire format is a contract |
| Every migration, forward and reverse | `DELIVERY-STANDARDS.md` §1 |
| Every state transition that must be impossible | An unreachable transition must be tested as unreachable |

**Does not deserve a test:**

| Not this | Why |
|---|---|
| Generated code, or a third-party library's internals | Their tests are theirs; your test is a maintenance liability |
| Trivial getters and pass-throughs | The test duplicates the code |
| Configuration constants | They are either right or the application does not start |
| Private methods | Test the public behaviour that composes them (`unit-testing.md`) |
| A framework's behaviour | Testing that React renders is testing React |
| Presentation of a presentational component | A browser adds cost and no information |
| Anything the type system already proves | `typescript-engineering/references/testing.md` on where type tests earn their keep |
| The same assertion a cheaper layer already makes | Paying a minute for a millisecond's answer |

The last two are the subtlest. A test that exists because writing it felt diligent is a test whose failure nobody will understand, and whose maintenance nobody budgeted.

## Test types by workload

| Workload | What must be tested | Shape |
|---|---|---|
| **Money** | Every arithmetic path, every rounding direction, overflow/underflow, currency and scale, idempotency, reversal, the invariant that a sum never exceeds the whole | Heavy unit, plus integration against the real payment or ledger boundary, plus an e2e path for the settlement flow |
| **Auth** | Every grant and every denial, per object; session lifecycle; expiry; revocation; rate limiting; every role | Integration-heavy with real persistence and a real session, plus e2e for the login flow itself |
| **Data integrity** | Constraints, migrations forward and reverse, unique paths, cascade behaviour, the count and the sum after each operation | Integration against a real schema; property tests where a general invariant exists |
| **Pure logic** | Boundaries, the invalid inputs, the invariant across a range | Unit tests, parameterised, plus a property test where a general property holds |
| **UI** | Behaviour, not markup; the states that break (empty, loading, error); responsive profiles; accessibility semantics | Component tests for interaction, e2e for the critical path, `playwright.md` for the responsive contract |

Money and auth share a property the others do not: **their failure is not detectable by the user in time.** A broken form is reported within minutes. A rounding error in a settlement path is discovered in a reconciliation, weeks later, after it has been summed across every transaction in the period.

## Mutation testing to find weak tests

Mutation testing answers the question coverage cannot: **would this test actually fail if the code were wrong?**

A mutation tool changes the source — an operator inverted, a constant shifted, a boundary widened, a return value changed — and re-runs the suite. If the suite passes, the mutant *survived*, and that means the tests did not detect the change. Surviving mutants are the map of your suite's blind spots.

```
# JS/TS (Stryker) — survivors point at the tests that are not really testing.
npx stryker run

# Rust
cargo mutants

# EVM-invariant suites and fuzzing serve the same role at the contract layer;
# see solidity-engineering/references/testing-and-fuzzing.md.
```

Rules:

- **A surviving mutant is a finding, not noise.** For each one, either strengthen a test or write a new one.
- **A high kill rate is not the goal; a low survivor rate on the code that matters is.** Mutations in a date-parsing helper matter less than mutations in the fee calculation.
- **Run it periodically, not on every commit.** It is expensive by nature, and its value is in the coverage of the review, not in the CI gate.

Mutation testing is the direct answer to "our coverage is 90%." Coverage counts lines executed; mutation counts changes detected. The gap between them is the part of your suite that is not testing anything.

## Coverage targets, and why percentages are the wrong target

Coverage measures execution, not assertion. `core.md` states it; here is why the number is the wrong target to aim at.

A target set at 80% produces exactly that: 80% of the lines executed. It does not produce a single assertion about a failure path, because a line that executes without asserting counts the same as a line that does not. Teams optimise for the number they are given, and the number is easy to hit with tests that prove nothing.

Worse, the last 20% of coverage is usually the least valuable code to cover — error branches for unreachable states, defensive branches, boilerplate — so the target actively directs effort away from the boundaries where defects live.

What to do instead:

- **Use coverage to find what is unexecuted at all**, which is a real and useful signal: an uncovered branch is a place where a defect could hide.
- **Use mutation survivors to find what is executed but not asserted**, which is the coverage metric's blind spot.
- **Set no percentage target.** Write the tests the risk ranking demands. If the resulting number would embarrass you, the ranking is wrong.

A specific number in a delivery is legitimate evidence, but only as an observation: "coverage is 74%, and the uncovered lines are the two defensive branches listed below." An invented or estimated coverage number is a `DELIVERY-STANDARDS.md` §2.3 violation, permanently.

## Flake budgets

Define what you will tolerate, measure against it, and treat an overrun as a defect to fix rather than noise to absorb.

- **Set a budget: zero is the target; a small finite number is the tolerance.** Name it (for example: no more than 1% of runs may contain a retry, and no more than 1 retry per test per run).
- **Track the flake rate per test, not per suite.** The suite's average hides the twelve tests that are each failing one run in twenty.
- **A flaky test is quarantined immediately, not left in the suite.** Quarantine means disabled, tagged, assigned, and tracked — the test is a defect report about a race in your code or in your test.
- **Fix at the cause.** `e2e-testing.md` lists the causes in frequency order; an arbitrary wait is the commonest and the wrongest.
- **If a flake is a real race in the product, it is a product bug.** Flakes are frequently the only signal you get about a race condition. Never silence one without understanding what it was racing with.

A suite nobody trusts is worse than no suite, because it still gates the merge — it just does not mean anything.

## Test code is production code

> **Tests are production code. They are read, changed, and maintained as such.**

`RULEBOOK/CODE-QUALITY.md` applies to a test file without exception:

| Requirement | Applied to tests |
|---|---|
| §2 structure | One responsibility per test file, mirroring the unit under test |
| §3 type safety | No `any` fixtures; typed builders over `as` casts; honest optionality in a fixture's type |
| §4.1 functions | Arrange-act-assert in a straight line; extracted `beforeEach` builders instead of a 40-line preamble |
| §4.2 errors | No swallowed error. A test whose `catch` discards the failure is the worst possible version |
| §4.3 comments | Comment the *why* — the invariant, the regression, the ticket this test exists for |
| §5 bloat | No repeated setup blocks: extract a fixture builder. No one-use abstraction. No test that asserts a framework's behaviour |
| §6 dependencies | A testing library is a permanent commitment like any other |

The specific rules that follow from this, and are violated most often:

- **Name the test as a specification.** `core.md` and `unit-testing.md`; a suite read aloud should describe the contract.
- **A test that fails must be diagnosable from its output.** Use framework narration (`describe`, `step`), assert on the value not on the object, and print the input that failed.
- **A fixture builder is production code.** Type it, name it, and give it a single axis of variation (`ENGINEERING-PHILOSOPHY.md` §2.6 — extract on the second real use, not the first).
- **No shared mutable state between tests.** The consequence is a flake budget you cannot meet.
- **Delete dead tests.** A test for behaviour that no longer exists is a stale document, and a stale document is an active lie (`CODE-QUALITY.md` §4.3).

Test code that would not survive a code review is test code that will not survive a refactor. It is the most common form of untested-tested code in a repository.

## CI gating

The gate is what makes the suite real. A suite that runs only when someone remembers does not gate anything.

- **Unit tests gate every push.** They are fast enough that there is no excuse.
- **Integration tests gate every merge.** Where they are slow, cap them so the gate stays under a few minutes, and move the rest to a scheduled run that is itself gated on a fixed review cadence.
- **End-to-end tests gate merges and run on demand**, including a post-deploy smoke run against the real environment (`devops-infrastructure/references/ci-cd.md`).
- **Every gate reports actual results.** `DELIVERY-STANDARDS.md` §2.2 — the command and the output, in the handoff.
- **A red gate blocks the merge.** If the gate is being bypassed for expedience, that is a Level 2 decision to record, and it is a sign the gate is wrong (too slow, too flaky) rather than something to route around.
- **Type-check and lint gate first.** They are cheaper than tests and catch a different class of defect (`typescript-engineering/references/testing.md`, CI ordering).

The gate is also a cost constraint. A gate that takes twenty minutes gets bypassed, and an unenforced gate is worse than no gate, because it gives the appearance of enforcement.

## "Sufficiently tested" is a consequence judgement

There is no number that means sufficiently tested. `RULEBOOK/DELIVERY-STANDARDS.md` §1's table is the authority, and the answer is per-change:

| Change | Minimum verification |
|---|---|
| Copy or comment change | Build passes; visual check of the affected surface |
| Styling-only change | Build passes; screenshot of the affected states |
| Isolated logic change | Relevant tests run and pass; type-check and lint clean |
| Feature touching existing behaviour | Full suite plus new tests; manual walk of the flow and its error path |
| **Auth, authorization, money, data integrity, migration** | Full suite, new tests including negative paths, security review, logs inspected, rollback confirmed |
| New system or service | All of the above, plus architecture documentation and a runbook |

The scaling rule that closes the document is `DELIVERY-STANDARDS.md` §7's test, and it is the whole point:

> *Can the Owner decide whether to accept this without asking me anything?*

If yes, the testing is sufficient. If no, it is not — regardless of the coverage number, the suite's length, or how many tests passed. Evidence exists so a decision can be made. A suite that produces no decision produces nothing.

And the honest counterpart, from §2.3: **state what you could not verify, and why.** A delivery with a credible gap is accepted and acted on. A delivery with an invented result is a permanent loss of trust in every number you ever provided.

## Failure modes

- **A coverage percentage as the target.** Produces execution without assertion.
- **"We have 200 tests, we are fine."** Count is not coverage; coverage is not safety.
- **A surviving mutant ignored.** The map of the suite's blind spots, filed.
- **A retry used to hide a flake.** The race is still there, and it is still in production.
- **A quarantined test with no owner.** A disabled test and a deleted test differ by a tag.
- **A slow gate.** It gets bypassed, and an unenforced gate is worse than none.
- **A test suite that would not pass code review.** Unreadable tests are unmaintained tests.
- **The bottom of the risk list getting the most attention.** Cheap to test, therefore tested, therefore the schedule ran out at the top.
- **A boundary with no test.** The boundary is where implementations break.
- **"All tests pass" as a delivery.** A claim. §2.2 wants the command and the output.
- **A test deleted to make a build green.** A permanently unchecked regression, and a `CORE.md` §6 violation.