---
name: javascript-engineering
description: JavaScript language and runtime engineering — scope and closures, the event loop, promises, modules, browser and Node runtimes, streams, error handling, and security-relevant platform behaviour. Load when writing, reviewing, or debugging any JavaScript that runs above a framework — plain .js/.mjs/.cjs code, scripts, runtimes, or any task where the platform's own capabilities should be used before reaching for a dependency.
---

# JavaScript Engineering

## 1. Skill identity and objective

This skill makes you dangerous with JavaScript itself: the language, its two runtimes, and the platform. Frameworks come and go; the language underneath them has not changed in the places that matter since ES2015. An engineer who knows the event loop reads bugs that look impossible. An engineer who does not, blames the framework.

The objective: code that uses JavaScript's native capabilities rather than adding a dependency to perform a trivial operation. Every construct here exists in the language or the platform by default. Reaching for a package before checking what the runtime already provides is a defect, not a shortcut (`RULEBOOK/CODE-QUALITY.md` §6, `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3).

Authority: this skill is the language layer for JavaScript. `RULEBOOK/CODE-QUALITY.md` governs general quality; `RULEBOOK/SECURITY.md` overrides any convenience here — the platform's security model (XSS surface, `innerHTML`, prototype pollution) is the safety floor, not an optional concern.

## 2. Activation conditions

Load this skill when:

- Writing or reviewing `.js`, `.mjs`, `.cjs`, `.ts` of non-trivial logic, scripts, build tooling, or CLI code.
- Debugging anything where timing is the question: ordering surprises, stale data, races, memory growth.
- Working with promises, async/await, streams, workers, or cancellation.
- Working in the browser (DOM, events, storage, fetch, observers) or in Node (fs, streams, process lifecycle).
- A dependency is about to be added for something small — formatting, cloning, deep equality, ids, debouncing a resize, parsing a query string.
- The code has `this`, closures, prototypes, or prototype pollution in it.

Do not load it for framework patterns (React, Next.js, Express) — those live in `skills/frontend/` and `skills/backend/`. Load it when the code you are reading is the platform, not the framework.

## 3. Engineering principles

1. **The platform first.** `structuredClone`, `crypto.randomUUID`, `URLSearchParams`, `Array.prototype.at`, `Object.hasOwn`, `AbortController`, `Intl.*`, `Array.prototype.toSorted`/`with`/`toSpliced`. A dependency that reimplements a platform capability is supply-chain surface for code you already own.
2. **Understand the runtime you are on.** Browser, Node, serverless, and worker environments differ in event-loop shape, available globals, and module resolution. Code that assumes its host is code that fails in production.
3. **One event loop, shared by everything.** Synchronous code blocks every callback, every render, every network completion. Never block the loop with long computation, unbounded loops, or synchronous I/O.
4. **Promises are values; handle them explicitly.** Every promise is awaited, returned, or discarded with `void` and a reason. Nothing floats.
5. **Fail loudly at boundaries; never swallow.** An empty `catch` is a defect (CODE-QUALITY §4.2). Errors carry context; the original `cause` is preserved.
6. **Mutability is a decision.** Default to immutable operations (`map`, `filter`, spread, `toSorted`, `with`); mutate deliberately, at one place, with the mutation visible.
7. **Never invent an API or version behaviour.** Check the platform (MDN, Node docs) for the runtime versions you support (PROBLEM-SOLVING §5). Mark anything version-dependent as version-dependent.

## 4. Domain-specific technical requirements

- **Syntax level:** ES2022+ baseline where the runtime allows (Node 18+, current evergreen browsers). Label features with a version floor (`structuredClone` from Node 17 / all evergreen browsers; `Array.prototype.at` from Node 16.6).
- **Modules:** ESM by default (`.mjs`, or `"type": "module"`). CommonJS only where a dependency or toolchain forces it, with the interop boundary explicit.
- **Language discipline:** `const` by default, `let` where reassignment is real, never `var`. Strict mode is implicit in modules and classes; if you must write a script, use modules or `"use strict"`.
- **Errors:** `throw` for programmer errors and unrecoverable states; `Error` subclasses for typed failures; `AggregateError` for multi-failure; no bare string throws.
- **Async:** `async/await` for application code; raw promises only at library boundaries; callbacks only where the API is callback-native, then promisified once.
- **Security:** no `innerHTML` with dynamic content (textContent or DOM construction), no `eval`/`new Function`, prototype-pollution guards on object merges, `crypto.randomUUID`/`crypto.getRandomValues` for anything security-touching (never `Math.random()`), secrets and tokens out of the client.
- **Cancellation:** `AbortController` for fetch and long operations; no orphaned work after cancellation.

