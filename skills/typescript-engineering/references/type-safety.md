# Type Safety

Type safety is not a compiler setting. It is a discipline: telling the compiler the truth, proving what you claim, and validating what arrives from outside. This file covers the configuration that makes truth-checking possible, and the constructs that let you bypass it.

## The `strict` family

`strict` is a single switch that enables a family of checks. Every one of them prevents a defect class that is expensive at runtime.

| Flag | What it enables | Defect it prevents |
|---|---|---|
| `strict` | Everything below | The composite default for new projects |
| `strictNullChecks` | `null`/`undefined` are distinct from every type | The billion-dollar mistake; reading a property of `undefined` |
| `strictFunctionTypes` | Contravariant parameter checking for function types | Passing a consumer that accepts less than the caller can supply |
| `strictBindCallApply` | Typed `call`/`apply`/`bind` | Untyped forwarding of arguments |
| `strictPropertyInitialization` | Class properties must be initialized or assigned | Reading an uninitialized field |
| `noImplicitAny` | Every `any` must be spelled | Silent unchecked code from inference failures |
| `noImplicitThis` | `this` must be typed in callbacks | `this` escaping the object it belonged to |

Related flags that are **not** in `strict` and must be enabled deliberately:

| Flag | Since | Effect |
|---|---|---|
| `noUncheckedIndexedAccess` | 4.1 | Indexing `T[]` or `Record<string, T>` yields `T \| undefined` |
| `exactOptionalPropertyTypes` | 4.4 | `p?: T` means absent-or-`T`, never an explicit `undefined` |
| `noImplicitOverride` | 4.3 | Overridden members must say `override` |
| `noPropertyAccessFromIndexSignature` | 4.2 (behind `noPropertyAccessFromIndexSignature`; broad from 4.9 via the flag itself) | `obj.foo` must be a declared property, not an index signature entry |
| `useUnknownInCatchVariables` | 4.4 | `catch (e)` gives `e: unknown`, forcing a check before use |
| `verbatimModuleSyntax` | 5.0 | `import type` is required for type-only imports; ESM syntax is emitted plain |

Verify the flag exists and behaves as described for the project's compiler version before enabling it: https://www.typescriptlang.org/tsconfig/

### Guidance

- Greenfield projects: the full set above. Non-negotiable.
- Existing projects: enable them in the order `strict` first, then `noUncheckedIndexedAccess`, then `useUnknownInCatchVariables`, then `exactOptionalPropertyTypes`. Each one surfaces a backlog of fixes; landing them incrementally with a green build at each step is the only honest way.
- Never disable a flag to make an error vanish. The error is the flag doing its job.

## `noUncheckedIndexedAccess` in practice

```ts
const rows: string[] = await fetchRows();
const first = rows[0];            // string | undefined — correct, and annoying
```

The annoyance is the point. Every `arr[i]` in an unchecked codebase is a promise the compiler took on your behalf and cannot keep. Handle the hole explicitly:

```ts
function firstOf(rows: readonly string[]): string | undefined {
  return rows.length > 0 ? rows[0] : undefined;   // now the compiler agrees
}

const [firstFallback = "none"] = rows;            // destructuring default is also fine
```

For `Record<string, T>`, reads become `T | undefined` and `for...in`/`Object.keys` iteration becomes lossless. If that friction is unacceptable in a specific hot path, the correct fix is a lookup function with a checked precondition — not a cast.

## `exactOptionalPropertyTypes` in practice

Without the flag, `p?: string` silently accepts `undefined` at the value level, so "absent" and "present-but-undefined" collapse and any check on `"p" in obj` is lying. With the flag, constructing an object with an explicitly-undefined optional property is an error:

```ts
type Opts = { retries?: number };
function configure(overrides: Opts) { /* ... */ }

configure({});                    // fine
configure({ retries: 3 });        // fine
configure({ retries: undefined }); // error with exactOptionalPropertyTypes; legal without

// Building config from partial sources — the honest construction:
function merge(base: Opts, patch: Opts): Opts {
  return { ...base, ...definedOnly(patch) };
}
```

Spread composition is the place this bites. When merging partial objects, either conditionally include keys or keep the merged value's type reflecting the same optionality — do not cast to silence the error.

## `readonly` as discipline

```ts
function total(prices: readonly number[]): number {
  return prices.reduce((a, b) => a + b, 0);        // cannot mutate; also accepts number[]
}

const config = Object.freeze({ region: "eu" });    // runtime freeze
```

Rules:

- `readonly` parameters in signatures. The caller loses nothing; the body cannot corrupt shared state; mutation becomes a deliberate copy at the mutation site.
- `Readonly<T>`/`ReadonlyArray<T>` in type aliases for values that are treated as immutable by convention.
- `Object.freeze` enforces at runtime and types the argument as `Readonly<T>`. Use it for module-level constants where runtime enforcement matters (a caller outside your code, a test that mutates a fixture).
- `readonly` is shallow. A `readonly` array of mutable objects protects the list, not the objects.

## Branded / opaque types

Structural typing means `UserId` and `OrderId`, both `string`, are interchangeable — and get mixed in exactly the call that matters. A brand adds a phantom type parameter nothing can manufacture by accident:

```ts
declare const brand: unique symbol;
type Brand<T, B extends string> = T & { readonly [brand]: B };

type UserId = Brand<string, "UserId">;
type OrderId = Brand<string, "OrderId">;

function makeUserId(raw: string): UserId {
  return raw as UserId;                    // the single justified assertion, in the constructor
}
function loadOrder(id: OrderId) { /* ... */ }

const uid = makeUserId("u_123");
loadOrder(uid);    // error: OrderId is not UserId — the mix-up is caught
```

