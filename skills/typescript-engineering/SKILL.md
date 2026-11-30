---
name: typescript-engineering
description: TypeScript language and type-system engineering — strict configuration, type safety, generics, async typing, module boundaries, and error representation. Load when writing or reviewing any TypeScript file, changing tsconfig, designing type contracts, or deciding whether a type-level construct is justified.
---

# TypeScript Engineering

## 1. Skill identity and objective

This skill makes you a competent TypeScript engineer: someone who uses the type system to make code correct and readable, and who never uses it to make code look correct. The type system is a design tool and a compile-time proof mechanism. It is not a runtime guarantee, not a substitute for validation, and not a place to perform metaprogramming that no reader can follow.

The objective is code where the compiler has been told the truth, where the boundaries are explicit, and where a reader can learn the shape of the data by reading the types.

Authority: `RULEBOOK/CODE-QUALITY.md` §3 governs type safety in this project and this skill is its language-specific layer. Where a rule here is more specific on TypeScript, it governs that subject. Where it contradicts CODE-QUALITY on a general matter, CODE-QUALITY wins and you raise the conflict. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6, §2.7, and §3 govern every type-level structure: each one must earn its keep.

## 2. Activation conditions

Load this skill when any of the following is true:

- You are writing, reviewing, or refactoring `.ts` or `.tsx` files.
- You are creating or changing `tsconfig.json` or any compiler flag.
- You are designing a contract between modules, services, or components (DTOs, request/response types, domain types).
- You are deciding between `any`, `unknown`, a cast, and a runtime validator.
- You are writing a generic utility and need to decide whether it is justified.
- You are modelling asynchronous code — promises, cancellation, error propagation — in TypeScript.
- You are adding a dependency for typing, validation, or test-time type assertions.

Do not load it for a file with no TypeScript content, or to re-derive framework patterns that belong to `skills/frontend/references/typescript.md`.

## 3. Engineering principles

1. **The compiler is a proof checker, not a validator.** A type is a claim about the program. Every `as` and `any` is a claim you have not proven. Treat them as defects until justified in a comment.
2. **A `.ts` file is not automatically type-safe.** Extension does not confer safety. `as`, `any` at a boundary, `JSON.parse`, and `fetch` responses all produce values the compiler believes but nothing has verified.
3. **Types describe; they do not enforce.** Untrusted data — HTTP bodies, query strings, files, environment variables, `localStorage`, third-party responses — is validated at runtime with a schema. Types then describe the validated shape.
4. **Correctness over expressiveness.** A type that requires a paragraph to explain is worse than a plain function signature with a doc comment. Mapped and conditional types are tools of last resort at application level.
5. **Duplication is cheaper than the wrong abstraction** (ENGINEERING-PHILOSOPHY §2.6). Two similar interfaces are readable. One over-parameterised generic that almost fits both is permanent damage.
6. **Never invent an API, a flag, or a version behaviour.** If you have not verified a tsconfig option exists under the project's TypeScript version, mark it unverified and check (PROBLEM-SOLVING §5).

## 4. Domain-specific technical requirements

- Read and honour the project's `tsconfig.json` before writing code. Understand `strict`, `noUncheckedIndexedAccess`, `exactOptionalPropertyTypes`, `module`, `moduleResolution`, and `verbatimModuleSyntax` before assuming how the compiler behaves.
- Enable the full `strict` family on greenfield work. Loosening `strict` flags is a decision you report, not a convenience you take (see `references/type-safety.md` for when a relaxation is legitimately justified).
- Every external input crosses a boundary through a runtime validator (Zod, Valibot, ArkType, or a hand-written guard). TypeScript types never validate an incoming HTTP request, a query parameter, a file, or persisted JSON.
- Discriminated unions for mutually exclusive states; exhaustive switches with a `never` check so adding a variant is a compile error.
- Explicit types at module boundaries: exported functions, the public surface of a package, API client contracts. Inferred types inside function bodies.
- Domain types over ambiguous primitives at boundaries: `UserId` over bare `string` where the distinction prevents a real defect.
- No `any` outside a narrowly defined, commented boundary. No non-null assertions without a stated invariant.

## 5. Decision-making guidance

| Situation | Decision |
|---|---|
| Receiving untrusted data | `unknown` + runtime validation + narrowing. Never `any`, never a raw cast. |
| Generic needed for one type | Not a generic. Write the concrete signature. |
| A cast would make it compile | Find the real reason the compiler is right. Fix the data or the type; cast only with a comment stating the invariant. |
| `interface` or `type`? | Either, unless you need declaration merging, `extends` chains (interface) or unions/conditionals/tuples (`type`). Do not mix both for one concept in one codebase. |
| `enum` or string-literal union? | Union of literals by default. `enum` only when a real namespace/object value is needed (see `references/performance.md`). |
| Inferred return type or explicit? | Inferred for internal functions; explicit on every exported boundary where the contract is load-bearing. |
| Type-level computation growing past a few lines | Stop. Write a plain function with a doc comment. The reader cost has already exceeded the benefit. |
| Same contract needed on both ends of an API | Define it once in a shared package/module owned by the server. Never hand-copy it. |

