# Closures and Scope

Closures are the construct every JavaScript pattern is built from: callbacks, modules, private state, hooks, partial application. They are also the most common source of memory leaks and "the value was wrong when the callback ran" bugs. This file covers what a closure actually captures, why the capture behaves the way it does, and how to write closures that neither leak nor surprise.

MDN Guide (closures): https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide/Closures

## Lexical scope, restated precisely

Scope in JavaScript is lexical: a function's variable references resolve to the *textually enclosing* declarations, decided at parse time, not by the caller and not by the object the function was found on.

```js
const x = "outer";
function show() { return x; }
function callShow() { const x = "caller"; return show(); }
show();        // "outer"  — lexical, not dynamic
callShow();    // "outer"  — the caller's x is invisible to show
```

Scope kinds, in the order you meet them:

1. **Global** — a property of the global object; avoid (module scope instead).
2. **Module** — top-level bindings in a module file, shared by everything in the module and invisible outside it.
3. **Function** — `const`/`let`/`function` inside a function, live for the duration of the function's execution plus any closure that captured them.
4. **Block** — `let`/`const` inside any `{}`: loops, `if`s, `try`s. One binding per iteration of a loop (see the loop-variable problem below).
5. **`var`** — function-scoped, hoisted to the top of the function with `undefined`, legal to redeclare. Never write it in new code; recognise it when reading old code.

## What a closure captures

A closure is a function plus the **variable environment** in which it was created — not a snapshot of values, but a live reference to the bindings.

```js
function makeCounter() {
  let count = 0;                       // one binding, owned by this call
  return () => { count += 1; return count; };   // captures the binding, not the value 0
}

const a = makeCounter();               // each call gets a FRESH binding
const b = makeCounter();
a(); a();                              // 2
b();                                   // 1  — independent; "closure captures a reference"
```

The two consequences engineers get wrong:

1. **Independent invocations capture independently.** `makeCounter()` called twice creates two environments. Shared closure state comes from a binding the functions *both* close over — typically a module-level binding.
2. **A closure sees the binding's *current* value, not its creation-time value.** That is the whole of the loop-variable problem, the staleness bug, and half of all "wrong value in my callback" questions:

```js
function load() {
  const requests = [];
  for (var i = 0; i < 3; i += 1) {
    requests.push(() => i);            // var: one binding for the whole function
  }
  return requests.map((f) => f());     // [3, 3, 3]  — all read the final value
}
```

The fix for `var` is the loop-variable problem's standard answer — `let`, which creates a **new binding per iteration**:

```js
function load() {
  const requests = [];
  for (let i = 0; i < 3; i += 1) {     // let: a fresh binding each pass (spec-mandated)
    requests.push(() => i);
  }
  return requests.map((f) => f());     // [0, 1, 2]
}
```

This is why every style guide bans `var`: not aesthetics, but the fact that a whole class of capture bug exists only in the `var` form.

## The loop-variable problem in modern code

`let`/`const` per-iteration bindings solved the classic case. Two modern variants remain:

**Capturing a loop variable that changes inside the loop body** — the fix is the same: don't mutate the captured binding, copy it:

```js
// Bad: item is reassigned before the async continuation reads it
for (const item of items) {
  save(item).then(() => log(item));      // where items are re-bound or item is let-mutated
}

// Good: the continuation sees the value that was current at capture time
for (const item of items) {
  const current = item;
  save(current).then(() => log(current));   // or pass it into the continuation
}
```

**`await` inside loops over shared mutable collections** — the collection may change while the loop is suspended. Snapshot or iterate over a copy when the collection is not exclusively owned. Full mechanics: `asynchronous-programming.md`.

## Closure memory retention

A closure keeps its entire environment alive. An environment keeps everything else referenced from it alive. This is how closures leak memory — not the closure itself, but the variables it silently drags:

```js
// Leak: the handler is retained by the element, and the handler keeps `bigPayload` alive.
function attach(element, bigPayload) {
  element.addEventListener("click", () => {
    analyze(bigPayload);                 // bigPayload lives as long as the listener does
  });
  element.bigPayload = bigPayload;       // now also reachable from the element
}

// Fixed: the closure keeps only what it needs, and the listener has a removal path.
function attach(element, derive) {
  const handler = (event) => derive(event.target.value);   // captures `derive`, not the payload
  element.addEventListener("click", handler);
  return () => element.removeEventListener("click", handler);   // caller removes on unmount
}
```

Rules:

- Capture the small thing (a value, a function) not the large one (a dataset, a DOM subtree). Pass large data through parameters at call time instead of closing over it.
- Pair every long-lived registration with a removal function. `addEventListener` without `removeEventListener`, `setInterval` without `clearInterval`, observers without `disconnect` — these are the three leaks in browser code.
- Use `WeakRef`/`WeakMap` when you genuinely need to associate metadata with a DOM node or a cache key without extending its lifetime. `WeakMap` is the ordinary case; `WeakRef` is the exotic one.
- Module-level closures live for the lifetime of the page/process. A module that closes over a request-scoped value to "cache" it holds that request forever.

## Privacy patterns

Three ways to have private state; choose one per codebase:

```js
// 1. Closure privacy: the binding simply is not reachable.
function createStore(initial) {
  let state = initial;
  return {
    get: () => state,
    set: (next) => { state = next; },
  };
}

// 2. Class private fields: runtime-enforced, visible in the class source.
class Store {
  #state = initial;
  get() { return this.#state; }
  set(next) { this.#state = next; }
}

// 3. Module-level Symbol key: enumerable-hidden, not runtime-private.
const STATE = Symbol("state");
class Store {
  [STATE] = initial;
}
```

Rules:

