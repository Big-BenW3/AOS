# Performance

TypeScript types cost nothing at runtime and are not a performance tool. The genuine costs are compile time, reader comprehension, and the temptation to micro-optimise type-level code. The genuine savings are entire classes of runtime defect caught before execution. This file separates those, and covers the places where the type system *does* interact with performance honestly: enums vs unions, recursion limits, and validation cost at the boundary.

## What the type system costs and saves

**Costs nothing at runtime.** A `type`, an `interface`, and a generic parameter are erased by compilation. No wrapper object, no runtime check, no indirection survives — there is no "TypeScript overhead" to measure in production, and anyone profiling "TypeScript slowness" is profiling something else.

**Costs at:**

- **Compile time** — editor responsiveness and CI build duration. Deep conditional types and large mapped-type chains are the main offenders.
- **Reader time** — permanent, paid by everyone who touches the file. This is the cost that matters most, and it is invisible in every benchmark.

**Saves:** whole defect classes at compile time — null dereference, wrong-shape data at the boundary, non-exhaustive state handling. Correctness at scale is the performance property that matters (ENGINEERING-PHILOSOPHY §2.11); a `noUncheckedIndexedAccess` error is a defect removed from production, not a slowdown removed.

## Enums vs unions vs const enums

| Form | Runtime | Notes |
|---|---|---|
| String-literal union | Zero — erased | Default choice. Errors are readable, values are inspectable |
| `const enum` | Zero emitted output; inlined at each use | Cannot be faithfully transpiled by isolatedModules/transpile-only tools; ambient const enums are rejected under `isolatedModules` (error 2748); values cannot be iterated or serialised reliably |
| `enum` | Emits an object (`{A: 0, B: 1}` plus the reverse mapping) | Real cost, and the reverse mapping means `E[0]` and `E.A` both work — surprising for a union reader |

```ts
// Default: erased, inspectable, error messages name the exact value.
type Role = "admin" | "editor" | "viewer";

// The legitimate enum case: you need a runtime namespace of values.
enum LogLevel {
  Debug = "debug",
  Info = "info",
}
const label = LogLevel.Info;          // "info" — a value, iterable, serialisable
```

Rules:

- Prefer unions. The `enum` object is a structure that must earn its keep; most code never needs the runtime value, only the type.
- `const enum` is inlined at compile time and cannot survive isolated compilation. With `isolatedModules` or transpile-only pipelines, treat it as unavailable; with `verbatimModuleSyntax` and modern settings, verify before relying on it.
- Never choose an enum for "performance" of type-checking. It is not measurably faster and it emits runtime code a union does not.

## Type-level recursion and compile-time cost

Recursive conditional and mapped types are the one place where the type system can make a build genuinely slow:

- **Error 2589** ("excessively deep and possibly infinite") is the compiler refusing runaway instantiation. When you see it, the type is wrong, not slow.
- Union explosion: `` `${A|B}${C|D}` `` templates, `Exclude` over wide unions, deep `Pick`/`Omit` chains over large types. Each combination is an instantiation.
- Deeply nested object literals with contextual `as const` and `satisfies` can measurably slow inference.

Rules:

- Prefer the iterative formulation. Flatten with a fixed depth counter (the idiom in `advanced-types.md`) or restructure the type to need no recursion.
- Never introduce recursive machinery to save a runtime function. If the transformation runs once per startup, write the function and let it run.
- If a type-check takes seconds in CI, treat it as a performance defect and bisect it — the type system is not exempt from ENGINEERING-PHILOSOPHY §2.11, but the fix is a simpler type, not a faster computer.

## Validation cost at the boundary

Runtime validation is the one place where the *typing* strategy touches real application performance. A schema (Zod, Valibot, ArkType, or hand-written guards) runs on every request:

- **Parse once, at the edge.** Repeated validation of the same value at three layers is both a bloat defect (CODE-QUALITY §5.1) and a triple cost.
- **Compile the schema once.** Constructing or deriving a schema object inside a request handler rebuilds the validator on every call. Hoist it to module scope.
- **Measure before optimising.** A typical validator on a small payload is microseconds. A validator over a megabyte payload, or one invoked per item in a ten-thousand-row import, is where cost lives — and there the fix is batching or streaming, not abandoning validation.
- **Hand-written guards** (`typeof` + `in` + field checks) are the fastest option and are correct where the shape is small and stable. Reach for a schema library when the shape is large, changes often, or must be derived from one source of truth shared with the server.

```ts
// Slow: schema rebuilt per call.
function handler(body: unknown) {
  const schema = z.object({ /* ... */ });
  const data = schema.parse(body);        // compile cost, per request
  /* ... */
}

// Standard: one schema, compiled once.
const BodySchema = z.object({ /* ... */ });
function handler(body: unknown) {
  const data = BodySchema.parse(body);
}
```

