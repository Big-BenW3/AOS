# Modules and Architecture

How TypeScript code is packaged and where type contracts live. The runtime semantics of modules — live bindings, cycles, hoisting — are JavaScript's, and are covered in `skills/javascript-engineering/references/modules.md`. This file is about the decisions TypeScript adds: type-only imports, boundary typing, and where a shared contract lives.

## ESM vs CommonJS

TypeScript compiles to whichever your `module`/`moduleResolution` settings target. Know which one your build emits, because interop rules and import syntax follow from it:

| Format | Import syntax | Config (typical) |
|---|---|---|
| ESM | `import x from "mod"`, `import type` available, top-level await allowed | `module: "esnext"`, `"nodenext"`, or `"preserve"` |
| CommonJS | same source syntax, `require` at runtime; dynamic `import()` stays a promise | `module: "commonjs"` |
| Bundler | same source syntax; resolution follows the bundler | `module: "preserve"` / `"esnext"` with `moduleResolution: "bundler"` (TS 5.0+) |

Rules:

- Never mix `require` and `import` in new ESM files. In `.ts` compiled to CJS, avoid `require` for local modules — the compiler rewrites `import` to `require` anyway; hand-written `require` skips type synthesis.
- `moduleResolution: "bundler"` and `"nodenext"` differ on file extensions, package exports, and `.js`-in-`import` conventions. Match the runtime you deploy to: Node backends use `nodenext` (explicit extensions), bundled apps use `bundler` (no extensions). This is a Level 2 decision; get it wrong and every import path changes.
- `verbatimModuleSyntax` (TS 5.0+) requires `import type` for type-only imports — verify it is compatible with your build pipeline (Babel/esbuild transpile-only paths ignore types entirely) before enabling.
- Version-dependent: flag names and defaults have moved across major TypeScript versions. Read the TSConfig reference (https://www.typescriptlang.org/tsconfig/) for the version in the project's lockfile before configuring.

## `import type` and type-only imports

```ts
import type { User } from "./contracts";            // erased at compile time
import { type Validator, validate } from "./types"; // mixed form, TS 4.5+

// Bad: a runtime import that pulls in type-only helpers.
import { UserHelper } from "./user-helper";         // runtime dependency on a types module
```

Rules:

- `import type` for anything used only as a type. It is not style — it removes a real runtime edge, it documents the dependency's kind, and under `verbatimModuleSyntax` or `isolatedModules` it is mandatory.
- With `verbatimModuleSyntax`, a plain `import` of a value used only in type position is a compile error. That error is the guard.
- Barrel files re-export types through a runtime module; that couples the type consumer to the runtime graph (see below).

## Barrel files and their cost

A barrel (`index.ts` re-exporting everything) imports the whole module graph whenever anything is imported from it. The costs are real and measurable:

```ts
// barrel: index.ts
export * from "./user";
export * from "./order";
export * from "./invoice";
// importing one function from "./user" can pull in the evaluation of all three
```

- **Cycle amplifier:** barrels create import cycles that would not exist file-to-file. A importing B, B's barrel importing A — now the evaluation order depends on which module loaded first.
- **Tree-shaking loss:** older patterns hurt dead-code elimination; modern bundlers handle named re-exports, but `export *` chains still obstruct analysis.
- **Startup cost:** a CLI or serverless entry importing one helper from a barrel can pay for the whole package's evaluation.

Rules:

- Default to importing from the file that owns the definition. Use a barrel only at a *package public surface* — one per package, deliberately curated.
- A barrel that re-exports everything (`export *`) widens the public API by accident. Curate: every name re-exported is a name you maintain.
- If you introduce a barrel, check for a resulting cycle before shipping it (below). Many barrels exist only to shorten import paths, which is not a benefit that survives scrutiny.

## Circular imports

Cycles are permitted by the ES module spec (live bindings make them work in many cases) and by CommonJS in a narrower set of cases. "Sometimes works" is the failure mode, not the feature:

```ts
// a.ts                                    // b.ts
import { b } from "./b";                   import { a } from "./a";
export function a() { return b + 1; }      export const b = a();   // TDZ error
```

- In ESM, a cycle initialises the second module first; accessing a not-yet-initialised binding throws a ReferenceError (temporal dead zone).
- In CJS, the partially-filled `exports` object is visible to the other module — you read `undefined` and discover it in production.

Rules:

- Extract the shared type or function into a third module that neither depends on. The cycle usually signals a boundary drawn in the wrong place.
- Enable a cycle detector in CI (eslint-plugin-import's `import/no-cycle`, or your build's analysis). Zero cycles is the standard.
- Type-only cycles are erased by `import type` and are usually harmless — mark them `import type` and move on.

## DTO vs domain types

Data crossing a boundary arrives in the shape the serializer produced; the domain wants the shape the logic needs. These are different types, and conflating them is the defect behind most frontend/backend drift.

```ts
// Wire type: what the API sends, including fields the client should not trust.
type UserDto = {
  readonly id: string;
  readonly createdAt: string;        // dates are strings on the wire
  readonly role: string;             // string until validated against the union
};

// Domain type: what the code consumes after parsing.
type User = {
  readonly id: UserId;               // branded
  readonly createdAt: Date;          // decoded
  readonly role: Role;               // narrowed union
};

function toDomain(dto: unknown): User {
  const parsed = UserSchema.parse(dto);       // validation lives here
  return { id: makeUserId(parsed.id), createdAt: new Date(parsed.createdAt), role: parsed.role };
}
```

Rules:

- Parsing functions (`toDomain`) sit at the boundary. Everything inside the codebase speaks the domain type and never re-checks what parsing proved (CODE-QUALITY §5.1 "repeated validation").
- Name the two shapes differently (`UserDto` vs `User`, or `wire`/`domain` namespaces). Identically named types in two modules is how drift hides.
- The wire type is owned by the server module (below); the domain type is owned by the consuming feature.

## One contract, one owner

Requirement 9: never define the same API contract twice. The shared definition lives where the data is produced — the backend package or a generated client — and both ends import it:

```ts
// shared/contracts/src/index.ts   (owned by the server; clients depend on it)
export type CreateOrderRequest = { readonly userId: UserId; readonly items: readonly LineItem[] };
export type CreateOrderResponse = { readonly orderId: OrderId } | { readonly error: CheckoutError };

// api-client imports it; the UI never re-declares the shape
import type { CreateOrderRequest } from "@acme/contracts";
```

Rules:

- Prefer a generated client from the server's schema (OpenAPI, tRPC, GraphQL codegen) over a hand-maintained handshake type. Generation makes drift a build failure; hand-copying makes it a production incident.
- A shared types-only package has no runtime code — it is erased, versioned with the server, and imported with `import type` by every consumer.
- If the contract must diverge (a legacy consumer), version it (`v1`, `v2` namespaces or separate types), never fork-and-mutate one copy.

## Package boundaries in a monorepo

- Dependencies flow one direction: `app → feature → domain → contracts`. Anything importing backwards is a cycle wearing a package name.
- A package's public surface is its `index.ts` (or `exports` map). Internal files import each other directly; the surface stays curated. Adding a name to the surface is an API decision — do it deliberately.
- Type-only packages cost nothing at runtime, which makes them safe boundaries; runtime packages that exist "to hold types" are a smell — put the types next to the code they describe.
- Cross-package imports must go through the public surface, never deep paths. Deep paths bypass the versioning contract and reintroduce the duplicate-definition problem at file level.

## Path aliases and resolution

`tsconfig` `paths` are compiler-only unless the bundler/runtime is configured to match. Keep one source of truth (the bundler config or the build tool); let tsconfig mirror it. An alias the runtime does not know resolves in the editor and fails in production — the worst possible order.

## Ambient declarations and `.d.ts` hygiene

A `.d.ts` file declares shapes without implementations. It exists to describe external reality: a JS library without types, a global injected by a host script, an environment variable namespace.

Rules:

- Prefer a real dependency's bundled types or `@types/*` over a hand-written declaration. A hand-written `.d.ts` for a maintained package is a permanent sync obligation nobody owns.
- Ambient globals (`declare const __CONFIG__: Config`) describe the host. Keep them in one `types/` directory with a comment naming the host that provides them, and validate at startup that the value exists — an ambient type is a claim about the host, not a guarantee.
- `declare module "x"` for untyped packages is acceptable; over-declaring it as `any` exports (`declare module "x";`) converts a typed import into `any` and the boundary check is gone. Declare the actual surface.
- Never declare types for code in your own project — the code has types; extracting them into `.d.ts` creates a second definition (requirement 9, at module level).

## Dependency direction

Type dependencies follow the same rules as runtime ones:

```
app → feature → domain → contracts        (allowed direction)
app → contracts                           (allowed: shared wire types)
domain → feature                          (a cycle wearing package names)
```

- Inversion is legitimate when a *domain* interface is implemented by an *infrastructure* module (the dependency edge points to the interface, the implementation is injected). It is illegitimate when a domain module imports a framework type "for convenience" — that couples the rule to the framework permanently.
- The rule of thumb from ENGINEERING-PHILOSOPHY §2.8: if a type makes another module editable (adding a field forces edits across packages), the boundary is decorative.

## Type-only dependencies

A `devDependencies` type package (`@types/react`) is erased at runtime but affects compilation. Versioning rule: the `@types/*` version tracks its library version. Mismatched pairs are a common build-breakage source — a type claim about a runtime that does not exist.

- `node_modules` type resolution: a package's `types`/`typings` field, an `index.d.ts`, or `@types/`. Understand which one is being used before trusting an import's type.
- `skipLibCheck` skips checking declaration files. Legitimate for third-party types you do not control; wrong for your own project's declarations (those are the ones your changes break).

## Failure modes

- Barrel file per directory, and an import cycle discovered only when the app fails to boot.
- `import { SomeType }` for something type-only under `verbatimModuleSyntax` — a build error that blocks CI on every unrelated change.
- The API response type declared in both `client/api.ts` and `server/routes.ts`, one of them updated.
- `moduleResolution` mismatched to the runtime: `bundler` in a Node service, extensions everywhere in a bundled app.
- Deep imports across package boundaries, bypassing the public surface and its versioning.
- `export *` from a package's index as its "API", which is whatever the internals happened to export.
- A shared types package that also ships runtime code, forcing every type consumer into the runtime graph.