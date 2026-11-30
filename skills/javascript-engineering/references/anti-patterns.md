# JavaScript Anti-Patterns

The catalogue. Each entry is a defect pattern with the code that demonstrates it, why it is wrong, and the fix. The five mandated failures — callback confusion, unhandled promises, uncontrolled mutable state, unnecessary global variables, and accidental asynchronous race conditions — are entries 1 through 5.

## 1. Callback confusion

```js
// Bad: callback pyramid, and the error convention is invented per level.
getUser(id, (err, user) => {
  if (err) console.log("user fail");                       // swallowed, no rethrow
  getOrders(user, (err2, orders) => {
    if (err2) return;
    getPrices(orders, (err3, prices) => {
      if (err3) return;
      render(user, orders, prices, (err4) => {            // four error slots, four shapes
        if (err4) console.log(err4);
      });
    });
  });
});

// Good: promisify once, then read straight.
const getUserAsync = promisify(getUser);
async function showProfile(id) {
  try {
    const user = await getUserAsync(id);
    const orders = await getOrders(user);
    const prices = await getPrices(orders);
    render(user, orders, prices);
  } catch (err) {
    throw new ProfileLoadFailed(`profile ${id}`, { cause: err });
  }
}
```

Why: callback inversion of control multiplies failure conventions by the number of levels and makes early-return logic unreadable. Promises restore: one convention, one error path, straight-line reading.

## 2. Unhandled (floating) promises

```js
// Bad: three floaters.
saveOrder(order);                                  // rejection escapes; result ignored
fetch("/api/x").then((r) => r.json());             // result unused, failures unhandled
queue.sync();                                      // fire-and-forget by accident

// Good: every promise is awaited, returned, or discarded explicitly.
async function handler(order) {
  await saveOrder(order);
}

void queue.sync().catch((err) => {
  log.error({ err }, "background sync failed");    // explicit discard + handler
  reportToOps(err);
});
```

Why: a rejection with no handler becomes `unhandledRejection`, which **crashes the process in current Node** (`node-runtime.md`) and pollutes the console in browsers. `void` with a handler is the only legal discard. Enable the `no-floating-promises` lint rule; it catches this class mechanically.

## 3. Uncontrolled mutable state

```js
// Bad: module state mutated by whoever gets to it next.
const cache = {};
export function put(key, value) { cache[key] = value; }
export function get(key) { return cache[key]; }
// five modules write to it; nothing knows what is in it or when it expires

// Good: one owner, one mutation point, explicit lifecycle.
export function createCache({ ttlMs = 60_000 } = {}) {
  const store = new Map();                          // entries carry expiry; state is owned
  function put(key, value) {
    store.set(key, { value, expiresAt: Date.now() + ttlMs });
  }
  function get(key) {
    const entry = store.get(key);
    if (!entry || entry.expiresAt < Date.now()) return undefined;
    return entry.value;
  }
  return { put, get };
}
```

Why: shared mutable state is the source of every "who changed this?" incident. Mutation confined to one function with a documented lifecycle is testable; scattered mutation is not.

Related forms: mutating an array of "config" during iteration; deep-merging into shared objects; storing derived state that goes stale (CODE-QUALITY §5.1 redundant state). Prefer immutable updates (`map`, spread, `toSorted`, `with`) and copy at the mutation boundary.

## 4. Unnecessary global variables

```js
// Bad: implicit global (sloppy mode) and deliberate global.
function count() { total += 1; }            // total is now window.total
window.appState = { user: null };           // global state reachable by every script

// Bad: var hoisting creates function-wide accidental globals.
function parse(lines) {
  for (var i = 0; i < lines.length; i++) { }   // i leaks to the function scope, by design
  return i;                                    // works, and this is the defect
}

// Good: module scope, explicit exports.
let total = 0;
export function count() { total += 1; }
export const appState = Object.freeze({ user: null });
```

Why: globals cross module boundaries invisibly, collide with third-party scripts, are the primary XSS lateral-movement surface (any injected script reaches them), and make code order-dependent. Modules *are* the top-level scope; use them. `var` is banned for the same reason: hoisted bindings behave like globals inside their function.

## 5. Accidental asynchronous race conditions

