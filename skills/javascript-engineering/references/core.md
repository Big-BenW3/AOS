# JavaScript Engineering — Core Map

This is the entry reference for the `javascript-engineering` skill. Read it first. It establishes what the skill covers, when to load it, the runtime model that explains most JavaScript bugs, the platform-first doctrine, and where the rest of the reference set lives.

## What this skill covers

JavaScript as a language and as a runtime:

- The language: coercion, truthiness, equality, scope and closures, prototypes, `this`, references vs values, `Map`/`Set`, Symbols, property descriptors.
- Asynchrony: callbacks, promises, `async/await`, the event loop, microtask vs macrotask ordering, cancellation.
- Modules: ESM and CommonJS, live bindings, cycles, dynamic import, bundling implications.
- The browser runtime: DOM, events, observers, fetch, storage, the security model, `postMessage`.
- The Node runtime: the event loop in Node, streams and backpressure, `fs/promises`, workers, process lifecycle.
- Errors and the failure conventions of each mechanism.
- The doctrine that governs everything: **use JavaScript's native capabilities rather than adding a dependency to perform a trivial operation.**

It does not cover React, Next.js, Express, or DOM framework patterns. Those live in `skills/frontend/` and `skills/backend/`. It does cover the runtime those frameworks sit on top of, which is why bugs that look framework-shaped are often platform-shaped.

## When to load this skill

1. The code is plain JavaScript (no framework in sight): scripts, CLI tools, build configuration, automation, glue code.
2. The bug is about *when* things run: ordering, staleness, a value that arrived "late", a callback that fired twice, a memory growth curve.
3. A dependency is on the table for something that sounds small — ids, deep clone, deep equality, query strings, date formatting.
4. The work touches the DOM, fetch, storage, streams, workers, or the process lifecycle.
5. `this` or a closure is behaving in a way that cannot be read off the code.

Do not load it for component architecture or server framework design. Load it whenever the platform is the subject.

## The runtime model

Four facts explain most JavaScript behaviour. Everything else is detail.

**1. JavaScript is single-threaded per context, with a shared event loop.** One call stack, one loop, many queues. Nothing runs concurrently *within* a context: no preemption, no data races between two synchronous functions, and — the consequence that matters — nothing else happens while your function runs. A 300ms synchronous computation is 300ms of frozen page or stalled request handling.

**2. There are two task queues, and their priority differs.** Microtasks (promise jobs, `queueMicrotask`, mutation observers) drain completely before the next macrotask (timers, I/O callbacks, message events). A promise `.then` scheduled inside a timer callback runs before the next timer. This ordering is why "I set the state after the fetch, but the UI showed stale data" is an event-loop fact, not a framework bug. Full mechanics: `references/promises-and-event-loop.md`.

**3. Asynchrony is cooperative, not magical.** `async`/`await` is promise syntax. `await` suspends the function, returns control to the loop, and resumes it as a microtask. Nothing about a promise makes work faster; it makes waiting non-blocking, which is a different thing entirely. `await` inside a loop serialises — that is the semantics, not a bug.

**4. The host environment defines the available globals and the module format.** Browser, Node, Deno, and workers expose different globals (`window`, `process`, `fetch`, `crypto`) and different module systems. Code that hardcodes its host fails in the host it was not written for. Check the floor, label version-dependent behaviour (PROBLEM-SOLVING §5).

## The platform-first doctrine

The governing principle of this skill, restated because it is the one most often violated:

> Use JavaScript's native capabilities rather than adding a dependency to perform a trivial operation.

Every item below is a dependency the ecosystem has shipped thousands of times for functionality the runtime already provides:

| Commonly-added dependency | Native capability |
|---|---|
| `uuid` / `nanoid` | `crypto.randomUUID()`, `crypto.getRandomValues()` |
| `lodash.clonedeep` | `structuredClone()` |
| `isarray`, `is-plain-object` | `Array.isArray()`, `typeof` + `null` check |
| `query-string`, `qs` | `URL` + `URLSearchParams` |
| `left-pad`, `pad` | `String.prototype.padStart`/`padEnd` |
| `moment`, `dayjs` (often) | `Intl.DateTimeFormat`, `Intl.RelativeTimeFormat`, `Date` maths |
| `mkdirp`, `rimraf` | `fs.mkdir(path, { recursive: true })`, `fs.rm(path, { recursive: true })` |
| `node-fetch` | global `fetch` (Node 18+, browsers) |
| `array-flatten`, `flat` polyfills | `Array.prototype.flat`/`flatMap` |
| `object.omit`, `object.pick` | destructuring, spread, or 3 lines of code |
| `defineProperty` wrappers | `Object.defineProperty`, `Object.freeze`, `Object.hasOwn` |
| `lodash.get` | optional chaining (`?.`) and `??` |

