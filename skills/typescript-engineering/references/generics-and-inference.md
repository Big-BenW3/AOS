# Generics and Inference

A type parameter is a hole the compiler fills from the call site. Generics exist for exactly one reason: **to preserve a relationship between types that a concrete signature would erase.** Everything else — configuration, reuse, aesthetics — is a misuse that costs the reader and the compiler.

Handbook reference: https://www.typescriptlang.org/docs/handbook/2/generics.html

## What a generic buys

Without a generic, a relationship is lost:

```ts
// No generic: the caller's connection between input and output is erased.
function parse(raw: unknown): unknown { /* ... */ }
const config = parse(text) as Config;    // the caller must re-assert the relationship

// With a generic: the relationship travels with the value.
function parse<T>(raw: string, decoder: Decoder<T>): T {
  return decoder.decode(raw);            // the compiler derives T from decoder
}
const config = parse(text, ConfigDecoder);   // config: Config
```

The test for a generic: **does a call-site argument, or the return type's consumer, bind to the parameter?** If nothing binds, the parameter is decoration.

## When a generic earns its place

Earned:

- The function relates input and output types: `map`, `filter`, `find` (`T[] → T`), `JSON` round-trips with a decoder, `first`/`last` on tuples.
- A container holds one element type and exposes it: `Result<T, E>`, `Box<T>`, a repository over `Entity`.
- A helper composes functions or validators where the parameter type flows through multiple arguments: `pipe`, `compose`, `satisfies`-style builders.
- The parameter solves a genuine pull request in your backlog — there are two real call sites with two real types, and the alternative is copy-paste with drift.

Not earned:

- One type at one call site. `function wrap<T>(v: T): Box<T>` used once with `T = string` is `function wrap(v: string): Box<string>` with ceremony.
- "Readability": `<T>` on a signature whose body does not mention `T`.
- Escape: a parameter eliminates a compile error you cannot explain. That error is the message; generics do not refute it.
- Documentation: `<T>` is not a comment. If the reader needs prose, write prose.

```ts
// Generic used once — the anti-pattern.
function first<T>(rows: T[]): T | undefined {
  return rows[0];
}
const top = first<string>(sorted);      // annotation only; explicit type argument

// The honest version, when there is exactly one row type.
function firstRow(rows: readonly Row[]): Row | undefined {
  return rows[0];
}
```

Note the second version is also *better typed* under `noUncheckedIndexedAccess` reasoning: it is small, and its `Row` is the type the team reviews. The generic buys nothing the concrete version does not already give.

## Inference sites and how the compiler fills holes

The compiler infers from where the parameter appears:

1. **Direct parameter position** — strongest. `identity<T>(v: T): T` infers from the argument.
2. **Inside a structure** — inference digs into object and array types. `pair<T>(a: T, b: T): [T, T]` infers `T` as the best common supertype; pass `("a", 1)` and `T` becomes `string | number` (a union inference, not an error — know this before you rely on it).
3. **Return position only** — not inferable from arguments. The caller must annotate, which is friction: prefer binding through a parameter (the decoder pattern above).
4. **Constrained positions** — `K extends keyof T` infers from the *object* argument, not the key: `pick<T, K extends keyof T>(obj: T, keys: K[])`.
5. **Default type arguments** — `<T = unknown>` supplies a fallback for sites that do not infer. Defaults silently mask missing bindings; use them where a sensible default exists, not to paper over an unbound parameter.

Explicit type arguments (`first<string>(rows)`) are a smell: if the compiler needs to be told what the argument type is, the call site does not actually communicate through the parameter. Occasionally correct (disambiguation, higher-order functions). Default to inference.

## Constraints

`extends` constrains a parameter to the types that support the operations the body performs:

```ts
// Unconstrained: the body cannot do anything with T.
function stringify<T>(v: T): string { return String(v); }   // fine, T unused

// Constrained: the constraint is the contract with the body.
function total<T extends { readonly amount: number }>(rows: readonly T[]): number {
  return rows.reduce((sum, r) => sum + r.amount, 0);
}
```

Rules:

- The constraint states what the body requires. If you find yourself writing `T extends any`, the function is not generic.
- Constrain at the narrowest level that permits the body. `keyof U` beats `string | number | symbol`; `unknown[]` beats `readonly unknown[]` unless you need immutability signalling.
- Constraints are checked at the call site against the *inferred* argument. A violation is a compiler error, which is the point: generic misuse becomes a build failure rather than a runtime surprise.

## Variance

Variance describes how subtyping between instantiations follows subtyping between parameters:

- **Covariant** (read positions): `Box<Dog>` is assignable to `Box<Animal>` when `Dog extends Animal`. Arrays are covariant in their element type in TypeScript's unsound-but-pragmatic checking.
- **Contravariant** (write positions): a function taking `Animal` is assignable where a function taking `Dog` is expected.
- **Invariant** (both): mutable containers must match exactly.

Practical consequences in TypeScript:

```ts
type Getter<out T> = () => T;      // variance annotations (TS 4.7+) exist for this

// Covariance on read positions is allowed (unsound but pragmatic):
const dogs: Dog[] = [];
const animals: Animal[] = dogs;    // fine: Dog[] is assignable to Animal[]

// The unsoundness it permits, and the reason read-only signature parameters win:
animals.push(new Cat());           // legal per the type — cats now live in `dogs`
```