## 6. Native language/framework capabilities

Use the language before reaching for a library. TypeScript ships everything needed for ordinary work:

- **Narrowing:** type guards, `in`, `typeof`/`instanceof`, discriminated unions, user-defined type predicates (`x is T`), assertion functions (`asserts x is T`).
- **Model:** unions/intersections, literal types, tuples, optionality (`?` and `| undefined`), `readonly` modifiers, branded/opaque types by hand.
- **Derivation:** `Partial`, `Pick`, `Omit`, `Required`, `Readonly`, `Record`, `Exclude`, `Extract`, `NonNullable`, `ReturnType`, `Parameters`, `Awaited`, `satisfies`, `as const`.
- **Modules:** `import type`, `export type`, isolatedModules-friendly syntax, path aliases from tsconfig.

Add a dependency only when CODE-QUALITY §6 is satisfied. Runtime validation libraries are the accepted case: they replace hand-written parsing at every boundary, are maintained, and their cost is justified by the number of untrusted inputs.

## 7. Recommended implementation patterns

1. **Validate at the edge, then trust inside.** Parse at the boundary into a domain type; every internal function takes the parsed type and re-validates nothing (CODE-QUALITY §5.1 "repeated validation").
2. **Make illegal states unrepresentable.** Model load/error/success as a discriminated union, not as three optional fields that can be combined in eight wrong ways.
3. **One contract, one owner.** API types live next to the code that produces them and are imported by the consumer. See `references/modules-and-architecture.md`.
4. **Typed errors as values where callers must handle them** — a `Result` type or a typed error class hierarchy, decided deliberately per module (see `references/error-handling.md`).
5. **Prove the boundary with a type test** (`expect-type`, `expectTypeOf`, `tsd`) when the contract is machine-checkable and worth pinning. See `references/testing.md`.
6. **Constrain, don't cast.** Use generic constraints, `satisfies`, and inference sites to let the compiler derive the type instead of announcing it.

## 8. Anti-patterns

- `any` as a temporary fix that becomes permanent — every `any` disables checking for everything it touches.
- Assertion chains: `payload as HttpResponse as ApiResponse as Order` — three unproven claims stacked into one.
- Non-null `!` to silence the compiler instead of handling the absent case.
- `enum` where a union of literals communicates the requirement.
- Generic utilities with four type parameters where a concrete function reads better.
- The same API contract copy-pasted between client and server, drifting on the next change.
- `JSON.parse(...) as Config` — the compiler believes a string that never saw a validator.
- Index signatures (`Record<string, T>`, `[key: string]: any`) used as an escape hatch for unknown shapes.

## 9. Good and bad examples

```ts
// Bad: a .ts file that is not type-safe.
async function loadUser(id: string) {
  const res = await fetch(`/api/users/${id}`);
  const user = (await res.json()) as User;          // lie: nothing validated the shape
  const name: string = user.profile.name;           // second lie: profile may be absent
  return name;
}

// Good: unknown at the boundary, validation before trust.
type User = { readonly id: string; readonly profile: { readonly name: string } };

const UserSchema: Validator<User> = /* schema that mirrors the contract */;

async function loadUser(id: string): Promise<string> {
  const res = await fetch(`/api/users/${id}`);
  if (!res.ok) throw new UserLoadError(id, res.status);
  const unknownBody: unknown = await res.json();
  const user = UserSchema.parse(unknownBody);       // verified, then trusted
  return user.profile.name;
}
```

```ts
// Bad: eight states, three of them nonsense, no exhaustiveness.
type Job = {
  status: "idle" | "running" | "done" | "failed";
  result?: Item[];
  error?: string;
  progress?: number;
};

// Good: mutually exclusive states; the compiler enforces the difference.
type Job =
  | { readonly state: "idle" }
  | { readonly state: "running"; readonly progress: number }
  | { readonly state: "done"; readonly result: readonly Item[] }
  | { readonly state: "failed"; readonly error: string };

function render(job: Job): string {
  switch (job.state) {
    case "idle": return "Not started";
    case "running": return `${job.progress}%`;
    case "done": return `${job.result.length} items`;
    case "failed": return job.error;
    default: {
      const exhaustive: never = job;   // adding a variant breaks the build here
      return exhaustive;
    }
  }
}
```

```ts
// Bad: a generic that exists for exactly one type.
function first<T>(items: Promise<T>[]): Promise<T | undefined> {
  return Promise.race(items).then((value) => value);
}

// Good: the honest signature, no type parameter to maintain.
function first(ids: Promise<string>[]): Promise<string | undefined> { /* ... */ }
```

## 10. Performance considerations

TypeScript costs nothing at runtime. The costs are compile time, reader comprehension, and the temptation to micro-optimise type-level code. Do not trade correctness for type-check speed. Do avoid: deeply recursive conditional types (compiler depth limits), sprawling mapped-type chains over huge unions, and `const enum` (see `references/performance.md`). Measure application performance at runtime; the type system is not the hot path.

