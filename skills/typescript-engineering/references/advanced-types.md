# Advanced Types

Mapped types, conditional types, template-literal types, and `infer`. These are load-bearing tools for library authors and boundary contracts. At application level they are a last resort: a type that needs this machinery usually communicates its requirement worse than a plain function and a doc comment (requirement 5, `references/core.md`). Read this file to understand what you are reading — and to know when to write it.

## Mapped types

A mapped type transforms the properties of an existing type: "take every key of `T`, and produce a new type whose properties are the old values, optionally modified."

```ts
type Mapped<T> = { [K in keyof T]: NewValue };
```

The `in keyof T` clause is one iteration per property of `T`. Inside the mapping you have access to `K` (the key) and `T[K]` (the value), and the modifiers `readonly` and `?` — which can be added or stripped with `+`/`-`.

### The real signatures

```ts
type Partial<T> = { [P in keyof T]?: T[P] };
type Required<T> = { [P in keyof T]-?: T[P] };
type Readonly<T> = { readonly [P in keyof T]: T[P] };
type Pick<T, K extends keyof T> = { [P in K]: T[P] };
type Record<K extends keyof any, T> = { [P in K]: T };
type Omit<T, K extends keyof any> = Pick<T, Exclude<keyof T, K>>;
```

`Omit` is mapped-type composition: it filters the keys with `Exclude`, then Picks the survivors. That is the house style — derive from the existing utilities rather than hand-writing a new one.

### Two explained from first principles

**`Pick<T, K>`.** The job: from a large type, produce a smaller type containing exactly the keys `K`, with their original value types. Naively, a human would copy the fields:

```ts
type UserSummary = { id: string; name: string };             // hand-copied, will drift
```

`Pick` says: do not copy. For each key `P` in `K`, look up `T[P]` — the value type that key had in `T` — and use it unchanged:

```ts
type Pick<T, K extends keyof T> = { [P in K]: T[P] };

type UserSummary = Pick<User, "id" | "name">;
//   ^ { id: string; name: string } — derived, not copied
```

Three things make this work. `K extends keyof T` constrains `K` to actual keys, so `Pick<User, "emial">` is a compile error rather than an empty object. The `[P in K]` clause iterates over the *keys of the union `K`*, not the keys of `T` — which is why the output has exactly the picked keys. And `T[P]` is an indexed access: the value type at that key. When `User` gains a `lastLogin` field, `UserSummary` is unchanged because it named its keys; when `User.email` changes type, `Pick<User, "email">` changes with it. Drift becomes impossible in the direction that matters.

**`Exclude<T, U>`.** The job: from the union `T`, remove the members assignable to `U`. This one needs conditional types, so here is the one-line version and the mechanism is covered next:

```ts
type Exclude<T, U> = T extends U ? never : T;
```

One property of conditional types makes this work on unions: **distributivity**. When the checked type is a bare type parameter, the conditional type distributes over each member of the union separately. `Exclude<"a" | "b" | "c", "a">` is evaluated as `("a" extends "a" ? never : "a") | ("b" extends "a" ? never : "b") | ("c" extends "a" ? never : "c")` — which is `never | "b" | "c"`, and `never` vanishes from unions. Removing a union member is, mechanically, replacing it with `never`.

### Reading mapped types with modifiers

```ts
type Draft<T> = { [P in keyof T]?: T[P] };            // every key optional
type RequiredAll<T> = { [P in keyof T]-?: T[P] };     // optionality stripped
type Mutables<T> = { -readonly [P in keyof T]: T[P] }; // readonly stripped

// Key remapping: rename while transforming, and filter with never.
type GettersOnly<T> = {
  [K in keyof T as K extends `get${string}` ? K : never]: T[K];
};
```

Key remapping (`as` clauses) is powerful and unreadable at a glance. It earns its place in generated-type machinery and nowhere else.

## Conditional types

The type-level `if`:

```ts
type Is<T, U> = T extends U ? "yes" : "no";
```

Rules that govern behaviour:

1. **Distributivity** (covered above): a bare type parameter on the left distributes over unions. Wrap it to prevent distribution: `[T] extends [U] ? ... : ...`.
2. **`never` on the checked position** evaluates to `never` overall (the empty union absorbs everything).
3. **The false branch is often where the work is**; nested conditionals are read right-to-left and become unreadable past one level of nesting.