## 5. Decision-making guidance

| Situation | Decision |
|---|---|
| Need deep cloning | `structuredClone`. Dependency only if the payload contains functions/symbols it cannot carry (it throws on those — that is the signal) |
| Need a unique id | `crypto.randomUUID()` (Node 14.17+ / 15.6+; every modern browser — check the browser floor) or `crypto.getRandomValues` |
| Need a query-string parse | `URL` + `URLSearchParams`. Never string splitting |
| Need dates formatted or relative | `Intl.DateTimeFormat`, `Intl.RelativeTimeFormat`. `Date` maths by hand is the defect |
| Debounce/throttle | Only where genuinely needed; a dependency is acceptable (CODE-QUALITY §6), but write the 8-line version first |
| Deep equality | Library (it is a real algorithm), or restructure so it is not needed |
| Need to know if one array is inside another | `Set`, `includes`, `some`. Not `lodash` |
| Parsing user input for use in the DOM | Build nodes: `textContent`, `createElement`. Never string→`innerHTML` |
| A callback API is materialising | Promisify once at your boundary, then `await` it everywhere inside |

## 6. Native language/framework capabilities

Use these before anything else — they are the platform, fully typed in TypeScript, and no dependency improves on them:

| Need | Native |
|---|---|
| Deep clone | `structuredClone` |
| Unique ids | `crypto.randomUUID`, `crypto.getRandomValues` |
| Query strings | `URLSearchParams` |
| URLs | `URL`, `URL.canParse` |
| Case conversion | `String.prototype.toLowerCase`/`toUpperCase`, `Intl` for locale-aware |
| Padding | `padStart`/`padEnd` |
| Type checks | `typeof`, `Array.isArray`, `Number.isInteger`, `Number.isFinite`, `Object.hasOwn` |
| Lookup by key | `Map`/`Set`/`WeakMap` — not plain-object abuse |
| Copy-on-write arrays | `toSorted`, `toReversed`, `with`, `toSpliced` (ES2023 — check runtime floor) |
| Cancellation | `AbortController`/`AbortSignal` |
| Scheduling a yield | `queueMicrotask`, `scheduler.yield` (very new — verify), `MessageChannel`, `setTimeout(0)` |
| Grouping | `Object.groupBy`/`Map.groupBy` (ES2024 — verify floor) |
| Number formatting | `Intl.NumberFormat` |
| Text segmentation/measure | `Intl.Segmenter`, DOM `Range`/`ResizeObserver` |
| Sorting stability | Guaranteed by spec since ES2019 — no comparison-function gymnastics needed |

## 7. Recommended implementation patterns

1. **Pure functions, explicit I/O.** Name the impurity in the name (`loadUser`, `saveRecord`) and keep decision logic free of I/O (CODE-QUALITY §4.1).
2. **Guard clauses at the top; happy path as a straight line.** Early returns over nesting.
3. **Errors as typed values at planned boundaries** — a `Result` shape or a successful/failed discriminated union — and exceptions for unexpected states. Never both in one call chain.
4. **`const` state + spread/`with`/`toSorted` updates.** Mutation confined to one function per data structure.
5. **`Uint8Array`/`ArrayBuffer` for binary, `string` for text, `DataView` for mixed layouts.** No `Buffer` in code meant to run in a browser.
6. **One `AbortSignal` per user-initiated operation**, threaded through fetch, timers, and workers so cancellation reaches everything.

## 8. Anti-patterns

- Callbacks where promises exist; `then` chains where `await` reads straight.
- Floating promises: `saveData()` with no `await`, no `return`, no `void`.
- Uncontrolled mutable state: a module-level object mutated by whoever gets to it next.
- Unnecessary global variables — implicit (missing declaration) or deliberate (`window.self.state = ...`).
- Accidental async races: a slow response for request #1 updating the UI that request #2 already changed.
- `==` loose equality, `arguments`, `delete` on arrays, blocking the event loop, prototype-polluting merges, the Promise-constructor deferred anti-pattern.
- A dependency added for something `structuredClone`, `URLSearchParams`, `padStart`, or `Array.isArray` already does.

