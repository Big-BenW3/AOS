---
name: testing
description: Use when writing, changing, running, or deleting tests — unit, integration, end-to-end, strategy, risk prioritisation, mutation testing, flake budgets, and browser evidence capture with Playwright. Also use when a suite is slow or flaky, when a delivery needs honest verification evidence, or when someone proposes weakening a test to make a build pass.
---

# Testing

## 1. Skill identity and objective

This skill owns how you learn something is true *before* a user does. It covers the test pyramid, what each layer proves, how to arrange a test that asserts behaviour rather than implementation, how much testing a change deserves, and how browser evidence is captured.

The governing rule:

> **A suite that exists to be passed is theatre. A suite that exists to find defects is the only reliable evidence you will ever have about whether your software works.**

`RULEBOOK/DELIVERY-STANDARDS.md` §2 is the standard this skill exists to satisfy: **actual output, never claims**. "42 passed, 0 failed" is a result. "All tests pass" is a claim. Never claim tests passed if they were not executed, never invent or estimate test output or coverage numbers, and never present an expected result as an observed one (§2.3). A delivery with an honest gap is accepted; one with an invented result destroys the credibility of every number you ever provided.

## 2. Activation conditions

Load this skill when the work involves any of:

- Writing a test, changing a test, or about to delete one.
- A test is failing and you must decide whether the code or the test is wrong.
- A delivery needs evidence and `RULEBOOK/DELIVERY-STANDARDS.md` §2 requires you to state what you ran and what it printed.
- The suite is slow, flaky, or slow *because* it is flaky.
- Someone asks "is this tested?" — a question about what a test proves, not about coverage percentage.
- Browser or responsive evidence must be captured (`references/playwright.md`).
- A change touches money, auth, data integrity, or a migration, and the bar is the full suite plus negative paths (`RULEBOOK/DELIVERY-STANDARDS.md` §1).

Do not load it for a copy change whose verification is a build and a look. Do not load the whole set either: the routing in §5 loads one document per layer.

## 3. Engineering principles

1. **Test real behaviour, not implementation details.** A test coupled to implementation breaks on a refactor and protects nothing — which means the refactor it exists to enable becomes the thing it blocks (`references/core.md`).
2. **The cheapest layer that can catch a defect should catch it.** Unit for logic, integration for seams, end-to-end for what only the running system can show (`references/test-strategy.md`).
3. **Never weaken a test to make it pass** — not by relaxing an assertion, widening a tolerance, deleting the failing case, adding a `skip`, or narrowing the input so the failure path is unreachable (`RULEBOOK/CORE.md` §6, `references/core.md`).
4. **Coverage is a weak signal.** It measures which lines executed, not which assertions held. Use it to find code that has never been exercised; never use it as a target.
5. **A failing test is information.** Run it, read the failure, and decide which is wrong — the code or the test.
6. **A `skip` is a debt record, not a solution.** The reason and a tracking issue go in the same commit.
7. **Flaky tests get fixed at the cause**, not rerun until green (`references/e2e-testing.md`).
8. **Test code is production code.** It is reviewed, structured, and named like code that must be read (`references/test-strategy.md`).

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Layers | Most tests at the unit layer; integration at the seams that actually exist; a small e2e set on critical paths |
| Behaviour | Assert on returned values, observable state, error types and meaning, HTTP status and body, and permissions actually refused — never on private fields, call sequences, or the presence of a `try/catch` |
| Determinism | Unit tests are fast and deterministic; no shared mutable state, no wall-clock or network dependence, seeds fixed where randomness exists |
| Doubles | Fakes and stubs where the dependency is slow or unrunnable; mocking what you do not own is a trap (`references/unit-testing.md`) |
| Naming | Test names read as a specification of behaviour, so a failure states what broke |
| Integration | Real dependencies where they are cheap and correct (Testcontainers and equivalents), fakes where they are not; migrations exercised; contract seams covered (`references/integration-testing.md`) |
| End-to-end | Few, valuable, critical-path tests with seeded state, no arbitrary sleeps, and flakiness fixed at the cause (`references/e2e-testing.md`) |
| Browser evidence | Responsive profiles, state coverage, and the evidence contract for screenshots (`references/playwright.md`) |
| Reporting | What you ran, the actual output, and what you could not verify and why (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2) |