- Closure privacy is simplest and works everywhere — no new syntax, no build floor. It creates one object per instance (`get`/`set` per store); fine at ordinary scale.
- `#private` fields are spec-standard (ES2022) and enforce at runtime, at a tiny per-instance cost and with a browser floor. Prefer when a class hierarchy needs the privacy.
- `Symbol` keys are *not* private (`Object.getOwnPropertySymbols` reaches them). Use only where hidden-from-enumeration is the real requirement (JSON output, spread behaviour).
- `#` and `Symbol` are version- and lint-dependent (import assertions, TS target settings, older Babel configs). Verify the project's build supports them; never invent support (PROBLEM-SOLVING §5).

## `this` — the related trap

`this` is not lexical, and that is the single fact:

```js
class Timer {
  constructor() { this.seconds = 0; }
  tick() { this.seconds += 1; }              // `this` comes from the call site
}
const t = new Timer();
setTimeout(t.tick, 1000);                     // Broken: t.tick is detached; `this` is undefined/global
setTimeout(() => t.tick(), 1000);             // Closure preserves the receiver — the standard fix
setTimeout(t.tick.bind(t), 1000);             // Or bind — one binding, kept deliberately
```

Rules:

- Arrow functions have no `this` of their own; they use the enclosing scope's. That is why arrow methods in class fields and arrow callbacks "just work" — and why an arrow function cannot be a constructor.
- A method passed as a callback (`arr.map(obj.method)`) loses its receiver. Wrap in arrow, bind once, or use a class field arrow method.
- `function` vs arrow in an object literal matters for exactly this reason and no other. Prefer module functions taking explicit arguments over `this`-dependent methods; the receiver is then always visible in the code (CODE-QUALITY §4.1).

## IIFE vs modules

The immediately-invoked function expression was the pre-module privacy mechanism:

```js
// Legacy: privacy + no globals, pre-modules.
const module = (() => {
  let count = 0;
  return { increment: () => (count += 1) };
})();

// Modern: the module file itself is the scope. Use it.
let count = 0;
export function increment() { count += 1; }
```

Use modules. The IIFE survives in exactly two shapes: injecting a library into a bundler pipeline that expects it, and a one-shot local scope where a name must not escape (a `for` body, a callback). Everywhere else, module scope is the IIFE, enforced by the language, with exports as the public surface.

## Generators: coroutine-shaped closures

Generators are functions whose execution can be suspended and resumed — a closure that saves its call stack between `yield`s. They turn callback-shaped protocols into straight-line code:

```js
function* pages() {                    // suspension by yield, resumption by next()
  let cursor = null;
  do {
    const page = fetchPage(cursor);    // even with promise-returning fetch, the sync yield works
    yield page.items;                  // control returns to the caller here
    cursor = page.next;
  } while (cursor);
}

const it = pages();
it.next();                             // { value: firstItems, done: false }
it.next();                             // resumes after the yield; fetches the next page
```

Async generators (`for await`) are the async form covered in `asynchronous-programming.md` and `node-runtime.md` (streams). Rules:

- The generator's environment persists between `next()` calls — so anything closed over lives as long as the generator object does, which is the same retention rule as any closure.
- Cleanup belongs in `finally`, which runs on `return()` and early loop exit.
- Use a generator when *iteration with state* is the natural shape (pagination, tree traversal, ID sequences). Do not reach for one to make a promise pipeline "look synchronous" — that is `await`.

## Diagnosing closure leaks in practice

The DevTools workflow when memory grows:

1. **Heap snapshots, two of them, before and after the action.** Compare "detached" counts: DOM nodes retained after the action should drop to zero. Retained nodes mean a closure, a listener, or an observer is still holding them.
2. **Retainers drill-down.** The heap tool walks the retention chain from a retained node to its GC root; the chain usually ends at a module-level binding or a listener closure — which names the fix.
3. **Node: `--expose-gc` plus heap snapshots, or `process.memoryUsage()` trended.** Rising RSS under a steady request rate is backpressure (see `node-runtime.md`) more often than a closure.
4. **The common causes, in order:** listeners/observers without removal (see `browser-runtime.md`), closures capturing large payloads (see the retention section above), module-level caches with no eviction, and intervals never cleared.

## Partial application and configuration closures

The everyday productive closure: fix some arguments now, supply the rest later.

```js
// Good: the captured values are the ones the closure actually needs.
function withLogging(fn, context) {
  return (...args) => {                      // rest params: a real array
    log.debug({ context, args: args.length }, `${fn.name || "fn"} entry`);
    try {
      return fn(...args);
    } catch (err) {
      log.error({ err }, `${fn.name || "fn"} failed`);
      throw err;
    }
  };
}

const saveWithLogging = withLogging(save, "orders");   // captures save + one string
```

Rules:

- Capture the small and stable (a function, a config value, a string). Never capture a large payload "because the closure might need it later" — later never needs all of it (see the retention rules above).
- Return values propagate through the wrapper; async functions return promises through a wrapper untouched, and rejections continue through the `throw` — the wrapper adds observability, not semantics.
- Prefer the closure (or an options object) over `bind` for partial application; `bind` creates a second callable with a spliced argument list that readers must mentally reconstruct.

## Failure modes

- `var` in a loop creating callbacks — all callbacks read the final value.
- A closure capturing a large object "for later," where the object outlives every use of it.
- Registration without removal: the handler closure pins the element, the element pins the handler, and both outlive the page state.
- `this` detached by a callback, producing `Cannot read properties of undefined` in a handler.
- Module-level state closed over and cached across requests in a server: request #2 reads request #1's cache.
- Re-reading this file's capture rule and still writing "closures copy values" — they do not.