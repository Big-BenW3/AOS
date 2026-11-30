# Unit Testing

A unit test asks one question about one unit of logic: **does this produce the right result for this input, and does it reject the inputs it must reject?**

Fast, deterministic, isolated, and readable as a specification. Anything slower or less repeatable belongs in `integration-testing.md`. The strategy — how many unit tests, and which units deserve them — is in `test-strategy.md`.

## What a unit test should prove

Three things, and only the third is optional:

1. **The correct result for a representative input.** The normal case.
2. **The rejection or defined behaviour for invalid inputs.** Zero, negative, boundary, malformed, wrong type, empty, and at least one input nobody anticipated. `RULEBOOK/DELIVERY-STANDARDS.md` §2.1 requires the boundary and the failure path, not just the happy path.
3. **The invariant that must hold across a range**, where one example cannot mean the general case. That is a property test (`solidity-engineering/references/testing-and-fuzzing.md`, "Invariant testing"), and it is still a unit test when the unit is a pure function.

A unit test that exercises a function and asserts nothing about its failure behaviour proves that the function works when nothing is wrong. That is the least interesting fact about it.

## Fast and deterministic

A unit test must run in milliseconds and produce the same result on every run, on every machine, in any order. Non-determinism is not a flaky test — it is a defect in the test that will hide a real defect later.

Sources of non-determinism, and the fix for each:

| Source | Fix |
|---|---|
| Wall clock | Inject a clock (`now: () => instant`) or freeze it (`vi.useFakeTimers()` / `jest.useFakeTimers()`) |
| Randomness | Inject a seeded generator or a fixed sequence |
| Network, filesystem | Do not touch them. Inject a repository/port and give a fake |
| Dictionary/set iteration order | Sort, or assert on a set comparison |
| Shared mutable state | No shared state. See "Isolation and shared state" |
| Test order dependence | Each test constructs its own fixtures |
| Timezone, locale, currency | Fix it (`process.env.TZ`), or make the test locale-independent |

```ts
// Bad: reads the clock, so the assertion depends on when it runs.
export function isExpired(token: Token): boolean {
  return token.expiresAt < Date.now();          // untestable at the boundary
}

// Good: the clock is a parameter, so the boundary is testable exactly.
export function isExpired(token: Token, now: Instant): boolean {
  return token.expiresAt.isBefore(now);
}

it("treats a token expiring at the current instant as expired", () => {
  const now = instant("2026-11-30T12:00:00Z");
  expect(isExpired({ expiresAt: instant("2026-11-30T11:59:59Z") }, now)).toBe(true);
  expect(isExpired({ expiresAt: now }, now)).toBe(true);            // the boundary, pinned
  expect(isExpired({ expiresAt: instant("2026-11-30T12:00:01Z") }, now)).toBe(false);
});
```

Injecting the impure input is not ceremony. It is what makes the boundary testable, and the boundary is where the defect is.

## Arrange, act, assert

One test does one arrange, one act, one assert-cluster. The shape makes the failure legible: when a test fails, the reader must know instantly whether the *setup* was wrong or the *behaviour* was wrong.

```ts
it("rejects a coupon that has already been redeemed", async () => {
  // Arrange
  const coupon = redeemableCoupon({ code: "WELCOME", maxRedemptions: 1 });
  await coupons.redeem(coupon.code, userId("u1"));

  // Act
  const error = await coupons
    .redeem(coupon.code, userId("u2"))
    .then(() => null, (e: unknown) => e);

  // Assert
  expect(error).toBeInstanceOf(CouponAlreadyRedeemedError);
});
```

Two details worth copying: the act is captured as a *value* (so the assertion reads as one statement), and the expected error type is asserted rather than "it threw."

## Testing behaviour versus testing implementation

The pair below is the distinction in concrete form. The left version passes, and it will keep passing while the function it tests becomes wrong.

```ts
// Bad: asserts the implementation. Breaks on a rename; passes if the logic inverts.
function shallowClone(obj: Record<string, unknown>): Record<string, unknown> {
  return JSON.parse(JSON.stringify(obj));
}

it("clones by serialising to JSON", () => {
  const source = { a: 1 };
  const clone = shallowClone(source);
  expect(JSON.parse(JSON.stringify(source))).toEqual(clone);   // restates the code
});
```

