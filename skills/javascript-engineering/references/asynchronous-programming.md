# Asynchronous Programming

Callbacks, promises, and `async/await`: what each one is for, how errors propagate through them, how to run work in parallel, and how to cancel. The event-loop mechanics that determine ordering live in `promises-and-event-loop.md`; this file is about the code you write.

MDN Promises guide: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide/Using_promises

## The three generations, and when each still appears

**Callbacks** — the original mechanism: pass a function, the host calls it later. Still the native API of some timers, some Node internals, and old browser APIs. Callbacks invert control — the host decides when, with what, and how many times — which is precisely why they compose badly.

**Promises** — a value representing a future result, with attached continuations. Composable (`then` chains, combinators), single-settled (a promise resolves or rejects once), and un-invertible (you keep your continuations).

**`async/await`** — syntax over promises. Same semantics, synchronous-looking control flow. Use it for application code; drop to raw promises only at library boundaries that must build combinators; touch callbacks only where an API hands you one.

```js
// Callback hell — the shape that motivated promises.
getUser(id, (user) => {
  getOrders(user, (orders) => {
    getPrices(orders, (prices) => {
      render(user, orders, prices, () => {        // four levels; errors passed sideways
        log("done");
      });
    });
  });
});

// The same flow — straight-line, errors in one place.
const user = await getUser(id);
const orders = await getOrders(user);
const prices = await getPrices(orders);
render(user, orders, prices);
log("done");
```

Rules:

- When a callback API must be used, **promisify once** at your boundary, then `await` everywhere inside:

```js
import { promisify } from "node:util";
const readFile = promisify(fs.readFile);         // or wrap by hand:

function read(path, options) {                   // hand wrapper, for non-standard signatures
  return new Promise((resolve, reject) => {
    fs.readFile(path, options, (err, data) => (err ? reject(err) : resolve(data)));
  });
}
```

- Never accept a callback and a promise for the same operation in the same API. One convention per function.
- Node's `callback(err, result)` convention (error-first) is a contract: the first argument is an `Error` or `null`. Wrappers must preserve it — swapping argument order or dropping the error silently is a defect that produces hangs instead of failures.

## Error propagation across `await`

Every `await` is a potential throw. Three rules:

```js
// 1. A rejection at depth 3 surfaces at the top-level await — good.
try {
  const result = await step1().then(step2).then(step3);
} catch (err) {
  handle(err);                    // any of the three may have thrown
}

// 2. try/catch does not catch asynchrony in code it does not await.
try {
  setTimeout(() => { throw new Error("boom"); }, 0);   // NOT caught here — different task
} catch (err) {
  neverRuns();
}

// 3. Floating promises reject where there is no catch.
fetchData();                                   // error escapes to the global handler
void fetchData().catch((err) => report(err));  // explicit: kept and handled
```

Rules:

- Errors inside a promise chain propagate to the nearest `.catch` or the enclosing `try`. Without one, they become an unhandled rejection: browser console error, or `unhandledRejection` in Node (which crashes the process by default in current Node versions — see `node-runtime.md`).
- A `catch` that handles the error is required. A `.catch(() => {})` is a swallowed error — CODE-QUALITY §4.2.
- Rethrow with context; do not replace silently:

```js
try {
  await save(order);
} catch (err) {
  throw new SaveFailed(`order ${order.id}`, { cause: err });   // cause preserved
}
```

## Parallel vs sequential

Sequential is what you write when you write one `await` after another. It is correct only when the second genuinely depends on the first:

```js
// Sequential — 3 round trips, each waiting for the previous.
const user = await loadUser(id);
const orders = await loadOrders(user.id);
const prefs = await loadPrefs(user.id);

// Parallel — independent work starts together; total time ≈ slowest, not sum.
const [user, prefs] = await Promise.all([loadUser(id), loadPrefs(id)]);
const orders = await loadOrders(user.id);       // dependent: stays after
```

`Promise.all` semantics:

| Situation | Result |
|---|---|
| All resolve | `[v1, v2, ...]` — order matches input, not completion order |
| Any reject | the whole promise rejects with the **first** rejection; other results are discarded (and a later rejection among the discarded ones becomes unhandled) |
| Input empty | resolves to `[]` immediately |

`Promise.allSettled` is the correct tool when partial success is meaningful:

