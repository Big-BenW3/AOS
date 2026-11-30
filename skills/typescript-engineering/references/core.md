# TypeScript Engineering — Core Map

This is the entry reference for the `typescript-engineering` skill. Read it first. It establishes what the skill covers, when to load it, the mental model of the type system, the ten requirements that are never negotiable, and where the rest of the reference set lives.

## What this skill covers

TypeScript as a language and as an engineering practice:

- Strict configuration and how to reason about compiler flags.
- The type system: structural typing, inference, narrowing, generics, unions, literal types.
- Modelling: when an interface beats a type alias, when a union beats a class hierarchy, when `unknown` beats `any`.
- Type safety in practice: assertions, validation at boundaries, honest optionality.
- Asynchronous typing: promises, cancellation, iteration, error typing.
- Module and package boundaries: ESM/CJS, `import type`, DTO vs domain types, monorepo contracts.
- Errors: typed error classes, result types, exhaustiveness.
- What the type system costs and what it buys — both measured honestly.

It does not cover React component patterns, Next.js conventions, or Node server framework APIs. Those live in `skills/frontend/references/typescript.md`, `skills/frontend/references/react.md`, `skills/frontend/references/nextjs.md`, and `skills/backend/references/typescript-backends.md`. Those documents assume this one; they do not repeat it.

## When to load this skill

Load it, in full or by reference, whenever:

1. You are writing or reviewing TypeScript that crosses a boundary — an API client, a route handler, a shared package, a public export.
2. You are choosing between `any`, `unknown`, a cast, and a runtime validator.
3. You are creating or changing `tsconfig.json`.
4. You are writing a generic, a mapped type, or a conditional type and need to know whether it is justified.
5. A compile error is pushing you toward an assertion. That is exactly when the skill matters most.

Do not load it for framework mechanics with a TypeScript veneer — those belong to the framework skill.

## The type-system map

Four mechanisms do most of the work. Understand them and most of the catalogue becomes derivable.

### Structural typing

TypeScript compares types by shape, not by name. A value of type `{ id: string }` satisfies an interface `{ id: string }` regardless of where either was declared. Two consequences:

- Interfaces are contracts, not identities. Anything that satisfies the shape is acceptable, which is why **nominal types require branding** (`references/type-safety.md`).
- Accidental compatibility is real. Two structurally identical types are assignable to each other, which is fine for honest shapes and dangerous for domain types that happen to share a shape (`UserId` vs `OrderId`, both `string` at runtime, both `{ brand: "UserId" }` in type land).

### Inference

The compiler derives the type of every expression from its context: `const x = 5` is `number` (literal `5` only under `as const` or a literal-typed position). Inference is your default. Explicit annotations are earned — they are documentation at a boundary, or a correctness guard where inference would widen (`const ids: readonly string[] = []`).

### Narrowing

A union type is a set the compiler progressively shrinks: `typeof`, `instanceof`, `in`, discriminant checks, truthiness, user-defined guards (`x is T`), assertion functions (`asserts x is T`), and control-flow analysis. Correctness work is mostly "keep the value `unknown` until a guard has proven a shape, then let the compiler carry the proof forward."

### Generics

A type parameter is a hole the compiler fills from the call site. Generics preserve the relationship between input and output types. A generic with no call-site input to infer from — one used exactly once — is a concrete signature with extra syntax. `references/generics-and-inference.md` develops this.

## The ten requirements

These are hard rules. They appear across the reference set; they are stated here so no reference can be read in isolation and talk you out of one.

