# TypeScript Language Fundamentals

Everyday modelling: the constructs you use in every file. Get these right and the exotic constructs are rarely needed.

## Interfaces vs type aliases

Both describe types. The choice is governed by capability, not taste, and then by codebase consistency.

| Need | Use |
|---|---|
| Object shapes that may be extended, implemented by classes, or merged across files | `interface` |
| Unions, intersections, tuples, mapped/conditional/derived types, function types, aliases of primitives | `type` |

```ts
// interface: a contract other things can extend and implement.
interface Repository {
  find(id: string): Promise<Entity | null>;
}
class PostgresRepository implements Repository { /* ... */ }

// type: a union, which interfaces cannot express.
type Shape =
  | { kind: "circle"; radius: number }
  | { kind: "rect"; width: number; height: number };
```

Rules:

- Pick one per concept and stay consistent. A codebase that models the same thing as an `interface` in one file and a `type` in the next is harder to read for zero gain.
- Declaration merging (`interface` only) is a real capability — and a real hazard. Use it deliberately for augmentation (e.g. extending a third-party type), never to build a type from scattered fragments.
- Performance nuance: for large object types, `extends`-chains of interfaces are checked with a faster path than intersections of object types. This matters only at pathological scale. Choose for readability.

## Union and intersection types

A union (`A | B`) means "one of" — the value is an `A` **or** a `B`. An intersection (`A & B`) means "both" — the value satisfies `A` **and** `B` simultaneously.

```ts
type Id = string | number;                 // either representation, never neither

type Timestamped = { readonly createdAt: string } & { readonly updatedAt: string };
```

Rules:

- Model optionality as a union with `undefined` or with `?` — not by trusting callers to include the field.
- Use unions for states a value can occupy; intersections to compose independent concerns (logging + persistence). An intersection of two object types that assign the same property differently produces `never` for that property, which surprises readers — prefer a single shape.
- Wide unions of primitives (`string | number | boolean | null`) are a smell: if "anything can come here," the parameter is `unknown` and needs a guard, not a documentation problem.

## Literal types and narrowing

A literal type is a specific value as a type: `"active" | "closed"`, `200`, `true`. Literals are how event names, statuses, tags, and modes are modelled without enums.

Narrowing is the compiler tracking which member of a union a value currently is. The guards, in order of everyday use:

```ts
// typeof — primitives only.
function toText(v: string | number) {
  return typeof v === "string" ? v.trim() : v.toFixed(2);
}

// in — property presence.
type Load = { kind: "loaded"; data: Item[] } | { kind: "loading"; progress: number };
function viewOf(load: Load) {
  return "data" in load ? load.data : load.progress;   // narrowed to the loaded member
}

// discriminant check — the same thing, more explicitly.
function label(load: Load) {
  switch (load.kind) {
    case "loaded": return `${load.data.length} items`;
    case "loading": return `${load.progress}%`;
  }
}

// user-defined type predicate — a guard with a contract.
function isItem(v: unknown): v is Item {
  return typeof v === "object" && v !== null && "id" in v && "name" in v;
}
```

Rules:

- Narrow with the discriminant as early as possible, then work with the narrowed type inside the branch. Checking `load.kind === "loaded"` in five places is five chances to get it wrong.
- Return-type predicates (`v is T`) are assertions in a function's clothing: the compiler trusts you. Every predicate body must actually prove the claim, or you have written a checked `as`. Prefer composing real checks (`typeof`, `in`, field checks) over reusing an untrusted cast inside a predicate.
- Truthiness narrows, but be precise: `if (str)` treats `""` as absent, which is wrong for strings where the empty string is a legitimate value. Compare explicitly (`str !== undefined`, `str.length > 0`).

## Optionality and nullability

Three distinct ideas, three distinct syntaxes:

| Idea | Syntax | Meaning |
|---|---|---|
| Property may be absent | `name?: string` | reading is `string \| undefined`; the key may not exist on the object |
| Value may be null | `name: string \| null` | the key exists and the value is explicitly null |
| Not null, asserted | `name!: string` | a claim, not a state |

Rules:

- `?` does not mean "either present-valid or absent." It means `T | undefined` — and with `exactOptionalPropertyTypes` enabled (see `type-safety.md`) you may not pass an explicit `undefined` where `?` is the modifier. Design constructors or update payloads accordingly.
- Absent and null are different states. Pick one convention per codebase. `undefined` for "not set yet," `null` for "explicitly set to nothing" (a database row with a nullable column) — then hold it.
- `!` is a lie with a signature. It belongs exactly where a provable invariant exists and the compiler cannot see it, with a comment stating the invariant (CODE-QUALITY §3). Otherwise: `?? default`, an early return, or a guard.
- `readonly` on a property means the property cannot be reassigned *through this type*. It is a compile-time discipline, not a deep freeze, and not a runtime guarantee.

## Function signatures

The signature is the contract. State it completely.

```ts
// Bad: two positional booleans, and the return omits the failure.
function load(id: string, fresh: boolean, quiet: boolean): User

// Good: options object beyond two arguments, honest union return.
type LoadOptions = { readonly forceFresh?: boolean; readonly quiet?: boolean };
function load(id: UserId, options: LoadOptions = {}): Promise<User | UserNotFound>
```

Rules:

- Three or fewer positional parameters (CODE-QUALITY §4.1). Beyond that, take an options object with named optional fields.
- Return types are explicit on exported functions; inferred inside a module where the body is the documentation.
- Prefer readonly parameters for arrays and objects you do not mutate. `readonly string[]` accepts both mutable and readonly arrays; `string[]` rejects readonly ones — the narrower parameter is more reusable.
- Function-type syntax: `(a: string) => number` for callbacks; a named `type` alias for signatures that appear in more than one place. Do not write `Function` or `object` (see `anti-patterns.md`).
- Overloads are for genuine call-shape differences. Two overloads plus a rest parameter is a sign to use a union parameter and internal narrowing.