```js
const results = await Promise.allSettled(urls.map((url) => fetch(url, { signal })));
for (const result of results) {
  if (result.status === "fulfilled") use(result.value);
  else report(result.reason);        // per-item failure handled here
}
```

`Promise.race` returns the first *settled* promise, including a rejection. Use it for timeouts (paired with `AbortController` so the loser is actually cancelled), never as a "fastest wins" helper.

## Bounded concurrency

`Promise.all` over a thousand inputs launches a thousand operations simultaneously — sockets, rate limits, memory. When the input size is data-driven, bound the parallelism:

```js
async function mapLimit(items, limit, fn) {
  const results = new Array(items.length);
  let index = 0;
  async function worker() {
    while (index < items.length) {
      const current = index;                // claim per iteration; index advances before await
      index += 1;
      results[current] = await fn(items[current]);
    }
  }
  await Promise.all(Array.from({ length: limit }, worker));
  return results;
}
```

`index` is read and incremented synchronously before the `await`, so each worker claims a distinct item — a correct use of single-threaded execution. A scheduler utility (a small dependency or ~15 lines here) is legitimate; unbounded fan-out over user input is not.

## Cancellation

`AbortController` is the platform cancellation primitive; `fetch`, `addEventListener`, and Node timers and some streams accept an `AbortSignal`:

```js
const controller = new AbortController();
const signal = controller.signal;

const pending = fetch(url, { signal }).catch((err) => {
  if (err.name === "AbortError") return null;         // cancellation is an expected outcome
  throw err;
});

controller.abort();                                    // pending settles as AbortError
```

Rules:

- Distinguish `AbortError` (expected, usually swallowed or mapped) from genuine failures (rethrown/reported).
- Cancellation must cancel the *whole* operation: signal the fetch, clear the timer, disconnect the observer, `destroy` the stream. A "cancelled" operation whose socket stays open is not cancelled.
- Cancellation is a state transition, not an eraser: aborted work must not have committed partial state (no half-written file, no stale value in the store).
- Loop bodies that check `signal.aborted` between iterations give cooperative cancellation to long computations; combine with yielding (`promises-and-event-loop.md`) so the loop can be interrupted between ticks.

## Mixing callback and promise APIs

When a promise-returning function sits next to a callback API, bridges leak:

```js
// Bad: a callback that resolves a promise someone else may already have resolved.
function once(fn) {
  return new Promise((resolve, reject) => {
    fn((err, value) => {                    // if fn calls the callback twice, the second resolve is ignored
      if (err) reject(err); else resolve(value);   // silently
    });
  });
}

// Good: the multi-call case is handled, single-call is asserted:
function onceValue(fn) {
  return new Promise((resolve, reject) => {
    let settled = false;
    fn((err, value) => {
      if (settled) return;                  // documented: extra invocations ignored
      settled = true;
      if (err) reject(err); else resolve(value);
    });
  });
}
```

Rules:

- The executor of `new Promise` runs synchronously — never put the work *and* a timing assumption there (see the deferred anti-pattern in `anti-patterns.md`).
- Callbacks that fire repeatedly (events, streams) are not promises. Convert them with handlers (`on("data", ...)`) or an async generator — never a `new Promise` with multiple `resolve` calls.
- Never call an async function from a synchronous callback expecting the caller to wait: `async` returns a promise, and a callback host that ignores the return value has just created a floating promise.

## `queueMicrotask`

Schedules a microtask: a continuation that runs after the current synchronous execution completes, before the next macrotask. Used to order work just after the current batch while staying ahead of timers:

```js
function flush(actions) {
  for (const action of actions) queueMicrotask(action);
}
// after flush returns, the actions run in order, before any setTimeout, before painting
```

Use it for: batching synchronous state into a single coherent update, deferring work until control returns to the loop but before paint/timers. Do not use it to schedule long work — microtasks starve the loop, including rendering (see `promises-and-event-loop.md`).

## Failure modes

- `await` in a loop where the iterations are independent — N× latency for no reason.
- `Promise.all` where one rejection should not discard the rest; the discarded rejection then crashes the process.
- Floating promises: the rejection surfaces far from the code that caused it.
- Swallowing with `catch(() => {})` or a `catch` that only logs at the wrong level.
- Wrapping a promise-returning function in `new Promise` for no reason — the deferred anti-pattern; it adds a layer that can resolve twice.
- Cancellation that only cancels the promise, not the underlying operation.
- `setTimeout` callbacks that throw: the exception lands in the global handler, far from the throwing code.