## 9. Good and bad examples

```js
// Bad: a common race — stale response overwrites fresh state.
async function search(query) {
  const results = await fetch(`/api/search?q=${query}`);   // floating promise, no error path
  state.results = await results.json();                    // whichever returns last wins
}

// Good: cancellation, error handling, and ordering are all explicit.
async function search(query, { signal }) {
  const url = new URL("/api/search", location.origin);
  url.searchParams.set("q", query);
  const res = await fetch(url, { signal });
  if (!res.ok) throw new SearchFailedError(res.status, { cause: await res.text() });
  return res.json();
}

const controller = new AbortController();
input.addEventListener("input", (e) => {
  controller.abort();                             // cancel the previous keystroke's search
  const next = new AbortController();
  controller.signal = next;                       // last write wins by construction
  search(e.target.value, { signal: next.signal }).catch(handleError);
});
```

```js
// Bad: dependency-grade triviality.
import isArray from "isarray";
import merge from "lodash.merge";
import uuid from "uuid";
const config = merge({}, defaults, userOptions);
const id = uuid.v4();

// Good: the platform already does all three.
import { randomUUID } from "node:crypto";         // or crypto.randomUUID() in browsers
const config = { ...defaults, ...userOptions };   // shallow merge — the actual requirement
const id = randomUUID();
```

```js
// Bad: blocking the loop on a large sync operation.
function processAll(items) {
  for (const item of items) heavyTransform(item);   // 400ms of frozen UI per request
}

// Good: yield between chunks or move the work off the main thread.
async function processAll(items, chunk = 100) {
  for (let i = 0; i < items.length; i += chunk) {
    items.slice(i, i + chunk).forEach(heavyTransform);
    await new Promise((resolve) => setTimeout(resolve, 0));   // yield to the loop
  }
}
```

## 10. Performance considerations

- The event loop is the budget. Long synchronous work delays every callback, every paint, every response. Budget in ms per task; yield with `setTimeout`/`MessageChannel`/`await`; move CPU-bound work to a worker.
- Prefer algorithmic fixes over micro-optimisation (ENGINEERING-PHILOSOPHY §2.11): a `Map` beats an array scan in a loop; a single pass beats three; a `Set` membership check beats `includes` on 10k items.
- String concatenation in loops: modern engines optimise `+=`; prefer `join` or template literals when readability suffers, not for mythical speed.
- DOM: batch reads and writes; use event delegation instead of thousands of listeners; `IntersectionObserver` instead of scroll handlers that read layout.
- Measure before optimising, in the runtime you ship to. Never invent a benchmark number (CORE §6.2, DELIVERY-STANDARDS).

## 11. Security considerations

- **XSS surface:** `innerHTML`, `outerHTML`, `insertAdjacentHTML`, `document.write`, and `eval`/`new Function` are injection endpoints. Use `textContent`, `createElement`, or a framework that escapes by default. No exceptions for "trusted" data — trusted data stops being trusted when it came from a database another team writes to.
- **Prototype pollution:** merging user-controlled JSON into objects with `__proto__`/`constructor`/`prototype` keys. Guard with `Object.hasOwn`, reject those keys, or use `Map`/`Object.create(null)` (`references/language-fundamentals.md`).
- **Crypto:** `crypto.randomUUID`/`crypto.getRandomValues` for tokens, ids, and nonces; `Math.random()` is predictable and unacceptable. WebCrypto `subtle` for hashing/HMAC where the platform offers it; nothing custom.
- **`postMessage`:** always validate `event.origin` and treat `event.data` as untrusted — it is a `MessageEvent` from any window you posted to.
- **Storage:** `localStorage` is readable by any script on the origin (XSS reads it), is not a secure store, and is synchronous. Tokens in `localStorage` are an accepted risk only with a stated reason; cookies with `HttpOnly`/`Secure`/`SameSite` remain the default for session credentials.
- **Never ship validation-only authorization to the client as the control** (RULEBOOK/SECURITY §3): the server checks every time.

## 12. Testing expectations