The rule from CODE-QUALITY §6: before adding anything, ask whether the standard library does it correctly in reasonable lines. "Reasonable" covers the cases where the platform has no answer: deep equality (a real algorithm), debounce/throttle (a real abstraction), schema validation (a real discipline) — those are legitimate, maintained dependencies, and the table above is not a licence to hand-roll crypto or parsers.

### The doctrine in code

One small handler, written the way the ecosystem writes it and the way the platform allows it. The dependency-free version is shorter, has no transitive tree, and is not missing a feature the packages added.

```js
// BAD: four dependencies for work the runtime does natively.
import isArray from "isarray";
import merge from "lodash.merge";
import { v4 as uuid } from "uuid";
import queryString from "query-string";

function makeConfig(defaults, userOptions, params) {
  const id = uuid();
  const merged = merge({}, defaults, userOptions);
  return { id, tags: params.tags ? queryString.parse(params.tags) : [] };
}
```

```js
// GOOD: the platform, plus one dependency that earned its place.
import { randomUUID } from "node:crypto";

function makeConfig(defaults, userOptions, searchParams) {
  const merged = { ...defaults, ...userOptions };            // shallow merge — the actual requirement
  const tags = searchParams.getAll("tag");                   // URLSearchParams is the parser
  return { id: randomUUID(), tags };
}

// The four imported names became: Array.isArray, spread, crypto, and a URLSearchParams
// already constructed by the server framework. Zero new packages.
```