```js
// Bad: request #1 resolves after request #2; the stale result wins.
input.addEventListener("input", async (e) => {
  const results = await search(e.target.value);       // no ordering, no cancellation
  state.results = results;                            // last-to-finish wins, not last-typed
});

// Good: cancellation makes "last typed" the last "in effect".
let controller;
input.addEventListener("input", (e) => {
  controller?.abort();                                // cancel the previous keystroke's work
  controller = new AbortController();
  search(e.target.value, { signal: controller.signal })
    .then((results) => { state.results = results; })
    .catch((err) => { if (err.name !== "AbortError") report(err); });
});

// The same class: the loop-capture race and the stale-closure race.
// Bad: each callback reads the binding's final value.
for (var i = 0; i < 3; i++) timers.push(setTimeout(() => use(i), 10));
// Good: let gives a fresh binding per iteration.
for (let i = 0; i < 3; i++) timers.push(setTimeout(() => use(i), 10));
```

Why: asynchrony makes ordering the program's problem. Every async operation that can be superseded needs a rule: cancel, sequence, or ignore — chosen in code, not left to scheduling.

## 6. `==` loose equality

```js
// Bad: coercion-dependent checks.
if (status == 0) { }        // "" == 0 is true too
if (value == null) { }      // matches undefined — but trains the loose-equality habit
if (id == "1") { }          // a string and a number compare equal

// Good: explicitly what you mean.
if (status === 0) { }
if (value === null || value === undefined) { }
if (id === "1") { }
```

Why: `===` has one rule; `==` has a coercion table you must hold in your head for every line. `eqeqeq` is on by default in every serious lint config for this reason. Enable it; never re-enable `==` with a "smart" exception list.

## 7. Implicit globals (non-strict) and undeclared assignment

Covered in #4 with the second form: `function f() { x = 1; }` creates `globalThis.x` in sloppy mode. Strict mode makes it a `ReferenceError`, and modules are always strict — another reason ESM is the default. If you must write a non-module script, `"use strict"` at the top.

## 8. `arguments`

```js
// Bad: array-like, not iterable, lost to arrow functions.
function log() { console.log(arguments[0], arguments.length); }

// Good: rest parameters — a real array, works in arrow functions, readable.
function log(...args) { console.log(args[0], args.length); }
```

Why: `arguments` is array-like (no `map`/`forEach` without a dance), breaks arrow functions, and hides the function's arity. Rest parameters are strictly better in every case that matters.

## 9. Mutating function parameters

```js
// Bad: the caller's array is sorted in place.
function byScoreDesc(items) {
  items.sort((a, b) => b.score - a.score);        // caller's data reordered
  return items;
}

// Good: copy, sort the copy, return it.
function byScoreDesc(items) {
  return items.toSorted((a, b) => b.score - a.score);   // ES2023 — check runtime floor
  // or: return [...items].sort((a, b) => b.score - a.score);
}
```

Why: an in-place sort inside a "get sorted items" function corrupts shared state and breaks callers who still hold the old array. `toSorted`/`toReversed`/`with`/`toSpliced` are the copy-on-write forms (version-dependent — verify the floor, fall back to spread+mutate-the-copy).

## 10. Deep object mutation

```js
// Bad: nested writes corrupt every holder of the object and make change-tracking useless.
function applyDiscount(cart) {
  cart.items.forEach((i) => { i.price *= 0.9; });      // nested mutation of shared state
  cart.total = cart.items.reduce((s, i) => s + i.price, 0);
}

// Good: return a new structure.
function applyDiscount(cart) {
  const items = cart.items.map((i) => ({ ...i, price: i.price * 0.9 }));
  return { ...cart, items, total: items.reduce((s, i) => s + i.price, 0) };
}
```