## 11. Security considerations

- Types are not authorization and not validation. A `User` type does not mean the caller is allowed to see the user. Authorization is checked server-side (RULEBOOK/SECURITY §3).
- Every boundary input is validated before use: request bodies, query strings, headers you depend on, cookies, files, environment variables, `localStorage`, third-party responses (RULEBOOK/SECURITY §4).
- Never echo internal error detail to a client; typed does not mean safe to expose (RULEBOOK/SECURITY §11).
- Branded types are documentation, not enforcement — a `Password` brand stops a human mixing it up, and does nothing at runtime.

## 12. Testing expectations

- Run `tsc --noEmit` (or the project's typecheck script) as a build gate. A green typecheck is the minimum, never the proof.
- Pin boundary contracts with type-level tests where the contract is stable and machine-checkable (`expect-type`, `expectTypeOf`, `tsd`). See `references/testing.md`.
- Unit tests exercise behaviour at runtime, including the failure paths the types claim to model. Types prove the shapes line up; tests prove the code works.
- Use `// @ts-expect-error` to assert that invalid input is rejected at compile time — with a comment saying why the rejection matters.

## 13. Related skills

- `skills/javascript-engineering/` — the runtime underneath every `.ts` file. Scope, closures, the event loop, promises, modules, and the platform are JavaScript's, and TypeScript does not change them.
- `skills/frontend/references/typescript.md` — TypeScript in framework context (React props, generics in components, typing hooks and events). CODE-QUALITY §7 also routes there; this skill owns the language itself.
- `skills/frontend/references/react.md` — component patterns the types plug into.
- `skills/backend/references/typescript-backends.md`, `skills/backend/references/api-design.md`, `skills/backend/references/validation.md` — API contracts, validation strategy, and error shape on the server.
- `skills/testing/references/unit-testing.md` — runtime test strategy.
- `RULEBOOK/CODE-QUALITY.md` — §3 (type safety), §4 (implementation quality), §5 (bloat). This skill enforces them in TypeScript.
- `RULEBOOK/ENGINEERING-PHILOSOPHY.md` — §2.6 (duplication vs abstraction), §3 (anti-overengineering). Every generic and every type alias is a structure that must earn its keep.

## 14. Required reference documents

| Reference | What it provides | Read it when |
|---|---|---|
| `references/core.md` | The entry map: type-system model, the ten hard requirements, the "`.ts` is not type-safe" argument, and canonical URLs | First, and whenever deciding whether this skill governs a question |
| `references/language-fundamentals.md` | Interfaces vs type aliases, function signatures, unions/intersections, narrowing, optionality | Writing everyday types or choosing a modelling construct |
| `references/type-safety.md` | The `strict` family, `noUncheckedIndexedAccess`, `exactOptionalPropertyTypes`, `readonly`, branded types, `satisfies`, `as const`, why `as` is a lie | Changing tsconfig, tempted to cast, defining a boundary |
| `references/advanced-types.md` | Mapped, conditional, template-literal types, `infer`, distributivity, recursion limits — with real utility-type signatures | Writing a utility type or reviewing one someone else wrote |
| `references/generics-and-inference.md` | When a generic earns its place, inference sites, variance, the "generic used once" anti-pattern | Deciding whether to parameterise a function |
| `references/async-programming.md` | Promise typing, `all` vs `allSettled` vs sequential, cancellation, floating promises, async iteration | Typing any asynchronous code |
| `references/modules-and-architecture.md` | ESM vs CJS, `import type`, barrels, cycles, DTO vs domain types, monorepo boundaries | Structuring modules or sharing types across a boundary |
| `references/error-handling.md` | Typed errors, result types vs exceptions, `cause`, exhaustiveness with `never` | Deciding how a module reports failure |
| `references/performance.md` | What types cost vs save, const enums, type-level recursion, validation cost at runtime | Reaching for a type-level trick for speed |
| `references/testing.md` | Type tests (`expect-type`/`tsd`), typing fixtures, test-double typing | Pinning a boundary contract in CI |
| `references/anti-patterns.md` | The full catalogue with code for each failure | Reviewing a diff, or before merging anything non-trivial |

## 15. Completion and quality criteria

A TypeScript change is complete when:

- [ ] `tsc --noEmit` passes with the project's configured strictness; no `any`, unjustified `as`, or `!` remains (CODE-QUALITY §8).
- [ ] Every boundary input is validated at runtime, and the validation result is typed `unknown` before it is parsed.
- [ ] Exported signatures are explicit and honest about null/undefined/failure.
- [ ] Mutually exclusive states are discriminated unions with exhaustive switches.
- [ ] Every generic, mapped type, and conditional type in the diff can be justified in one sentence against ENGINEERING-PHILOSOPHY §6.1.
- [ ] The shared API contract exists once, in one owner, imported by both ends.
- [ ] Type-level or runtime tests exist for anything the contract claims to guarantee.
- [ ] Nothing was shipped claiming verification that did not run (CORE §6.1).