### The real signatures

```ts
type Exclude<T, U> = T extends U ? never : T;
type Extract<T, U> = T extends U ? T : never;
type NonNullable<T> = T extends null | undefined ? never : T;

type ReturnType<T extends (...args: any) => any> = T extends (...args: any) => infer R ? R : never;
type Parameters<T extends (...args: any) => any> = T extends (...args: infer P) => any ? P : never;

type Awaited<T> =
  T extends null | undefined ? T :
  T extends object & { then(onfulfilled: infer F, ...args: never): any } ?
    F extends ((value: infer V, ...args: any) => any) ? Awaited<V> : never :
  T;
```

`Awaited`'s full shape varies across compiler versions (it landed in 4.5 and was refined since) — the essential behaviour is: recursively unwrap `PromiseLike` chains to the settled value type, leaving non-thenables untouched. Read your lib's definition before depending on edge cases; https://www.typescriptlang.org/docs/handbook/2/utility-types.html is the reference.

`ReturnType` and `Parameters` demonstrate the companion mechanism, `infer`.

## `infer`

`infer` introduces a type variable *inside* a conditional type's extends clause, to be matched and captured. It answers "what is the type at this position?" from the outside:

```ts
type ElementType<T> = T extends readonly (infer E)[] ? E : never;
type E = ElementType<string[]>;   // string

type ResolvedType<T> = T extends Promise<infer V> ? V : never;
type R = ResolvedType<Promise<number>>;   // number

type FirstParam<T> = T extends (first: infer F, ...rest: any[]) => any ? F : never;
type F = FirstParam<(id: string, count: number) => void>;   // string
```

Rules:

- `infer` is inference at a *specific position* — array element, promise payload, first parameter, return value. Each `infer` slot must be in a position the source type actually has, or the conditional falls to the false branch.
- Multiple `infer` slots capture multiple positions simultaneously. That is the mechanism behind tuple destructuring of function signatures.
- An `infer` that can match nothing produces `unknown` in that slot; guard with a false branch rather than assuming.

## Template-literal types

Types-level string construction and matching:

```ts
type Route = `/${string}`;
type Method = "get" | "post";
type Endpoint = `${Method} /api/${string}`;        // "get /api/..." | "post /api/..."

// Intrinsic helpers work on string types:
type Prop = `on${Capitalize<"click">}`;            // "onClick"
type Quiet = Uncapitalize<"Submit">;               // "submit"

// Parsing with infer, the "match a pattern" direction:
type EventName<T extends string> = T extends `on${infer Rest}` ? Rest : never;
type N = EventName<"onSubmit">;                    // "Submit"
```

Rules:

- Template-literal types are exact and case-sensitive. They shine for route tables, event-name maps, CSS-property names, and typed `querySelector` argument helpers.
- The `infer` pattern direction (`... extends \`prefix${infer Rest}${suffix}\``) is parsing. It is fragile: any runtime string that fails to match falls to the false branch. Use it to constrain known vocabularies, not to parse untrusted strings.
- Unions inside templates distribute and can explode combinatorially. `${A | B}${C | D}` over large unions is a compile-time bomb — check the cost before shipping it.

## Distributivity, demonstrated and controlled

```ts
type ToArray<T> = T extends unknown ? T[] : never;
type A = ToArray<string | number>;     // string[] | number[]   — distributed

type ToArrayNonDist<T> = [T] extends [unknown] ? T[] : never;
type B = ToArrayNonDist<string | number>;   // (string | number)[]  — not distributed
```

The `[T] extends [U]` tuple-wrapping idiom is the standard way to stop distribution when you want the union treated as a whole. It looks like a hack because it is one; comment it when you use it.

## Recursion and compiler limits

Conditional and mapped types can recurse (`ElementType` above unwraps one level; nesting arrays needs tail recursion on the conditional result). The compiler guards against runaway instantiation:

- Error 2589, *"Type instantiation is excessively deep and possibly infinite"* — you built an infinite or near-infinite type. The fix is a depth limit (`Depth extends [any, ...Depth[]]` counter pattern), a flatten step, or a simpler type.
- Error 1338, *"'infer' declarations are only permitted in the 'extends' clause of a conditional type"* — an `infer` outside a conditional's extends clause. (TS 2580 is the unrelated "Cannot find name" diagnostic — do not cite it for this.)
- Inference depth and instantiation count are finite and version-dependent. A type-level loop that type-checks slowly is a compile-time cost paid by every engineer on every build — treat it as a performance defect (`performance.md`).

