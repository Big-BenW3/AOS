# Testing TypeScript

Runtime tests prove the code works. Type tests prove the *contract* holds — that a boundary exports the shape it promises, that a generic relates input and output as claimed, and that invalid usage is rejected. Type tests are compile-time assertions about the API, checked by the same `tsc` that checks production code, and they matter most exactly where runtime tests cannot reach: signatures, generic constraints, exported types.

## The test stack

Three layers, all cheap:

1. **`tsc --noEmit`** (or the project's `typecheck` script) — the non-negotiable gate. A red typecheck is a failed build, not a warning to triage.
2. **Runtime tests** (`vitest`/`jest`/`node:test`) — behaviour, including failure paths. The type system proves the shapes line up; tests prove the code is right.
3. **Type tests** — assertions about types, run by the typechecker. Below.

Order the gates: typecheck before unit tests, because a type error makes most unit test output meaningless.

## Type tests with `expect-type` / `expectTypeOf`

Type tests are ordinary `expect`-shaped assertions over *types* rather than values. They fail at compile time.

```ts
import { expectTypeOf } from "expect-type";     // or: import { expectTypeOf } from "vitest";

// Pin a boundary: the exported contract must not drift silently.
expectTypeOf(parseOrder).parameter(0).toEqualTypeOf<unknown>();
expectTypeOf(parseOrder).returns.toEqualTypeOf<Order>();

// Pin generic behaviour: the relationship is the contract.
function firstOf<T>(rows: readonly T[]): T | undefined { return rows[0]; }
expectTypeOf(firstOf).toEqualTypeOf(<T>(rows: readonly T[]) => T | undefined>();
expectTypeOf(firstOf(["a", "b"])).toEqualTypeOf<string | undefined>();

// Pin that a mapped utility produces exactly what it claims.
type Picked = Pick<User, "id" | "email">;
expectTypeOf<Picked>().toEqualTypeOf<{ id: UserId; email: string }>();
```

`vitest` ships `expectTypeOf` and `assertType`; the standalone `expect-type` package provides the same API for other runners. Pick one per project.

### Where type tests earn their keep

- **Boundary contracts** — the parsed output of a validator, the request/response types of an API client, the public surface of a shared package. A signature change that breaks consumers should fail typecheck in the *owner's* CI, not in the consumer's app run.
- **Generics** — the relationship the generic exists to preserve. `firstOf` typed as `(rows: readonly unknown[]) => unknown` would pass every runtime test and destroy the contract.
- **Pinning intentional rejection** — assert that misuse does not compile (below).
- **Refactors** — before/after type tests are the cheapest proof that a refactor preserved the public surface.

Where they do not earn their keep: local function bodies, inferred internals, anything whose "contract" is the implementation. Runtime tests cover behaviour; type tests cover the seam between types.

### Asserting rejection

```ts
// This line must NOT compile — the contract rejects null.
// @ts-expect-error — parseOrder validates input; null is rejected by design
parseOrder(null);

// expectError (tsd) does the same with a clearer intent:
expectError(parseOrder(null));
```

Rules:

- `@ts-expect-error` is only correct when the error is the *expected* behaviour. A line with `@ts-expect-error` and no comment is indistinguishable from a suppressed defect; the comment states what rejection proves.
- Unlike `@ts-ignore`, `@ts-expect-error` fails when the error disappears — the assertion cannot rot silently.
- `tsd` (the type-test runner) uses `expectError` inside `*.test-d.ts` files and runs as its own check step. If the project uses it, add that step to CI next to `tsc --noEmit`.

`vitest`'s `typecheck` project option runs type test files (conventionally `*.test-d.ts`) under `tsc` and reports failures as test failures. Verify the exact option names against the version in the project's lockfile before configuring; they have changed across majors.

## Typing runtime test fixtures

Fixture typing is where type safety leaks into test code. The rules:

```ts
// One factory per entity; partial overrides for variation.
function makeUser(overrides: Partial<User> = {}): User {
  return { id: makeUserId("u_1"), email: "a@b.c", role: "viewer", createdAt: new Date(0), ...overrides };
}

// Bad: the fixture bypasses the constructor and the brand.
const user = { id: "u_1", email: "a@b.c" } as User;      // the test now lies about its data

// Good: the fixture is a real User; the test data is honest.
const user = makeUser({ role: "admin" });
```

- **Never `as` a fixture into shape.** A cast fixture makes the test verify the cast, not the code. Build fixtures through the same factories or validators production uses.
- **`satisfies` for fixture tables.** Fixed collections must satisfy the element type without widening: `const rows = [makeUser(), makeUser()] satisfies readonly User[]`.
- **Split boundary tests from unit tests.** Tests that exercise validation deliberately pass *invalid* data (`unknown`-typed, or `as unknown` with a comment stating the invalid shape is the point). Tests above the boundary pass valid data only.
- **Type the doubles.** `vi.fn<T extends Procedure>()`-style generics keep mocks honest; a `vi.fn()` used untyped in a typed slot silently becomes `any` at the callback boundary. Annotate the mock's signature or let the injection site infer it.
- **Test data factories over shared mutable fixtures.** A mutable shared fixture is a race between tests (see `anti-patterns.md` in the JavaScript skill: "uncontrolled mutable state"). Factories return fresh values; `Object.freeze` when immutability is part of the contract being tested.

## Typing the test harness

- `describe`/`it` blocks with typed `table` tests: `it.each<{ input: string; expected: number }>([...])` (vitest) or `describe.each` — the row type is the harness's contract, and it stops the table from drifting from the assertion.
- Assertions narrowing after runtime checks are normal TypeScript: `expect(typeof result).toBe("string")` narrows `result` for the following `expect(result.startsWith(...))` — only when the assertion is a real type guard from your framework's typing. Do not cast inside tests to force what the runtime assertion has not proven.
- `expect.assertions(n)` and equivalent counters catch tests that silently never ran their assertions. Use them for error paths where an early throw would otherwise look like a pass.
- Keep one test file per unit under test, matching the source path. A `tests/` mirror directory works; colocated `.test.ts` also works — be consistent (CODE-QUALITY §2, conventions).

## What type tests must never become

- A second copy of the contract. If a type test asserts a shape identical to the type definition, assert the *exported boundary* once (a "shape snapshot" test file) rather than restating every type.
- Performance theatre. Type tests add compile time; pin the handful of boundaries where drift is expensive, not every function.
- A substitute for `tsc --noEmit` in CI. They complement it; they do not replace it.

## Type tests for generics, by example

The relationship a generic preserves is invisible at runtime, so the type test is the only proof it holds:

```ts
// The generic under test: identity preserves the caller's type through a wrapper.
function wrap<T>(value: T): { readonly wrapped: T } {
  return { wrapped: value };
}

// Wrong implementation that still passes every runtime test:
//   function wrap(value) { return { wrapped: String(value) }; }

// The type test pins the relationship — a regression fails at compile time, not in prod.
expectTypeOf(wrap("port")).toEqualTypeOf<{ wrapped: string }>();
expectTypeOf(wrap(3000)).toEqualTypeOf<{ wrapped: number }>();
expectTypeOf(wrap({ id: 1 })).toEqualTypeOf<{ wrapped: { id: number } }>();

// And it pins the *transformation* too — not just the shape.
const wrapped = wrap(["a"]);
expectTypeOf(wrapped.wrapped).toEqualTypeOf<string[]>();
expectTypeOf(wrapped.wrapped.length).toEqualTypeOf<number>();
```

Note what the runtime test would have caught: `wrapped.wrapped === "port"` — a type test would *not* catch (it is the runtime test's job). Note what only the type test catches: the same implementation typed as `{ wrapped: unknown }` — the runtime test passes, every consumer breaks.

## CI ordering and gates

The gates, cheapest and most likely to fail first:

1. **Format/lint** (seconds; includes `eqeqeq`, `no-floating-promises`, import-order rules — see the JavaScript skill).
2. **`tsc --noEmit`** (the non-negotiable gate; the type tests ride along).
3. **Unit/integration tests** (runtime behaviour).
4. **Build** (the emit; catches declaration and config problems the typecheck cannot).

A red typecheck stops the pipeline — no point running tests against code that cannot compile. A green typecheck alone never ships: DELIVERY-STANDARDS requires evidence from the tests that actually ran.

## A note on runner typing

`vitest` and `jest` differ in their type names and config shapes (`vi` vs `jest`, `expectTypeOf` vs manual generics); `node:test` has its own. Do not memorise a runner's API from another project — read the installed version's types. Typed test tables (`test.each<Row>([...])`) catch fixture drift; untyped `test.each` lets a typo'd row field pass until the assertion receives `undefined`.

## A complete boundary test

The pattern end to end, because it is the one most worth copying:

```ts
// The boundary: a validator plus the parsed type it guarantees.
const CommandSchema = /* zod/valibot schema mirroring CreateOrderRequest */;

// type-tests.ts (runs under tsc, rides the CI gate):
expectTypeOf(CommandSchema.parse).parameter(0).toEqualTypeOf<unknown>();
expectTypeOf(CommandSchema.parse).returns.toEqualTypeOf<CreateOrderRequest>();
// The rejected-input contract is pinned too:
// @ts-expect-error — parse must reject a payload missing its required id
CommandSchema.parse({ itemCount: 2 });

// boundary.test.ts (runs at runtime):
describe("CommandSchema", () => {
  it.each<readonly [unknown, string]>([
    [null, "required"],
    [{ userId: 42 }, "expected string, received number"],
    [{ userId: "u_1" /* missing items */ }, "required"],
  ])("rejects %j with a message naming the first failure", (input, fragment) => {
    expect(() => CommandSchema.parse(input)).toThrow(fragment);
  });

  it("accepts a well-formed payload and returns a typed command", () => {
    const command = CommandSchema.parse(makeValidPayload());      // factory, never `as`
    expectTypeOf(command).toEqualTypeOf<CreateOrderRequest>();    // compile-time pin
    expect(command.items).toHaveLength(2);                       // runtime pin
  });
});
```

Three assertions layers, three failure modes covered: the signature cannot drift silently (type test), invalid input cannot reach the domain (runtime test), and valid input produces exactly the typed value (both). That is what a boundary earns; a local function earns none of it.

## Failure modes

- Fixtures built with `as User` — the test suite then certifies its own lies.
- Type tests restating definitions in the same repo, failing on every intentional refactor and getting muted within a week.
- `@ts-ignore` instead of `@ts-expect-error`, so the suppression survives the fix and rots.
- Untyped mocks passed into typed slots — the callback boundary becomes `any` and the test passes while production breaks.
- Treating a green typecheck as proof of correctness. It proves only that the claims are consistent (see `references/core.md`).
- Copying vitest `typecheck` option names from memory instead of the version in the lockfile (PROBLEM-SOLVING §5 — never invent configuration).