## 5. Decision-making guidance

The first decision is which layer this test belongs in.

| The claim you need to make | Layer | Document |
|---|---|---|
| This logic is correct for these inputs, including the invalid ones | Unit | `references/unit-testing.md` |
| These two components agree across their real seam | Integration | `references/integration-testing.md` |
| The user can complete this path through the running system | End-to-end | `references/e2e-testing.md` |
| This interface works at the required widths and states | Browser | `references/playwright.md` |
| How much testing this change deserves, and in what order | Strategy | `references/test-strategy.md` |

Then the mechanism decisions — runner, matcher, fixture strategy, CI gating, flake budget — are Level 2: investigate, recommend, state the trade-off, proceed, and record it. **Deleting, skipping, or weakening a test to make a build pass is never a mechanism decision**; it is a prohibition (§3.3). Changing a test because the requirement changed is legitimate — and must be stated in the handoff, because you changed the contract the suite protects.

## 6. Native language/framework capabilities

- **Unit runners and matchers** — Vitest, Jest, `pytest`: fast execution, deterministic arrangement, table-driven and parameterised tests, assertion quality (`references/unit-testing.md`).
- **Component and DOM testing** — Testing Library: querying by role and accessible name, asserting what the user sees (`references/unit-testing.md`, `skills/frontend/references/accessibility.md`).
- **Integration seams** — Testcontainers and equivalents, real databases, migration testing, contract tests at the API boundary (`references/integration-testing.md`).
- **Browser automation** — Playwright: driving a real browser, auto-waiting, `getByRole` locators, screenshots as artifacts, trace capture (`references/playwright.md`).
- **Mutation testing** — Stryker for JS/TS and equivalents for other stacks: survivors point at tests that are not really testing (`references/test-strategy.md`).
- **CI gating and flake budgets** — what runs on every change, what runs nightly, what is quarantined and for how long (`references/test-strategy.md`, `references/e2e-testing.md`).
- **Contract and invariant suites** — Foundry fuzzing and EVM invariant suites at the contract layer (`skills/solidity-engineering/references/testing-and-fuzzing.md`); Solana program expectations in `skills/blockchain/references/solana.md` §7.

## 7. Recommended implementation patterns

- **Arrange, act, assert**, one behaviour per test, named as a specification (`references/unit-testing.md`).
- **The rename test:** if renaming an internal helper would force a change to this test, it is testing the implementation. If it also would not catch a real behaviour change, delete it (`references/core.md`).
- **Seed state explicitly** for integration and e2e tests, so a failure is a defect rather than an environment (`references/integration-testing.md`, `references/e2e-testing.md`).
- **Fix flakiness at the cause** — a race, an unmocked clock, a missing wait. Playwright's auto-waiting exists so that `waitForTimeout` is almost always wrong (`references/playwright.md` §7)).
- **The assertion and the capture are one act.** A screenshot without an assertion is decoration; an assertion without a screenshot is invisible to the person reviewing the delivery (`references/playwright.md` §5)).
- **Risk-based prioritisation.** Money, authentication, authorization, and data integrity first; the pyramid's shape follows the risk, not a quota (`references/test-strategy.md`).
- **Report verbatim.** The command, the output, and the list of what you could not verify and why (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2)).

## 8. Anti-patterns

- **Asserting on implementation details** — the test breaks on the rename it exists to enable:

```ts
// Bad: coupled to arrangement, not behaviour
expect(wrapper.instance().computeDiscount).toHaveBeenCalled();
expect(wrapper.find(".btn-primary").hasClass("is-active")).toBe(true);
```

- **Happy paths only**, with no invalid input and no failure path.
- **Mocking everything**, so the test verifies the mock's agreement with the code.
- **A weakened assertion** — a defect with evidence attached:

```ts
// Bad: was `expect(total).toBe(42)`; the test was "fixed" to pass
expect(total).toBeGreaterThan(0);          // now passes for 0.01 and for -1
```

- **A coverage target** producing tests that execute lines and assert nothing.
- **An arbitrary sleep** standing in for a wait:

```ts
// Bad: passes locally, fails in CI, in rotation
await page.waitForTimeout(3000);
await expect(page.getByRole("status")).toBeVisible();
```