Why: structural sharing is what makes change detection (React, dirty-checking, memoisation) work at all. Deep mutation silently invalidates every comparison the system relies on. Mutate at one documented place (a store's reducer) or not at all.

## 11. Prototype pollution

```js
// Bad: merging user-controlled JSON into a plain object.
function applyConfig(target, patch) {
  for (const key of Object.keys(patch)) {
    target[key] = patch[key];                     // key can be "__proto__"
  }
}
applyConfig({}, JSON.parse(userInput));           // pollutes Object.prototype

// Good: guard the dangerous keys, or use a prototype-less container.
const BLOCKED = new Set(["__proto__", "prototype", "constructor"]);
function applyConfig(target, patch) {
  for (const key of Object.keys(patch)) {
    if (BLOCKED.has(key) || !Object.hasOwn(patch, key)) continue;
    target[key] = patch[key];
  }
  return target;
}
// or: const store = new Map();  /  const literal = Object.create(null);
```

Why: `obj["__proto__"] = value` mutates the prototype, so **every object in the runtime** gains the payload — a global-state injection with the reach of a virus. Plain-object merges of untrusted input are a security defect (SECURITY §5), not a style issue. `Object.hasOwn` guards the enumeration; `Map`/`Object.create(null)` remove the hazard entirely.

## 12. `delete` on arrays

```js
// Bad: leaves a hole; length unchanged; iteration yields undefined.
const items = ["a", "b", "c"];
delete items[1];                 // ["a", empty, "c"] — a sparse array
items.length;                    // still 3
items.map((i) => i.toUpperCase());  // throws on the hole

// Good: splice, or the copy-on-write forms.
items.splice(1, 1);                                  // mutating: ["a", "c"]
const cleaned = items.toSpliced(1, 1);                // ES2023 — check runtime floor
const filtered = items.filter((i) => i !== "b");     // by content
```

Why: `delete` on an array produces a hole, not a removal. `filter`/`splice`/`toSpliced` are the operations that preserve density and shape. (`delete` on plain objects is fine — arrays are the trap.)

## 13. Blocking the event loop

```js
// Bad: 400ms of frozen page per keystroke.
function render(items) { for (const i of items) heavy(i); document.body.append(...); }

// Good: chunk with a yield, or move the work to a worker.
async function render(items, size = 50) {
  for (let i = 0; i < items.length; i += size) {
    items.slice(i, i + size).forEach(heavy);
    await new Promise((r) => setTimeout(r, 0));     // macrotask: paint can happen
  }
}
```

Why: one thread. Long synchronous work delays every timer, every fetch completion, every paint, and every response. `promises-and-event-loop.md` has the mechanics; `worker_threads`/`Worker` have the escape hatch for genuine CPU-bound work.

## 14. The Promise constructor anti-pattern (deferred/explicit construction)

```js
// Bad: wrapping something already promise-shaped, or building a deferred for no reason.
function load(id) {
  return new Promise((resolve, reject) => {            // promise-returning function, wrapped
    fetchUser(id).then(resolve, reject);               // one layer, nothing gained, double paths
  });
}

const deferred = new Promise((resolve) => { saveButton.onclick = () => resolve(); }); // "deferred"

// Good: return the promise you already have; use async/await for sequencing.
function load(id) { return fetchUser(id); }

button.addEventListener("click", async () => {         // await the event, don't defer a promise
  await handleClick();
});
```

Why: the executor of `new Promise` runs synchronously, so every wrapper that adds no scheduling logic adds a resolve-twice hazard and hides errors. Explicit construction is for *callback-native* APIs (the promisify wrapper) and for genuinely event-driven gates — never for values that are already promises or for a `resolve` you should just leave in the async function that owns the operation.

## 15. Callback pyramids

The compact name for #1 — the shape that motivated promises and async/await. Three levels of nesting with error slots is the review standard for "wrong"; promisify, flatten, straight-line.

## 16. `setTimeout` as synchronisation

```js
// Bad: waiting "long enough" — the race you cannot see.
setTimeout(initEditor, 500);                          // depends on the machine

// Good: the actual signal.
window.addEventListener("load", initEditor);          // or: a promise from the loader itself
await editorReady;                                   // or: await the data that gates it
```

Why: timing guesses pass on your machine and fail on the slowest user's. A promise, event, or callback that fires on the real condition costs less than the incident.

## Failure modes

- Reviewing a diff for logic and not for the five mandated patterns — they are how the others enter.
- "Fixing" a floating promise with `await` inside a `then` chain that swallows the rejection.
- Copying a snippet that uses a polyfilled API (`toSpliced`, `structuredClone`, `Object.hasOwn`) onto a runtime whose floor predates it. Check MDN's compatibility table; comment the floor (PROBLEM-SOLVING §5 — never invent version support).