1. **Avoid `any` unless a narrowly defined, justified boundary requires it.** Each use is preceded by a comment stating why the compiler cannot see the invariant. `any` infects everything it touches: one `any` parameter erases checking of the entire function body.
2. **Prefer `unknown` when receiving untrusted values.** `unknown` is the honest type for "data from outside the program." Narrowing is the work; skipping it is a cast in disguise.
3. **Use runtime validation for external inputs.** TypeScript types do not validate incoming HTTP requests, query strings, files, environment variables, `localStorage` contents, or persisted JSON. Types describe the validated value; a schema verifies it. A `.ts` file is not automatically type-safe.
4. **Avoid unnecessary type assertions.** `as` overrides the compiler. Every one is a claim that needs a proof and a comment. `as const` and `satisfies` are not assertions and are exempt.
5. **Do not create complicated generic types when simple types communicate the requirement better.** A conditional type chain that takes five lines to state a rule a doc comment states in one sentence is a defect.
6. **Prefer inferred types when the inference is clear and accurate.** Explicit annotations on local variables and internal returns are noise unless they pin a contract or prevent widening.
7. **Establish explicit types at important application boundaries.** Exported functions, package public surfaces, API request/response contracts, event payloads. These are documentation readers depend on.
8. **Use discriminated unions for mutually exclusive states where they improve correctness.** When two optional fields cannot both be present, the type that permits it is wrong, not defensive.
9. **Avoid duplicate definitions of the same API contract across frontend and backend.** One definition, one owner (usually the server package), imported by both. Copies drift; drift becomes a production incident with a green typecheck.
10. **Understand the project's TypeScript configuration before changing compiler settings.** `strict`, `noUncheckedIndexedAccess`, `moduleResolution`, and `verbatimModuleSyntax` change what correct code looks like. Never flip a flag to make an error disappear without reading what it disables.

Each requirement is developed, with code, in `references/type-safety.md` and `references/anti-patterns.md`.

## A `.ts` file is not automatically type-safe

The single most expensive misconception in TypeScript engineering. A green compiler means "the claims in this file are consistent with the claims the compiler can see." It does not mean "the program is correct," because several ordinary constructs inject claims the compiler has never verified.

```ts
// All four of these produce values the compiler believes and nothing has checked.

const a = JSON.parse(raw) as Config;          // a string became Config by assertion
const b = (await fetch(url)).json() as User;  // the network became User by assertion
function handle(e: any) { /* e is now unchecked */ }
const c = document.querySelector(".app")!;    // absence became impossibility by !
```

- `as` does not convert. It silences. `x as T` succeeds for any `x` and `T` whose types overlap *enough to satisfy the compiler's comparability check*, which is far looser than assignability — `{} as User` compiles when `User` has required fields it does not have.
- `any` is a hole in the checker, not a rest stop. Everything downstream is unchecked and errors surface at runtime with a stack instead of a compiler message.
- `JSON.parse` returns `any`. Assigning it to a typed variable is the same assertion with extra steps.
- `fetch` responses are untyped by definition. `res.json()` is `any`/`Promise<any>` at the type level; the body is whatever the server sent, which today includes a migration that renamed a field.

The remedy is one discipline, applied everywhere: **`unknown` at the boundary, runtime validation, parsed type inside.** It costs a schema definition per boundary and buys the property the file extension falsely promised.

## Relationship to the rest of the system

- **`RULEBOOK/CODE-QUALITY.md`** is the authority on type safety as a quality matter (§3), on honest signatures (§3, §4), and on bloat (§5). This skill is its TypeScript implementation layer. CODE-QUALITY §7 also routes TypeScript readers to `skills/frontend/references/typescript.md`; that file covers framework-adjacent typing. This skill owns the language. Where this skill is more specific on the language, it governs its own subject (CODE-QUALITY §7, closing paragraph); where it would contradict CODE-QUALITY on a general matter, CODE-QUALITY governs and the conflict is raised.
- **`RULEBOOK/ENGINEERING-PHILOSOPHY.md`** governs every structure this skill might add. A generic, a utility type, a branded type, a validator wrapper: each must pass §6.1's three questions — what does it buy now, what does it cost permanently, is there a more direct route.
- **`RULEBOOK/SECURITY.md`** overrides any convenience here. Validation is a security control (§4), not a type-system nicety.
- **`skills/javascript-engineering/`** covers the runtime this compiles to. Scope, closures, the event loop, promise semantics, and module loading behave identically after compilation; TypeScript changes none of them. When a bug is about *when* code runs rather than *what shape data is*, that skill is the correct reference.
- **`skills/backend/references/validation.md`** covers the validation strategy at the service boundary; this skill covers the typing around it.