- **A flaky test retried until green**, with the cause still present.
- **A test deleted because it was inconvenient**, after which the regression it would have caught is nobody's to catch.
- **Treating a green suite as "sufficiently tested"** — sufficiency is a consequence judgement (`references/test-strategy.md`).
- **`test.skip` with no ticket**, so the suite quietly stops running.

## 9. Good and bad examples

### Bad — implementation-coupled, weakened, and a sleeping e2e

```ts
// Bad: a unit test that asserts arrangement
test("applyDiscount", () => {
  const spy = jest.spyOn(pricing, "computeDiscount");
  applyDiscount({ price: 100, code: "SAVE10" });
  expect(spy).toHaveBeenCalledWith({ price: 100, code: "SAVE10" });   // not behaviour
});

// Bad: the failure path removed rather than fixed
test("rejects a negative quantity", () => {
  expect(() => placeOrder({ quantity: -1 })).not.toThrow();   // was toThrow
});
```

### Good — behaviour, negative paths, and an e2e that asserts before capturing

```ts
// Good: asserts what the caller gets, including the invalid input
describe("applyDiscount", () => {
  it.each([
    { price: 100, code: "SAVE10", expected: 90 },
    { price: 100, code: "SAVE10", expected: 90, note: "idempotent per code" },
  ])("discounts $price by $code to $expected", ({ price, code, expected }) => {
    expect(applyDiscount({ price, code })).toBe(expected);
  });

  it("rejects an unknown code rather than silently charging full price", () => {
    expect(() => applyDiscount({ price: 100, code: "NOPE" })).toThrow(/unknown code/i);
  });
});
```

```ts
// Good: the assertion and the evidence capture are one act
test("empty project list shows onboarding CTA", async ({ page }) => {
  await loginAsNewUser(page);                       // no projects
  await page.goto("/projects");

  await expect(page.getByTestId("projects-empty-state"))
    .toContainText("Create your first project");
  await expect(page.getByRole("link", { name: "Create project" })).toBeVisible();

  await page.screenshot({ path: "evidence/03-projects-empty.png", fullPage: true });
});
```

The full layer definitions, the doubles taxonomy, the seam boundaries, and the flake budget are in the references; this skill decides which layer and what assertion.

## 10. Performance considerations

- **Suite time is a design constraint.** A slow suite gets bypassed, and a bypassed suite is not a suite. Push assertion volume down to the unit layer, where a test costs milliseconds (`references/test-strategy.md`).
- **Integration tests cost hundreds of milliseconds to seconds.** Use them at real seams, not as a convenience for anything two functions can cover (`references/integration-testing.md`).
- **End-to-end tests cost seconds to minutes.** Few, valuable, critical-path — and never the place to look for a logic error (`references/e2e-testing.md`).
- **Flake and runtime trade off against each other.** A test that is both slow and flaky has no value; fix the cause or delete it deliberately, with the reason recorded.
- **Measure before optimising a test**, the same as production code, and record what you measured.

## 11. Security considerations

- **Negative security paths are tests, not reasoning.** For each protected operation, an actual unauthorized request must be refused, and the request and its response are the delivery evidence (`RULEBOOK/SECURITY.md` §15, §3.2).
- **Never test the mock instead of the boundary.** A mocked authorizer proves the mock's opinion, not the control (`references/unit-testing.md`).
- **No real secrets, credentials, or production data in tests or fixtures** — synthetic data that is realistic enough to catch the real defect (`RULEBOOK/SECURITY.md` §7–§8).
- **A security change requires the `RULEBOOK/SECURITY.md` §15 review**, and its findings are recorded, including "nothing found."
- Where a preference for green output conflicts with a security control, **the control holds** and the conflict is reported (`RULEBOOK/CORE.md` §7).

## 12. Testing expectations

This section is the skill's own subject; what follows is the floor every layer must clear.

