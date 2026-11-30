# Modules

ESM vs CommonJS, export style, live bindings, cycles, dynamic import, top-level await, `import.meta`, and what module structure does to bundling. This is where browser, Node, and bundler runtimes disagree most, so know which one you ship to.

MDN Modules guide: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide/Modules

## ESM vs CommonJS

| | ESM (`import`/`export`) | CommonJS (`require`/`module.exports`) |
|---|---|---|
| File marker | `.mjs`, or `"type": "module"` in `package.json` | `.cjs`, or `"type": "commonjs"`/absent |
| Load time | Async (compiled module record, evaluated in order) | Synchronous, on first `require` |
| Exports | Static, analysable, live bindings | A mutable `exports` object, dynamic |
| `this` at top level | `undefined` | `module.exports` |
| Where | Browsers, Node 12+, all bundlers | Node default, much of the legacy ecosystem |
| Top-level await | Supported (in modules) | Not available |

Rules:

- **Default to ESM** in all new code. Named exports are static (the runtime and bundler can see every dependency), the syntax has one meaning, and TypeScript type-checks the boundaries cleanly.
- **CommonJS interop is a defined shape, and it is not free.** In Node, `import x from "cjs-pkg"` gives the `module.exports` value as `x`; `import { a } from "cjs-pkg"` works when `module.exports` is an object with `a` (the CJS-named-export detection is heuristic — verify what the package actually exports). In the other direction, `const { a } = require("esm-pkg")` throws (`require` of ESM landed only in the newest Node versions — version-dependent, check the floor).
- Never mix styles in one file. A `.js` project using ESM everywhere; a `.cjs` file is all-`require`. Mixed files are a syntax error waiting for a build.
- `"type": "module"` in `package.json` flips the default for every `.js` file in the package — a deliberate project-level decision, agreed once, never per-file.

## Default vs named exports

```js
// Named: explicit, renameable, enumerable, tree-shakeable, one canonical name per thing.
export function parseConfig(raw) { /* ... */ }
export const DEFAULTS = { retries: 3 };
import { parseConfig, DEFAULTS } from "./config.js";

// Default: one per module, imported under any name, invisible to static analysis of usage.
export default class Server { /* ... */ }
import Server from "./server.js";

// Both in one file for a class + helpers is common; keep it deliberate.
```

Rules:

- Prefer **named exports** everywhere. Reasons: renaming at the import site is supported without surprises, dead code is provable (tree-shaking), and a refactor that renames a function updates all imports through the export name instead of through whatever alias each importer chose.
- Default export where the module has exactly one obvious subject (a class, a component, a plugin). Otherwise: named.
- **Never `export default { ... }` of an object bag** "for convenience" — it defeats static analysis, prevents tree-shaking, and gives importers a name of their choosing, so the same thing is called three names in one codebase (CODE-QUALITY §2 naming).

## Live bindings

ESM imports are live views of the exporting module's bindings, not snapshots taken at import time:

```js
// counter.js
export let count = 0;
export function increment() { count += 1; }

// main.js
import { count, increment } from "./counter.js";
count;         // 0
increment();
count;         // 1 — the same binding, read live
```

Rules:

- An imported binding cannot be reassigned by the importer (SyntaxError). Only the exporting module mutates it. This is what makes modules share state without callback plumbing — and why module-level mutables are a decision, not a convenience (a shared mutable across an app is the "uncontrolled mutable state" anti-pattern).
- In CJS there is no live binding: `const { count } = require(...)` copies the value at require time. Code "working" because it copied exactly once and never changed again is a time bomb. Migrate or copy deliberately at each use.
- Live bindings are read at each use — including inside loops that run after another module mutated the value. Closing over an import means reading the current value later, not the import-time value (see `closures-and-scope.md` capture semantics).

## Cyclic modules

ESM permits import cycles; evaluation is well-defined and *sometimes works*:

- Modules are evaluated in depth-first order of imports. When a cycle is entered, the partially-evaluated module's bindings exist but are uninitialised (the temporal dead zone).
- Reading a `let`/`const` binding before its module finishes evaluating throws a **ReferenceError**. Reading a hoisted `function` declaration in that window works — which is the only reason many cycles "work".
- CJS cycles read `undefined` instead of throwing, which is worse: silent.

```js
// a.js                            // b.js
import { b } from "./b.js";        import { a } from "./a.js";
export const a = "a";              export const b = a + "b";   // ReferenceError: a not yet initialised
```

Rules:

- Break the cycle by extracting the shared binding into a third module that neither depends on. The cycle is a boundary in the wrong place, and every cycle you keep is a module-order dependency your maintainers must hold in their heads.
- A cycle through a barrel file is the accidental kind — see the SKILL's guidance: import from the file that owns the definition, not the directory index.
- `import type` cycles in TypeScript are erased and harmless; runtime cycles are not.

## Dynamic `import()`

`import(specifier)` loads a module at runtime and returns a promise resolving to its namespace:

```js
// Route-level / feature-level code splitting — the standard pattern.
button.addEventListener("click", async () => {
  const { renderEditor } = await import("./editor.js");
  renderEditor(container);
});

// Conditional platform code without a top-level dependency.
const { parse } = process?.versions?.node
  ? await import("node:fs")
  : await import("./browser-fs.js");
```

Rules:

- The promise rejects on load failure (404, syntax error) — handle it; a failed chunk load is a user-visible failure, not a console warning.
- Dynamic import in CJS works and is the interop path for loading ESM from CJS; the reverse (`require` of ESM) is version-dependent and unavailable on older Node.
- Do not use dynamic import as a general dependency-hiding device: a static import states the dependency; a dynamic one hides it in a string. Use it for genuine laziness (code splitting, optional platform backends).
- Default-export interop: `(await import("./x.js")).default` — one extra property access. Named exports need no unwrapping. Never assume which shape a package has; check.

## Top-level await

Available in ESM (browsers, Node 12+ with modules). It blocks the module's consumers until it settles — the whole import graph becomes async when one module awaits at the top level.

Legitimate uses: configuration loading, a single connection/initialisation that every consumer genuinely needs (a CLI entry, a server bootstrap). Anything else: make the module export a promise and let consumers `await` deliberately. A library utility module with top-level await turns every import of that utility into an async import, and that decision is invisible at the call site.

## `import.meta`

The per-module metadata object — available only in ESM:

```js
import.meta.url;                 // "file:///app/src/module.js" — the module's own URL
const here = new URL(".", import.meta.url);      // resolve paths relative to this module
const data = await readFile(new URL("./data.json", import.meta.url));
```

Rules:

- `import.meta.url` + `new URL(relative, import.meta.url)` is the portable way to resolve files next to the current module, in both browsers and Node. `__dirname`/`__filename` are CommonJS-only; `import.meta.dirname`/`filename` are Node-only additions — check the version floor before relying on either.
- `import.meta.resolve(specifier)` resolves a specifier without loading it (verify runtime support).
- Bundlers substitute/analyse `import.meta.url` at build time; do not assume its runtime string when the code is bundled.

## Tree-shaking implications

Dead-code elimination needs static structure:

- **Named exports + no side effects at module scope** → shakeable. `export *` re-export chains are analysable by modern bundlers but add resolution work; barrel files still cost startup and create cycles.
- **A side effect at module scope** (anything that runs on import: a `fetch`, a `console.log`, a state mutation) marks the module as used whenever anything imports it. Keep modules side-effect-free; move side effects into an explicitly-called `init()`.
- **`package.json` `sideEffects: false`** is a promise to the bundler. Marking a module with real side effects as side-effect-free is a production bug; verify before adding the field.
- **Dynamic `import()`** creates a separate chunk: the right tool for genuinely lazy code, the wrong tool for hiding dependencies from analysis.

## Migration: CommonJS → ESM

Do it per package, in one commit set, with the runtime floor checked first: Node 12+ supports ESM natively; older supported runtimes pin the decision. The mechanical steps: rename to `.mjs` (or add `"type": "module"`), replace `require` with `import`, `module.exports` with `export`, `__dirname` with `import.meta`-derived paths, and callback-style `fs` calls with `fs/promises`. Verify the toolchain (Babel/TS config, Jest/Vitest ESM mode) before flipping — the syntax is the easy part.

## The `exports` map

A package's public surface is its `package.json` `exports` field, not its file layout:

```json
{
  "type": "module",
  "exports": {
    ".": { "types": "./dist/index.d.ts", "import": "./dist/index.js", "default": "./dist/index.cjs" },
    "./package.json": "./package.json"
  }
}
```

Rules:

- Conditional exports (`import`/`require`/`types`) let one package ship both formats and correct types per consumer. The runtime picks by its own loader; the condition order is the spec's, not yours.
- Omitting `"exports"` leaves deep imports (`pkg/lib/x`) available forever — an unversioned API. Adding `exports` is the deliberate act of defining the surface, and it *breaks* any consumer importing deep paths; do it in a major version.
- The `types` condition first, per convention: consumers running TypeScript resolve declarations before the runtime file.
- `"files"` controls what npm publishes; `exports` controls what importers may use. Both matter; neither replaces the other.

## Module evaluation order and side effects

Modules evaluate once, depth-first along the import graph, at the time of the first import:

- Module-level code runs **exactly once** per process/context. A "one-time" initialisation at module scope is genuinely one-time — which becomes a bug the moment the same module is evaluated twice (two bundles with duplicate copies of a package, a dynamic import of a module already in the graph).
- Keep module evaluation side-effect free where the platform allows: no network, no state mutation, no timers at module scope. Export an `init()` and let the entry point call it. This makes tree-shaking, testing, and reasoning about order possible.
- When side effects exist, declare them in `package.json` (`sideEffects: [...]` naming the files) so bundlers keep them — marking a side-effectful module as side-effect-free deletes it from a production bundle.
- Logger instances and configuration objects are the classic side-effect traps: create them in a factory and inject, or freeze a validated configuration object that carries no behaviour.

## Failure modes

- `module.exports = ...` in a `.js` file inside a `"type": "module"` package: ReferenceError at runtime, and nothing at type-check time if `skipLibCheck`/loose config hid it.
- Deep `import { x } from "pkg/lib/internal/file"` — bypassing the package's public entry, then breaking on the next minor release.
- Import cycles discovered as "sometimes the value is undefined," depending on which module the entry imported first.
- Dynamic import without a rejection path: a failed chunk load produces an unhandled rejection with no user-visible behaviour.
- `export default` of a mutable object bag, imported under three different names by three consumers (CODE-QUALITY §2 naming).