```ts
// Good: asserts the contract. Survives any reimplementation; catches a real change.
it("returns a copy whose nested values are independent of the source", () => {
  const source = { tags: ["a", "b"] };
  const copy = shallowClone(source);

  expect(copy).toEqual(source);                 // equal by value
  expect(copy).not.toBe(source);                // not the same object
  copy.tags.push("c");
  expect(source.tags).toEqual(["a", "b"]);      // the mutation did not leak
});
```

The second test would fail if the implementation became `return source`, and it does not care whether the copy was made by `JSON` round-trip, `structuredClone`, or a hand-written recursion. That is the property that makes it worth keeping.

Test the failure paths the same way: the second test's shape — assert the observable consequence, not the mechanism — is what makes a negative-path test trustworthy.

## Test naming as a specification

A test name is documentation. Read the list of names and you should be reading a description of the unit's contract, without opening the file.

```
describe("applyDiscount", () => {
  it("reduces the total by the percentage when the code is valid")
  it("applies no discount when the code is unknown")
  it("rejects a negative discount rate")
  it("rejects a rate above 100")
  it("throws when the cart is empty")
})
```

Rules: name the *behaviour*, not the method (`reduces the total by the percentage`, not `works correctly`); state the condition when the name needs it (`when the code is unknown`); never `test1`; never a name that only repeats the function name. If you cannot name a test without describing the implementation, you are testing the implementation.

## Doubles: fakes, stubs, mocks, spies

Four things, and the names are not interchangeable.

| Double | Replaces | Asserts |
|---|---|---|
| **Fake** | A dependency with a working, simplified implementation (an in-memory repository) | Nothing — it is infrastructure |
| **Stub** | A dependency whose return value you fix | Nothing |
| **Mock** | A dependency whose *interactions* you assert on | That the expected calls happened |
| **Spy** | A real dependency, observed | That the calls happened, while the real behaviour runs |

The order of preference is the order above. **A fake is the best default**, because a fake behaves like the thing it replaces and therefore tests your unit against realistic behaviour. A mock is the last resort, because it tests your unit against your *assumption about* the dependency — which is to say, it tests your assumption.

```ts
// A fake — the default. It behaves like a repository, so the unit under test
// meets realistic semantics (including "not found").
class InMemoryCouponRepo implements CouponRepo {
  private rows = new Map<string, Coupon>();
  async findByCode(code: string) { return this.rows.get(code) ?? null; }
  async save(coupon: Coupon) { this.rows.set(coupon.code, coupon); }
}
```

### Why mocking what you do not own is a trap

A mock of a third-party library encodes your belief about its behaviour. When the library changes, your mock does not. The result is a green suite and a production failure — the exact outcome the suite existed to prevent.

The rule:

- **Mock nothing you do not own.** Wrap it: put a thin adapter around the dependency behind your own interface, fake the adapter in unit tests, and test the adapter itself against the real dependency in an integration test (`integration-testing.md`).
- **Mock only what you own**, and prefer a fake over a mock even then.
- **Never assert on the call, when you can assert on the effect.** `expect(repo.save).toHaveBeenCalledWith(x)` is weaker than `expect(await repo.findByCode(code)).toBeNull()` — the first says a call happened, the second says the outcome is true.

A suite that fails when the dependency's behaviour changed is doing its job. A suite that mocks the dependency and stays green has been disabled.

## Isolation and shared state

A unit test must be able to run alone, in any order, in parallel. Shared state breaks all three and produces failures that appear in CI and never locally.

- **No module-level mutable fixtures.** Construct inside the test, or in a `beforeEach`.
- **No shared database row, no shared file, no shared port.** If a test writes, it writes to something only it can see.
- **Reset what you cannot avoid resetting.** `beforeEach` to restore, not `afterAll` to clean up — a failed test that takes the suite's state with it should not take the next one too.
- **No ordering assumption.** A test that only passes after another test ran is a test that will fail on `--shard`.

Parallel execution is the default in most modern runners. Design for it, because a suite that only works serially will be serialised for the wrong reason — the wrong reason being "someone tried to parallelise it and it broke."

## Table-driven and parameterised tests

When the same behaviour must hold across many inputs, one test per input is the wrong shape: the duplication is real, and adding a case means copying a block.