Never remove validation to win milliseconds at a boundary. That trade converts a compile-time guarantee into an unforced runtime defect.

## Runtime costs of typing decisions

- **`readonly` arrays:** zero cost, pure typing.
- **Branded types:** zero cost — the brand is a phantom type, erased completely.
- **`satisfies`/`as const`:** compile-time only.
- **Interfaces vs type aliases:** no runtime difference; minor compile-time differences at pathological scale.
- **Class private fields (`#x`) vs `private`:** `private` is erased; `#x` emits real enforcement. Use `#x` only when runtime privacy is the requirement, and know it has a tiny cost and a browser-support floor.

## No micro-optimisation at the type level

- Do not restructure a union to shave compile time. If the compiler is slow, find the pathological type and simplify it, or split the project with project references.
- Do not replace a precise type with `any` "for performance." You have traded a compile-time guarantee for nothing measurable.
- Do not add runtime code to help the type system (sentinel values, wrapper objects with a tag field) unless the runtime genuinely needs the tag. The `kind` field of a discriminated union is a real runtime field — it earns its keep when the data is real, and is dead weight when invented for the compiler.

## Type-checking performance: project references

When a monorepo's `tsc` run grows past the point of patience, the fix is structure, not `skipLibCheck`:

```json
{
  "compilerOptions": {
    "composite": true,                 // each project emits declaration metadata
    "incremental": true                // re-checks only what changed
  }
}
```

```json
// packages/api/tsconfig.json — builds as a project others reference
{
  "extends": "../../tsconfig.base.json",
  "compilerOptions": { "composite": true }
}
```

```json
// apps/web/tsconfig.json — references, not paths-through-source
{
  "references": [{ "path": "../../packages/api" }]
}
```

Rules:

- Project boundaries (`references`) are also module boundaries (`modules-and-architecture.md`) — the graph you check incrementally is the graph you ship.
- `skipLibCheck` skips `.d.ts` checking. It is a legitimate speed flag for third-party types you do not control, and a mistake on your own generated declarations — those are checked exactly when the generator changes.
- Prefer the language-server-aware setup (editors already check incrementally); CI should type-check changed projects, then the full graph on the main branch.

## Editor responsiveness

The editor runs the same checker. Common causes of a slow editor: one enormous union or mapped type in scope, whole-package `import *` (dragons every file into the inference graph), and recursive conditionals. The fix pattern is the same as CI: find the pathological type and simplify it. Do not "fix" it by loosening strictness — that trades a permanent correctness loss for a temporary speed win.

## Structural decisions that cost at runtime

The honest list of type-level choices with a real runtime consequence:

| Type-level choice | Runtime consequence |
|---|---|
| `enum` | Emits an object (real allocation, real code) |
| `const enum` | Emits nothing, but breaks isolated transpilation |
| Class `#private` field | Real enforcement, tiny cost, browser floor |
| `Symbol` registry keys | One global registry entry per well-known symbol use |
| Discriminated union with a `kind` field | The `kind` field exists at runtime — justified only if the data is real |

Everything else in this file is compile-time only. When a runtime cost exists, ask whether the runtime needs the field; never add one purely to satisfy a type.

## No micro-optimisation at the type level, restated

Two rules cover every case:

1. **Do not make the type system do runtime work.** Sentinels, wrapper objects, and validation moved into types buy compile-time neatness at runtime cost and no safety.
2. **Do not make the runtime do the type system's work.** Boxing values into classes "for typing" adds allocation and allocation-tracking to no benefit. The invariant should live in the type; when enforcement is needed, it belongs at the boundary validator.

## The honest cost table

| Construct | Compile-time | Runtime | Verdict |
|---|---|---|---|
| `type`/`interface` | negligible | erased | free |
| Generic parameter | inference cost | erased | free |
| Union of literals | negligible | erased | free |
| `readonly` | negligible | erased | free |
| Branded type | one phantom field | erased | free |
| `satisfies`/`as const` | check cost | erased | free |
| `enum` | object + namespace emit | real allocation | charge it against the entry cost |
| `const enum` | inlining, isolatedModules conflicts | none emitted | use only with a verified toolchain |
| Deep conditional/mapped recursion | real, sometimes severe | none | charge it against every build, forever |
| Runtime validator | none | per-call parse | charge once per boundary, never in the hot path |

The only two rows that matter for performance decisions are the last two. The rest exist so that "types are slow" can be answered once, and so the genuinely expensive choices are visible.

## Failure modes

- Believing types slow down production code. They do not exist at runtime.
- Choosing `const enum` for a speed benefit that does not exist, then discovering isolatedModules cannot compile it.
- Building schemas inside hot functions — the compile step is the cost, repeated per call.
- Deep recursive types that make CI type-checking climb into minutes, defended as "clever."
- Dropping boundary validation as a performance optimisation without measuring the validator.
- Adding runtime discriminators or wrapper objects purely to satisfy the compiler.