You rarely need `in`/`out` annotations. They matter when you write a library and want the compiler to *check* your variance intent instead of assuming it. At application level, covariance explains why `readonly` array parameters accept more callers, which is the reusable lesson: **prefer contravariant inputs (wide) and covariant outputs (precise).**

## Generics vs overloads

Overloads describe a fixed set of call shapes; generics describe a family parameterised by the input. Choose by which is true:

```ts
// Overloads: two concrete call shapes, unrelated logic per shape.
function parse(input: string): Config;
function parse(input: URL): Config;
function parse(input: string | URL): Config {
  return parseImpl(input instanceof URL ? input.href : input);
}

// Generic: one relationship, arbitrary element types.
function groupBy<T, K extends PropertyKey>(rows: readonly T[], key: (r: T) => K): Map<K, T[]> {
  /* ... */
}
```

Rules:

- Overloads are documentation; the implementation signature must cover them and the overload list must be readable. Three overloads is already a lot — past that, narrow with a union parameter and internal checks.
- Never use overloads to fake a generic. If the second shape differs only in a type, the generic was the answer.
- Generic + constraint is usually cleaner than overload + assertion. Reach for overloads when the *runtime* behaviour genuinely differs per shape, not when the types differ.

## Generic utilities: write them last

Application code rarely needs them. When you do:

- Compose the built-ins (`Partial`, `Pick`, `Omit`, `ReturnType`) before writing a new one (see `advanced-types.md`).
- One type parameter, constrained, binding through a parameter. Two parameters maximum for utilities used in more than a handful of places.
- A doc comment with one usage example. An undocumented utility is a private language, and the next engineer will avoid or misuse it.
- A type test (`testing.md`) under CI. Utilities are checked code, not comments.

```ts
/** Extract the resolved payload type from a response-shaped type: { data: T } → T.
 *  Used by every API client module; if this changes, all clients change together. */
type Payload<T> = T extends { readonly data: infer D } ? D : never;
```

## Generic classes, interfaces, and factories

The same discipline extends to types:

```ts
// Earned: one container, one element type, exposed.
type Result<T, E = DomainError> =
  | { readonly ok: true; readonly value: T }
  | { readonly ok: false; readonly error: E };

function ok<T, E = DomainError>(value: T): Result<T, E> { return { ok: true, value }; }
function fail<T, E = DomainError>(error: E): Result<T, E> { return { ok: false, error }; }

// Not earned: an interface generic over nothing it mentions.
interface Identifiable<T> { id: string }          // T unused — a plain interface is the honest type
```

Rules:

- A generic class exposes the parameter in its members. A parameter that appears only in the constructor and is never read is a smell.
- Generic interfaces that exist to "allow future implementations" with one implementer are the factory anti-pattern (ENGINEERING-PHILOSOPHY §2.6, §5.1).
- Default type arguments on the error parameter (`E = DomainError`) are the right use of defaults: a real, sensible default that call sites may override.

## When inference fails gracefully

```ts
// Inference works from a value:
const rows = groupBy(events, (e) => e.type);     // Map<EventType, Event[]>

// Inference fails when the information exists only in a return annotation or later code:
const parsed = parse();                          // T has no inference site — the caller must annotate
```

When inference cannot bind, the alternatives in order: add an inference site (a parameter or a validator carrying the type), give the parameter a default, or accept an explicit type argument at one call site. What you never do: make the parameter `<T = unknown>` in a function whose whole purpose is producing a `T`.

## Constraints vs unions: a sharper rule

`function save<T extends Entity>(e: T)` and `function save(e: Entity)` differ in one way: the generic lets the caller's exact type flow through to the return. If the return is also `Entity`, the generic is pure overhead:

```ts
// Generic adds nothing — return is the same whether T is Dog or Animal.
function identify<T extends Animal>(a: T): string { return a.id; }

// Generic earns its place — the return carries the input type.
function clone<T extends Animal>(a: T): T { return structuredClone(a); }
```

Test: **does the parameter's specific type survive to the output?** Yes → generic. No → plain parameter.

## Review checklist for generics

Applied to any diff adding a type parameter:

- [ ] Does a call-site argument bind to the parameter? If no: delete the generic.
- [ ] Is the parameter used in the body, the parameters, and the return? If only the annotations: delete it.
- [ ] Is the constraint the narrowest one that permits the body?
- [ ] Are explicit type arguments at the call sites avoidable?
- [ ] Does the utility have a one-usage doc comment and a type test?
- [ ] Would a concrete signature, with a doc comment, say the same thing in fewer words?

## Failure modes

- `<T>` on a function whose body never mentions `T` — decoration, not generality.
- Explicit type arguments at call sites, which signal the parameter is not binding where the value flows.
- Constraint creep: `T extends Record<string, unknown> & { id: string } & Partial<...>` — the constraint re-implements a type already available, and now the error messages cite a paragraph.
- A generic that silently infers `never` at one call site because an inference site matched nothing.
- Writing a utility type when a concrete function with an options object was the requirement (ENGINEERING-PHILOSOPHY §2.6, §6.1).
- Using `any` inside the generic body to "make it compile" — you have erased the relationship the generic existed to preserve.