- **Run the existing suite.** Green, or the regression is yours to explain and fix (`RULEBOOK/DELIVERY-STANDARDS.md` §2.1)).
- **Add tests for the behaviour you introduced** — normal path, boundary, and failure path.
- **For auth, authorization, money, data integrity, and migrations**, the minimum is the full suite, new tests including negative paths, a security review, inspected logs, and a confirmed rollback (`RULEBOOK/DELIVERY-STANDARDS.md` §1)).
- **Report what you ran and what it printed**, verbatim, plus what you could not verify and why (§2.2)).
- **Clean type-check and lint** — a type error is a delivery blocker, not a note.

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/DELIVERY-STANDARDS.md` | §2 verification, reporting, and the prohibitions this skill exists to satisfy; §1 the consequence table; §5 the evidence owed |
| `RULEBOOK/CORE.md` | §6 the non-negotiables: never claim unverified verification; never weaken a check to obtain a passing one |
| `RULEBOOK/CODE-QUALITY.md` | §4.2 error handling — every failure path has defined behaviour and is therefore testable; §8's verification checklist |
| `RULEBOOK/SECURITY.md` | §3.2 test the negative path; §15 review; §16 the pre-delivery checklist |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.2 correctness over superficial speed; §2.10 reliability — the failure you will actually have |
| `skills/product-engineering/references/engineering-quality-review.md` | The Testing row of the quality matrix, and principles 9 and 10 — test real behaviour, do not weaken to pass |
| `skills/typescript-engineering/references/testing.md` | Type-level testing, typed fixtures, and CI ordering for the TS stack |
| `skills/frontend/`, `skills/backend/`, `skills/database-engineering/` | Name the behaviour that must be tested; this skill owns the layers and the automation |
| `skills/blockchain/references/smart-contract-security.md` | The negative paths a contract suite must contain |
| `skills/solidity-engineering/references/testing-and-fuzzing.md` | The invariant and fuzzing layers at the contract layer |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry doc: the pyramid and where each layer's value actually is, what DELIVERY-STANDARDS §2 requires, test real behaviour not implementation details, coverage as a weak signal, the prohibition on weakening tests | Starting any test work, or before changing or deleting a test |
| `references/test-strategy.md` | The pyramid's distribution and why it is a guide, risk-based prioritisation, the cost/benefit of a test, what deserves a test and what does not, test types by workload, mutation testing to find weak tests, coverage targets and why percentages are the wrong target, flake budgets, test code as production code, CI gating | Deciding how much testing this change deserves |
| `references/unit-testing.md` | What a unit test proves, fast and deterministic, arrange/act/assert, testing behaviour versus implementation, test naming as a specification, doubles (fakes, stubs, mocks, spies) and the trap of mocking what you do not own, isolation and shared state, table-driven tests, not testing private methods, the discipline of fixing a failing test | Writing or reviewing a unit test |
| `references/integration-testing.md` | What an integration test is for, real dependency where it is cheap and fake where it is not, the database fixture problem, the API contract test, Testcontainers and equivalents, migration testing, the unit/integration boundary, cost discipline | Testing across a real seam |
| `references/e2e-testing.md` | What an e2e test is for and cannot prove, critical-path selection, seeded state, flakiness and fixing the cause, the CI contract, test data management, cross-browser and cross-device scope, authentication in tests, what an e2e suite is not | Deciding what the e2e suite contains |
| `references/playwright.md` | The responsive test profiles, what must be verified at each profile, state coverage, the evidence contract for screenshots, why screenshots never substitute for interaction testing, writing tests that test behaviour, what Playwright proves and does not prove | Capturing or verifying anything in a browser |

## 15. Completion and quality criteria

Testing work is complete when:

- [ ] Every new behaviour has a test at the cheapest layer that can catch its defect.
- [ ] Tests assert on returned values, observable state, error meaning, status and body, and permissions actually refused — never on arrangement.
- [ ] Invalid inputs and failure paths are covered, including the security-denied paths.
- [ ] No test was weakened, skipped, narrowed, or deleted to obtain a passing build; any test changed because the requirement changed was stated in the handoff.
- [ ] Flaky tests were fixed at the cause, and any quarantine carries a reason and a removal date.
- [ ] Coverage was used to find untested code, never used as a target.
- [ ] The suite runs as reported, and the report carries the command, the verbatim output, and what could not be verified (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2, §2.3).
- [ ] For auth, money, data integrity, and migrations: full suite, negative paths, security review, logs inspected, rollback confirmed (`RULEBOOK/DELIVERY-STANDARDS.md` §1).
- [ ] Browser evidence carries an assertion per capture, at the responsive profiles, for the states that break (`references/playwright.md` §4–§5)).