```ts
describe.each([
  { input: "",            reason: "empty" },
  { input: " ",           reason: "whitespace only" },
  { input: "a".repeat(129), reason: "one over the limit" },
  { input: "<script>",    reason: "markup" },
])("normaliseReferralCode rejects $reason", ({ input }) => {
  it("returns null", () => {
    expect(normaliseReferralCode(input)).toBeNull();
  });
});

// And the general case, as an explicit boundary table.
describe.each([
  { input: "a".repeat(128), expected: null, boundary: "exactly at the limit" },
  { input: "AB-12",         expected: "AB-12", boundary: "already normalised" },
  { input: " ab-12 ",       expected: "AB-12", boundary: "needs trimming" },
])("normaliseReferralCode handles $boundary", ({ input, expected }) => {
  it("returns the normalised code or null", () => {
    expect(normaliseReferralCode(input)).toBe(expected);
  });
});
```

The table is the specification, made visible. Name the cases (`$reason`, `$boundary`) so a failure reads as `rejects one over the limit` rather than `rejects  …` with the input buried in the diff.

## Do not test private methods

A private method is an implementation detail. Testing it directly couples the suite to a decomposition that may change, and it lets the real defect slip past: a private method tested in isolation can be correct while the public behaviour that composes it is wrong.

Test the public behaviour that exercises the private path. If a private method is complex enough to want its own tests, that is a signal it is a *unit* that deserves to be public — extract it, give it a name, and test it directly. That is a design response, not a testing workaround.

The same applies to protected members, and to anything reached by casting (`as as`). If you must cast to reach it, you are not testing the public contract (`solidity-engineering/references/anti-patterns.md` for the analogous pattern on chain code).

## What a unit test must not do

| Must not | Because | Instead |
|---|---|---|
| Make a network call | Slow, flaky, and a network outage becomes a test failure | Fake the port |
| Read the wall clock | Boundary assertions become date-dependent | Inject a clock |
| Touch the filesystem | Slow, order-dependent, leaves artifacts | Inject a filesystem port |
| Use unseeded randomness | Different result per run | Inject a generator |
| Sleep | Slow, and the wait is a guess | Make the code synchronous, or await an event |
| Reach a real database | That is an integration test | `integration-testing.md` |
| Assert on a log line or a metric | Logs are not a contract | Assert the behaviour that caused the log |

If a unit test needs any of these, the unit has an impure dependency it has not declared. Declare it as a parameter. `ENGINEERING-PHILOSOPHY.md` §2.5 (explicitness over ambiguity) applies to test arrangement exactly as it applies to production code.

## The discipline of fixing a failing test

A failing test is the most valuable thing in the repository. It is a defect that introduced itself.

The rule, with no exceptions (`RULEBOOK/CORE.md` §6, `core.md`): **fix the cause, never the symptom.**

1. **Read the failure completely.** The assertion, the expected, the actual, and the first frame outside the test runner.
2. **Decide which is wrong.** Run the code by hand. Check the requirement, not your memory of it.
3. **If the test is wrong** — it asserted an implementation detail, or a requirement genuinely changed — change it and record the change in the handoff. You have altered what the suite protects, and that is a decision the Owner must be able to see.
4. **If the code is wrong**, fix the code. This is the answer whenever the test encodes a real requirement.
5. **Never** delete the test to make the build pass, never `.skip` it without a tracking issue in the same commit, and never relax an assertion so a currently-failing value becomes an accepted one.

A deleted test is a permanently unchecked regression. A skipped test is a temporarily unchecked one with no owner. Both are worse than the failure they removed.

## Failure modes

- **A test that asserts the implementation.** Breaks on the refactor it exists to enable.
- **A test that reads the clock.** Passes today, fails on a date boundary.
- **A mock of a dependency you do not own.** Encodes your belief; stays green when the belief breaks.
- **Asserting `toHaveBeenCalledWith` when the effect is observable.** A weaker claim, dressed as a stronger one.
- **A suite that passes in any order only by accident.** Fails on `--shard`, in CI, never locally.
- **One test per input value, copy-pasted.** Adding a case is copy-paste, so cases stop being added.
- **Casting to reach a private method.** You are now testing a decomposition, not a contract.
- **A unit test with a real database call.** Slow, and it is not a unit test.
- **A failing test deleted rather than fixed.** The regression is now nobody's to catch.
- **"Happy path covered."** The failure path is where the defect was.