Three things the good version does not lose: the deep-merge case, where the payload genuinely nests and a real algorithm is required — use a maintained deep-equal/merge library and answer CODE-QUALITY §6; the uuid case, where `crypto.randomUUID` is available on Node 14.17+ and every modern browser (Node's own docs list it as added in v14.17.0 / v15.6.0, not 19) and is strictly better than the package; and the query-string case, where `URLSearchParams` handles encoding, repeated keys, and `+`/`%20` correctly, which most hand-splitting does not.

## How this skill relates to the rest of the system

- **`skills/typescript-engineering/`** is the typed layer above this language. Everything in this skill — the loop, the queues, closures, promise semantics — behaves identically after TypeScript compilation. TypeScript adds no runtime semantics and changes no event-loop behaviour. When a problem is about *what shape data is*, use the TypeScript skill; when it is about *when code runs*, use this one.
- **`RULEBOOK/CODE-QUALITY.md`** governs the quality of what you write. §4 (functions, errors, comments), §5 (bloat), §6 (dependencies — the platform-first doctrine is its §6 applied to JavaScript specifically).
- **`RULEBOOK/SECURITY.md`** overrides any convenience here. The browser's security model (§5: XSS and injection), the Node process's attack surface, storage, crypto: none of them are optional. `references/browser-runtime.md` carries the platform-specific interpretation of those rules.
- **`RULEBOOK/ENGINEERING-PHILOSOPHY.md`** §2.4 (pragmatism over fashion) is the reason the dependency table exists; §2.11 (performance awareness) is the reason loop-blocking is treated as a defect.

## Canonical references

- MDN JavaScript Guide: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide
- JavaScript Reference: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference
- Promises: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide/Using_promises
- Modules: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide/Modules
- React: https://react.dev/
- Next.js: https://nextjs.org/docs
- Node.js: https://nodejs.org/docs/latest/api/

MDN carries compatibility tables per feature — read them before depending on a method, and record the floor version in a comment when the floor is not obvious. Node docs carry the per-version module and API status.

## The reference set

| File | Contents |
|---|---|
| `language-fundamentals.md` | Coercion, truthiness, equality, primitives vs objects, `Object.freeze`, `structuredClone`, `Symbol`, `Map`/`Set`, getters and descriptors |
| `closures-and-scope.md` | Lexical scope, capture semantics, the loop-variable problem, closure memory retention, privacy patterns |
| `asynchronous-programming.md` | Callbacks → promises → async/await, error propagation, parallelism, cancellation, mixing conventions, `queueMicrotask` |
| `promises-and-event-loop.md` | Microtask vs macrotask, rendering timing, starvation, serial `await`, blocking, timers, yielding techniques |
| `modules.md` | ESM vs CommonJS, exports style, live bindings, cycles, dynamic import, top-level await, `import.meta`, tree-shaking |
| `browser-runtime.md` | DOM APIs, event delegation, observers, fetch and cancellation, storage, the security model, `postMessage` |
| `node-runtime.md` | The Node event loop, `process.nextTick`, streams and backpressure, `fs/promises`, workers vs cluster, Buffer, shutdown |
| `error-handling.md` | throw vs reject vs callback-err, `Error` subclassing, `AggregateError`, not swallowing, rethrowing with context |
| `anti-patterns.md` | The full catalogue with code for each failure mode |

## Reading guide by task

| The question in front of you | Read |
|---|---|
| Why is this value `undefined` here? | `closures-and-scope.md`, then `promises-and-event-loop.md` |
| Why did my callback fire in the wrong order? | `promises-and-event-loop.md` |
| Why is the page frozen / the server lagging? | `promises-and-event-loop.md` (blocking), `node-runtime.md` (backpressure) |
| Why is this equality check wrong? | `language-fundamentals.md` |
| Where did this memory come from? | `closures-and-scope.md` (retention), `browser-runtime.md` (listeners/observers) |
| Is `import` or `require` right here? | `modules.md` |
| How do I type/shape this async API? | `asynchronous-programming.md` |
| The tab or process crashed with an odd stack | `error-handling.md`, `node-runtime.md` |
| Is this DOM code safe? | `browser-runtime.md` |
| Should I take this dependency? | `RULEBOOK/CODE-QUALITY.md` §6 + the table above |

## The platform-first checklist

Run it before writing an import for a small utility:

1. **Search MDN** for the operation's name (the Reference, not a blog post). Note the compatibility row for the runtime floor you support.
2. **Search Node docs** for the Node-side equivalent if the code runs server-side.
3. **If the platform has it**, use it. Comment the floor when the feature's availability is not obvious (`structuredClone`, `Object.hasOwn`, `Array.prototype.at`, `toSorted`).
4. **If the platform lacks it**, check whether 3–10 lines of correct code cover the actual requirement — most `lodash.get`/`object.omit` uses collapse into optional chaining and destructuring.
5. **Only then** a dependency, and answer CODE-QUALITY §6's five questions. Deep-equality, schema-validation, debounce, and date arithmetic are the accepted cases; `isarray`, `uuid`, `clonedeep`, `query-string`, `left-pad`, `mkdirp`, `rimraf` are not.

## Version floors

The runtimes move; the floor is project data, not a preference. Record it (README, CI matrix, or a constant) and check features against it before use:

- Node: `engines` in `package.json`, or the Dockerfile/CI image tag.
- Browsers: the support matrix the project has committed to (at minimum; use MDN's browser-compat data, not memory).
- Anything version-dependent — `structuredClone` (Node 17+), `Object.hasOwn` (Node 16.9+), `Array.prototype.at` (Node 16.6+), `Promise.withResolvers`, `scheduler.yield`, `require(esm)` — gets a floor comment or a guard. PROBLEM-SOLVING §5 governs: never invent version support.

## Cross-reference map

| Question domain | Primary reference | Supporting |
|---|---|---|
| Why is the value wrong/stale/missing? | `closures-and-scope.md`, `promises-and-event-loop.md` | `asynchronous-programming.md`, `error-handling.md` |
| Is this browser code safe and fast? | `browser-runtime.md` | `RULEBOOK/SECURITY.md` §4–5, `skills/frontend/references/frontend-security.md` |
| Is this Node service correct? | `node-runtime.md` | `skills/backend/references/typescript-backends.md`, `error-handling.md` |
| Should I take this dependency? | This file's table + CODE-QUALITY §6 | `modules.md` (what packaging costs) |
| Is the module structure sound? | `modules.md` | `closures-and-scope.md` (state via closures) |
| Is this comparison/copy/type-check right? | `language-fundamentals.md` | `error-handling.md` |

Rule when two files seem to apply: match the file to the *layer* the defect lives in. A "wrong value in a callback" bug is a language bug; the same bug manifesting only under load is a runtime bug. Reading the wrong file is cheaper than reading nothing — but reading both is what makes the diagnosis stick.

## Failure modes

- Reaching for a dependency before checking MDN's compatibility table and the runtime docs.
- Assuming browser code runs in Node, or Node code runs in a worker, or either runs in a serverless edge runtime without checking globals.
- Treating the event loop as a detail. Most "impossible" timing bugs are one of its four ordinary facts.
- Believing `async` makes code concurrent. Parallelism comes from work actually started before an `await` — usually `Promise.all` — not from the `async` keyword.
- Copying a snippet from memory that uses an API from a newer version than the project's floor. Check the table; comment the floor.