Rules:

- Brand at the parsing boundary — the one function that accepts a raw external string — and trust the brand inside. This is the only shape in which a cast is structural documentation rather than a guess.
- The brand costs one `declare` and one cast; the benefit is that argument order stops mattering for same-shaped identifiers. Where argument-order confusion is a real risk, brand. Where it is not (`a reading temperature as Celsius vs Fahrenheit` in a rarely-confused call), skip it: a structure with no current benefit fails ENGINEERING-PHILOSOPHY §6.1.
- Branding is compile-time only. It disappears at runtime entirely. Never rely on it for security.

## `satisfies` and const assertions

Covered in `language-fundamentals.md` and repeated here because they are the two tools that remove the temptation to cast:

- `value as Type` — **overrides** the checker. Missing and excess properties are permitted if comparability passes. Avoid.
- `value satisfies Type` — **checks** while preserving the inferred type. Balances validation with literal preservation. Prefer.
- `value as const` — freezes widening. Correct for lookup tables.

## Why `as` is a lie

```ts
type ApiResponse = { readonly data: string[]; readonly next?: string };

const raw = await res.json();
const typed = raw as ApiResponse;              // the lie begins here

// What the compiler accepts that the runtime rejects:
const notAResponse = {} as ApiResponse;        // compiles; typed.data throws
const wrongShape = { data: "oops" } as unknown as ApiResponse;  // double-asserted, still lies
```

`as` performs a *comparability* check, which is substantially looser than assignability: an object literal cast to a type with required properties the literal lacks compiles. The double assertion (`as unknown as T`) exists precisely to bypass what little checking there is. Therefore:

1. Assert only where a real invariant exists that the compiler cannot see — a validated value whose type was erased by a library boundary, a branded-type constructor, a DOM query after an explicit presence check that TS cannot trace.
2. Each assertion carries a comment stating the invariant in one sentence. A cast without its invariant is indistinguishable from a guess (CODE-QUALITY §3).
3. Assertions never substitute for validation. `JSON.parse(x) as Config` parses nothing.

## The boundary pattern

The CODE-QUALITY §3 example, extended to a real boundary:

```ts
// Bad: two lies, no explanation
const user = payload.users[0] as User!;
const name: string = user.profile.name;

// Good: the invariant is stated and checked
function findUser(payload: SearchResponse, id: UserId): User | undefined {
  return payload.users.find((u) => u.id === id);
}

// Complete boundary: untrusted in, validated, typed out
const SearchResponseSchema: Validator<SearchResponse> = /* schema mirroring the contract */;

async function searchUsers(params: unknown): Promise<readonly User[]> {
  const parsed = SearchResponseSchema.parse(await validateParams(params));
  return parsed.users.map(findUserShaped);    // internal code now sees only checked shapes
}
```

The schema is the proof. The type is the documentation of what the proof produced. Neither is optional.

## Definite assignment and initialization

`strictPropertyInitialization` requires class properties to be assigned in the constructor or at declaration. Two escapes, both traps:

```ts
class Holder {
  value!: string;                  // definite assignment assertion: "trust me, it is assigned"
  late: string;                    // error: not definitely assigned

  constructor() {
    this.init();
  }
  private init() { this.value = "x"; }   // the compiler cannot see through the method call
}
```

Rules:

- Assign in the constructor body, directly, in the order a reader expects. Deferred assignment through methods defeats the check and reads as initialization it does not perform.
- `!` for initialization is an assertion, and belongs only with a comment stating where the assignment happens.
- Alternatively, type the property as possibly-absent (`value?: string`) and let the honest optionality stand — often the correct model.

## Lint enforcement

Compiler flags catch what the checker sees. The rest is enforced by lint:

- `@typescript-eslint/no-explicit-any` — every `any` in a diff is visible and reviewable.
- `@typescript-eslint/no-non-null-assertion` — `!` requires a disable comment (the justification, stated).
- `@typescript-eslint/no-floating-promises` — the async defect class (see `async-programming.md`), caught mechanically.
- `@typescript-eslint/consistent-type-imports` — `import type` discipline without manual review.
- `@typescript-eslint/no-unnecessary-type-assertion` — catches assertions the compiler has already made redundant, which are exactly the ones that rot into lies later.

Enable all of them on greenfield work. On existing code, add them as warnings, fix the backlog, then promote to errors — the same incremental landing as the strict flags.

## The assertion budget

A concrete review discipline: count the `as` and `!` in a diff. Each one must have:

1. A comment stating the invariant the compiler cannot see.
2. A location inside a boundary function (a parser, a branded-type constructor, a presence-checked DOM query) — not scattered through business logic.
3. A runtime consequence when the invariant fails — ideally the code throws rather than continuing on the lie.

Zero is the target for business logic. A handful in boundary code with comments is normal. Assertions with no comment are defects by CODE-QUALITY §3, regardless of count.

## Failure modes

- Running with `strict: false` and calling the codebase safe because "we don't use any."
- Disabling `noUncheckedIndexedAccess` after it surfaces a backlog, instead of fixing the backlog.
- `as unknown as T` as a routine conversion; the double hop is a deliberate bypass and should read like one.
- `@ts-expect-error` or `@ts-ignore` to clear a real error. `@ts-expect-error` is only correct in tests asserting a rejection (see `testing.md`), and must carry a comment.
- `exactOptionalPropertyTypes` blame: casting at the call site when the right fix is constructing the options object conditionally.
- Trusting a brand declared in one package and constructed by raw `as` in five others, which reintroduces exactly the mix-up the brand existed to prevent.