- Test the async behaviour you rely on: ordering, cancellation, error paths. Timing tests use fake timers or injected clocks — never `setTimeout` sleeps (`skills/testing/references/unit-testing.md`).
- Test the failure path deliberately: rejection, abort, malformed payload, empty result, boundary values.
- Where a runtime behaviour is version-dependent (`structuredClone`, `Object.groupBy`), test against the floor version in CI.
- `node:test` or `vitest` for logic; a real browser for DOM behaviour (Playwright — `skills/testing/references/playwright.md`). Mock at the network boundary (fetch), not at the platform boundary.
- Run `node --check` on scripts; run a linter with `no-undef`, `no-floating-promises`-equivalent, and `eqeqeq` enabled.

## 13. Related skills

- `skills/typescript-engineering/` — the typed layer on top of this language. Everything in this file behaves identically after compilation; TypeScript adds no runtime semantics.
- `skills/frontend/references/react.md`, `nextjs.md`, `performance.md` — browser UI on top of this runtime.
- `skills/backend/references/typescript-backends.md`, `api-design.md`, `error-handling.md` — Node services on top of this runtime.
- `skills/testing/references/unit-testing.md`, `integration-testing.md`, `playwright.md` — verification strategy.
- `RULEBOOK/SECURITY.md` — the safety floor; overrides every convenience in this skill.
- `RULEBOOK/CODE-QUALITY.md` — §4 (implementation), §5 (bloat), §6 (dependencies).

## 14. Required reference documents

| Reference | What it provides | Read it when |
|---|---|---|
| `references/core.md` | The entry map: platform-first doctrine, runtime model, canonical MDN/Node URLs, and how this skill relates to TypeScript and the RULEBOOK | First, and when deciding whether a dependency is justified |
| `references/language-fundamentals.md` | Coercion, truthiness, `===` vs `==`, reference vs value, `Object.freeze`, `structuredClone`, `Symbol`, `Map`/`Set`, descriptors, getters | Any code touching equality, cloning, or object shape |
| `references/closures-and-scope.md` | Lexical scope, capture semantics, the loop-variable problem, closure memory retention, privacy patterns | Closures leak memory, `this` misbehaves, or loops capture wrong |
| `references/asynchronous-programming.md` | Callbacks → promises → async/await, error propagation, parallel vs sequential, `all` vs `allSettled`, cancellation | Writing or reviewing any asynchronous flow |
| `references/promises-and-event-loop.md` | Microtask vs macrotask, rendering timing, starvation, why `await` in a loop serialises, blocking | Timing surprises, UI stalls, or unexplained ordering |
| `references/modules.md` | ESM vs CommonJS, default vs named exports, live bindings, cycles, dynamic `import()`, top-level await, `import.meta` | Structuring files, migrating CJS, or debugging import errors |
| `references/browser-runtime.md` | DOM APIs, event delegation, observers, fetch/cancellation, storage, XSS model, `postMessage` | Writing browser code, reviewing DOM manipulation, handling events |
| `references/node-runtime.md` | The Node event loop, `process.nextTick`, streams and backpressure, `fs/promises`, workers vs cluster, Buffer vs Uint8Array, shutdown | Writing or debugging Node services, scripts, CLIs, or workers |
| `references/error-handling.md` | throw vs reject vs callback-err, `Error` subclassing, `AggregateError`, not swallowing, rethrowing with context | Deciding how a module reports failure |
| `references/anti-patterns.md` | The catalogue with code: callback pyramids, floating promises, implicit globals, races, `==`, `delete`, prototype pollution, the deferred anti-pattern | Reviewing a diff, or when a bug defies explanation |

## 15. Completion and quality criteria

A JavaScript change is complete when:

- [ ] Every promise is awaited, returned, or discarded with `void` — nothing floats.
- [ ] No synchronous operation on the hot path blocks the event loop beyond your budget; CPU work is chunked or in a worker.
- [ ] Every error path has defined behaviour; nothing is swallowed; wrapping preserves `cause`.
- [ ] No dependency in the diff reimplements a platform capability (`structuredClone`, `crypto.randomUUID`, `URLSearchParams`, `Array.isArray` — CODE-QUALITY §6 answered for each).
- [ ] DOM writes go through `textContent`/`createElement` or a framework — no dynamic `innerHTML` (`RULEBOOK/SECURITY.md` §5).
- [ ] Object merges handle `__proto__`; ids and tokens come from `crypto`.
- [ ] Cancellation reaches every in-flight operation the user abandoned.
- [ ] Tests cover the async ordering and the failure paths, not only the success path.
- [ ] Nothing version-dependent is relied on without a stated runtime floor.