```ts
// The depth-counter idiom: recursion that always terminates.
type Flatten<T extends readonly unknown[], Depth extends readonly unknown[] = []> =
  Depth["length"] extends 8 ? T :
  T extends readonly (infer E extends readonly unknown[])[]
    ? Flatten<E, [...Depth, unknown]>
    : T;
```

Prefer the non-recursive formulation when one exists (variadic tuple types cover many "unwrap" cases without counters).

## Variance annotations

Variance annotations (`in`/`out`, TS 4.7+) tell the compiler to *check* how a type parameter is used, instead of inferring it:

```ts
// out T: the parameter appears only in read positions — covariant.
type Getter<out T> = () => T;
// in T: only write positions — contravariant.
type Setter<in T> = (value: T) => void;

// If the annotation is violated by the class, it is a compile error —
// that is the point: the author's variance intent is checked, not assumed.
class Producer<out T> {
  produce(): T { throw new Error("unimplemented"); }
  consume(_value: T) { /* ... */ }   // error: T used in a write position under `out`
}
```

Rules:

- Library code with a published API: annotate. The compiler then rejects the accidental widening/narrowing breaks.
- Application code: skip them. Every parameter you write is used correctly by construction, and the annotations add syntax the reader must interpret.
- The underlying principle (read wide, produce precise) matters everywhere, annotations or not.

## Overloads vs conditional types

Two ways to express "different input shapes produce different output shapes." Overloads enumerate; conditional types compute:

```ts
// Overloads: two concrete call shapes, the implementation handles both.
function read(source: "cache"): CacheEntry;
function read(source: "db"): Promise<Row>;
function read(source: "cache" | "db") { /* ... */ }

// Conditional type: the relationship is computed at the call site.
type ReadResult<S> = S extends "cache" ? CacheEntry : Row;
function readGeneric<S extends "cache" | "db">(source: S): S extends "cache" ? CacheEntry : Promise<Row> {
  /* ... */
}
```

Choose overloads when the set of shapes is fixed and small and the implementation branches per shape; conditional types when the mapping is a pure function of the input type and the list is open. Never both for the same function. And never the conditional route for two shapes — that is an overload, written hard.

## Worked composition: one real utility

The full pattern: a boundary needs a "parse a field, keep the rest" operation used at several call sites. The composition-first version:

```ts
/** Replace the type of one key while preserving every other key's type.
 *  Used by every domain-patching function in this package; if it changes, they all change. */
type WithKey<T, K extends keyof T, V> = Omit<T, K> & { readonly [P in K]: V };
```

- Built from `Omit` and a single-property mapped type, with one `&` — not a fresh hand-written traversal of `keyof T`.
- One constrained parameter, one meaningful parameter, both binding at the call site.
- Used at several real call sites (the rule for extraction — ENGINEERING-PHILOSOPHY §2.6), documented with the "if it changes" reason.
- Pinned with a type test (`testing.md`) because its whole value is the relationship it claims:

```ts
type Product = { readonly id: string; readonly priceCents: number; readonly note: string };
expectTypeOf<WithKey<Product, "priceCents", string>>().toEqualTypeOf<{
  readonly id: string; readonly note: string; readonly priceCents: string;
}>();
```

If this utility had one call site, the code would instead be the three-line concrete version. That is the whole discipline: the machinery arrives with the second case, not in anticipation of it.

## Failure modes

- Writing a conditional type where a union of named types would be read instantly.
- Nested conditionals three deep in the false branch of another conditional. No one reviews this correctly, including you in a month.
- Utility types re-implemented by hand instead of composed (`Partial<Pick<T, ...>>` beats a fresh mapped type).
- `infer` in a position that silently never matches, so the type is `never` at every call site and the code appears untyped.
- Template-literal unions over large string unions; build times become the project's main cost.
- `Record<string, ...>` used to model known keys. It is an escape hatch that also relaxes `noPropertyAccessFromIndexSignature` and turns every typo into a silent `undefined`.