## Canonical references

- TypeScript Handbook: https://www.typescriptlang.org/docs/handbook/intro.html
- Everyday Types: https://www.typescriptlang.org/docs/handbook/2/everyday-types.html
- Generics: https://www.typescriptlang.org/docs/handbook/2/generics.html
- Narrowing: https://www.typescriptlang.org/docs/handbook/2/narrowing.html
- Utility Types: https://www.typescriptlang.org/docs/handbook/2/utility-types.html
- TSConfig Reference: https://www.typescriptlang.org/tsconfig/

Read the TSConfig reference for the exact semantics of a flag before enabling or disabling it. Handbook sections named here are developed file by file in this reference set.

## How to use this reference set

Load by task, not by breadth. The table routes the common questions:

| The question in front of you | Read |
|---|---|
| Is this `as` justified? | `type-safety.md` |
| Should this be a union, an interface, or a class? | `language-fundamentals.md` |
| Does this generic earn its place? | `generics-and-inference.md` |
| Do I need this mapped/conditional type? | `advanced-types.md` |
| How do I type this API call / cancellation / retry? | `async-programming.md` |
| Where does this shared contract live? | `modules-and-architecture.md` |
| How does this module report failure? | `error-handling.md` |
| Will this type slow the build? | `performance.md` |
| How do I pin this contract in CI? | `testing.md` |
| Is this diff acceptable? | `anti-patterns.md` |

Each reference ends with its own failure-mode list; the catalogue in `anti-patterns.md` is the review-grade version with code for every entry.

## The boundary checklist

The one pattern that turns a `.ts` file from unsafe into honest. Apply it at every edge:

```ts
// 1. The edge receives unknown — never pre-typed.
async function handleRequest(raw: unknown): Promise<Response> {
  // 2. Validate with a schema, once, whose output type IS the contract.
  const command = CreateOrderSchema.parse(raw);         // invalid input fails here, loudly
  // 3. Everything inside speaks the parsed type and re-validates nothing.
  const order = createOrder(command);                   // typed, trusted, cheap
  // 4. The response edge is typed the same way — no `as` on the way out either.
  return okResponse(order);
}
```

The four properties this buys, and nothing cheaper buys them: a malformed body cannot reach business logic (SECURITY §4); the shape stays in one schema, so client and server cannot drift (requirement 9); the error path exists by construction (the parse throws a typed error); and a reader learns the input contract by reading the schema, not by reading four `as` statements.

## Vocabulary

Terms used across the reference set, with the meaning each file gives them:

| Term | Meaning here |
|---|---|
| Narrowing | The compiler shrinking a union to one member via a check it can see |
| Assertion | `as` or `!` — an unproven claim that overrides the checker |
| Boundary | Any point where data crosses into or out of the program: HTTP, files, env, storage, IPC |
| Branding | A phantom type parameter making two same-shaped types incompatible |
| Discriminant | The literal-typed property that identifies a union member (`kind`, `status`, `type`) |
| DTO | Wire shape: what the serializer produced, owned by the producer |
| Domain type | The shape business logic consumes, produced by a parsed conversion |
| Inference site | A position in a signature from which the compiler derives a type argument |
| Honest signature | One whose return type includes every way the function can fail to produce a value |

## Failure modes

- Believing the file extension guarantees safety. It guarantees nothing; only validation does.
- Copying a tsconfig from a tutorial without knowing which of its flags the project actually relies on.
- Using `any` "just to get it compiling," then shipping it. Temporary `any` is permanent by default.
- Reaching for a conditional type where a function overload, or a plain function, says the same thing in three lines.
- Defining the API response type twice — once in the server package, once in the client — and trusting both copies.
- Loosening `strict` flags to make a boundary disappear instead of validating the boundary.
- Assuming this skill's rules survive compilation of `tsx` JSX or `erasableSyntaxOnly`-style transpilers: verify what your toolchain strips.