## `as const`, `satisfies`, and inference control

```ts
const ROUTES = { home: "/", settings: "/settings" } as const;
//   ^ readonly { readonly home: "/"; readonly settings: "/settings" }

const config = { port: 3000, debug: true } satisfies Config;
//   ^ checks against Config, keeps the inferred literal-widened shape

const bad = { port: 3000 } as Config;      // cast: no checking of extra/missing shape
```

Rules:

- `as const` freezes widening: values become literal types, objects and arrays become deeply readonly. Use it for lookup tables, fixed option lists, and anything indexed by literal keys.
- `satisfies` verifies a value against a type *without* discarding inference. It is the correct tool for "check this against the contract but keep the precise shape." Never use `as` for that job.
- `as const` is an assertion only in the technical sense; it constrains inference rather than overriding the checker. It is exempt from the assertion budget.

## Records, tuples, and readonly collections

- `Record<K, V>` is the indexed-object workhorse. Constrain `K` (`Record<"a" | "b", number>`), or use it unchecked (`Record<string, number>`) only when the key set is genuinely open — and remember `noUncheckedIndexedAccess` then makes reads `number | undefined` for a good reason.
- Tuples fix positions: `readonly [string, number]` for a name/count pair. Variadic tuples and named tuple members exist; use them sparingly, where positions are a real invariant.
- Prefer `readonly` arrays in signatures; convert to mutable deliberately at the point of mutation: `const working = [...frozen]`.

## Optional chaining and nullish coalescing

```ts
const name = user?.profile?.name ?? "(unnamed)";   // stops at the first null/undefined
const first = rows?.at(0);                         // rows may be undefined

// Each operator is exact about what it checks:
user?.name            // undefined if user is null/undefined, else user.name
user.name ?? "anon"   // replaces only null/undefined — "" survives
user.name || "anon"   // replaces every falsy value — "" becomes "anon"
user!.name            // a claim: the compiler's null check is overridden
```

Rules:

- `?.` short-circuits the **whole chain** (`a?.b.c` does not evaluate `.c` when `a` is nullish) — it is laziness with exact semantics, not a runtime try/catch.
- Use `??` when the replacement targets absence; `||` when it targets falsy. Mixing them up turns `0`, `false`, and `""` into "not set."
- Optional chaining composes with calls (`fn?.(arg)`) and indexing (`obj?.[key]`), which removes most historical needs for casts at lookup sites.
- Never chain `?.` to paper over a type that should be exact. If five optional hops are needed to read a field, the model is wrong — flatten it or split the boundary type.

## Assertion functions

A type predicate narrows the argument at the call site. An assertion function additionally tells the compiler "after I return, this holds":

```ts
function assertDefined<T>(value: T, message = "value unexpectedly absent"): asserts value is NonNullable<T> {
  if (value === null || value === undefined) throw new Error(message);
}

function process(maybe: string | undefined) {
  assertDefined(maybe, "config missing");      // after this line, `maybe` is string
  return maybe.trim();                          // no cast, no !, no null check
}
```

Rules:

- Assertion functions must genuinely throw on failure, or every "assertion" is a lie the compiler believes.
- Prefer returning a guard (`function isUser(v: unknown): v is User`) when the caller may continue with a fallback; prefer an assertion function when the absence is unrecoverable at the call site.
- Wrap predicates from schema libraries (`schema.isValid(v)`-style APIs) rather than re-implementing checks — one validation mechanism, one source of truth.

## Function and event types

```ts
// A signature that appears more than once gets a name:
type Predicate<T> = (value: T, index: number, array: readonly T[]) => boolean;

// Event payloads as discriminated unions, not loose strings:
type AppEvent =
  | { readonly type: "route-change"; readonly path: string }
  | { readonly type: "session-expired"; readonly reason: "timeout" | "revoked" }
  | { readonly type: "cart-updated"; readonly itemCount: number };

function dispatch(event: AppEvent): void {
  switch (event.type) {
    case "route-change": router.push(event.path); break;
    case "session-expired": logout(event.reason); break;
    case "cart-updated": setBadge(event.itemCount); break;
  }
}
```

Rules:

- A function type alias earns its place at two or more call sites (CODE-QUALITY §2 reuse rule), and its parameter names are documentation.
- Never `Function` for a callback signature — it erases the contract (see `anti-patterns.md`).

## Type naming conventions

- Types and interfaces: `PascalCase`, singular nouns (`Order`, `OrderLine`).
- Status/event literals: lowercase quoted strings (`"pending"`, `"cart-updated"`).
- Suffix for boundary variants: `Dto`/`Request`/`Response` for wire shapes, or a `wire`/`domain` namespace (`modules-and-architecture.md`).
- Generic parameter names: `T` for a lone element; meaningful names (`TEntity`, `TError`) when two or more parameters exist.
- One term per concept across the codebase (CODE-QUALITY §2). `User`, `Customer`, `Account` are not three names for one thing.

## Failure modes

- Modelling states as one type with four optional fields, losing the mutual exclusivity a union gives you for free.
- Using `in` on a union whose members both declare the property — it narrows by presence, not by the discriminant; use the discriminant.
- Annotating every local variable. The annotations drift when the value changes; inference does not.
- `as` in place of narrowing, then wondering why a `null` reaches line three.
- `Record<string, any>` as an escape hatch for "some object." That is `unknown` plus a guard, and you have written `any` with extra steps.