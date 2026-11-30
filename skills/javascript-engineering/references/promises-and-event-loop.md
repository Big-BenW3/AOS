# Promises and the Event Loop

The mechanics of *when* JavaScript runs what. Every ordering bug, every stalled render, every "why is my value undefined here" question resolves on this page. Learn the four facts and the rest is bookkeeping.

MDN Promises guide: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide/Using_promises

## The model

One call stack. One event loop. Three things feed it:

1. **The call stack** — synchronous execution only. Whatever is here runs to completion; nothing else in the world happens while it runs.
2. **The microtask queue** — promise reactions, `queueMicrotask`, mutation observers, and in Node, `process.nextTick`. Drained **completely** before anything else, between every macrotask and before rendering.
3. **Macrotask queues** — timers (`setTimeout`/`setInterval`), I/O callbacks, message events, `MessageChannel` posts, `requestAnimationFrame` (which is also tied to the rendering steps).

The loop: run a macrotask → drain the entire microtask queue → repeat. If the microtask queue keeps refilling (a `.then` that schedules another `.then`), the loop never advances to the next macrotask. That is starvation, and it is a real failure mode, not a theoretical one.

## Microtask vs macrotask, demonstrated

```js
console.log("1 script start");

setTimeout(() => console.log("6 timeout"), 0);
queueMicrotask(() => console.log("4 microtask"));

Promise.resolve().then(() => console.log("5 promise then"));

console.log("2 script end");
// Output, exactly:
// "1 script start", "2 script end", "4 microtask", "5 promise then", "6 timeout"
```

Wait — order between `queueMicrotask` and `Promise.resolve().then` is **registration order**: both are microtasks; the queue is FIFO. So the microtask (4) runs before the promise reaction (5) because it was scheduled first, then the timer (6) runs last because timers are macrotasks. The invariants:

- All synchronous code ("1", "2") runs before any microtask.
- All microtasks run before the next macrotask.
- A `.then` callback scheduled inside a `.then` callback is another microtask, and still runs before the next timer.

## Why `await` in a loop serialises

`await x` suspends the enclosing function and schedules its continuation as a microtask. Control returns to the caller; the loop body's next iteration cannot start until the awaited promise settles and the microtask runs.

```js
// Serial: request 2 starts only after request 1 completes. Total ≈ sum.
for (const id of ids) {
  results.push(await load(id));                  // each await blocks the next iteration
}

// Parallel: all requests start before any await. Total ≈ max.
const results = await Promise.all(ids.map(load));
```

This is not a bug in `await` — it is a guarantee, and it makes dependency chains (`b` needs `a`'s result) trivially correct. The defect is using it where the work is independent. The fix is structural: map to an array of promises first, `await` the aggregate.

## Starvation: when microtasks never end

Any microtask that schedules more microtasks starves the loop:

```js
// Starvation: each then queues another then; the loop never reaches timers or rendering.
function spin(value) {
  if (value > 1e6) return;
  Promise.resolve(value).then(spin);     // renders nothing, processes no I/O, forever
}

// Long synchronous work starves identically — no microtask can run while it is on the stack.
function heavy(n) { let total = 0; for (let i = 0; i < n; i += 1) total += i; return total; }
```

Symptoms: the page freezes (no paint, no input), timers fire late or not at all, network completions queue. Fixes:

- **Chunk the work.** Process a batch, yield with `setTimeout(fn, 0)` (or `MessageChannel`), process the next. Batching preserves responsiveness at the cost of total time.
- **Move the work off the thread.** Workers in the browser (`Worker`), `worker_threads` in Node. The work still runs; the loop stays free.
- **Yield primitives:** `setTimeout(fn, 0)` (a macrotask — guarantees the browser can render), `MessageChannel` (a macrotask without the ~4ms timer clamp — see below), `scheduler.yield` (very new, verify availability before relying on it — PROBLEM-SOLVING §5).

```js
// Chunked processing with a real yield between chunks.
async function processAll(items, size = 50) {
  const out = [];
  for (let i = 0; i < items.length; i += size) {
    out.push(...items.slice(i, i + size).map(transform));
    await new Promise((resolve) => setTimeout(resolve, 0));   // macrotask: allows paint
  }
  return out;
}
```

## Blocking the event loop

Any synchronous code on the stack blocks everything: UI updates, input handling, timers, network callbacks, `requestAnimationFrame`. It is one thread.

Common blockers:

- Large synchronous loops over data (rendering 100k rows in one pass).
- `JSON.parse`/`JSON.stringify` on very large payloads — unavoidable sometimes; move to a worker.
- Regular expressions with catastrophic backtracking.
- Synchronous `localStorage` access on a large/slow store (it is synchronous I/O finished inside the loop).
- A synchronous dependency imported at module scope that scans a large directory (Node startup).

The budget: one task should finish in tens of milliseconds. If a task needs more, chunk it or move it. The Long Tasks API and `performance.now()` measure real violations in the browser; Node's `perf_hooks` measures the runtime. Never guess a number — measure.

## Rendering and input timing

Browsers interleave rendering with the loop: style, layout, paint, then composite, roughly once per frame (~60Hz). `requestAnimationFrame` callbacks run **before** the rendering steps of the frame — which is why it is the right home for DOM reads that update visuals, and why reading layout in `rAF` and writing in a task creates layout thrash instead.

```js
// rAF: visual updates, aligned to the frame. Not a timer.
function updateLoop(timestamp) {
  drawFrame(timestamp);
  requestAnimationFrame(updateLoop);
}
requestAnimationFrame(updateLoop);
```

Rules:

- DOM **writes** in `requestAnimationFrame`, batched; DOM **reads** (offsetWidth, getBoundingClientRect) forced between writes flush layout synchronously. Group reads; group writes.
- Input handlers (`click`, `input`) are tasks. Fast handlers stay fast; anything expensive inside them delays the frame. Defer the expensive part with `queueMicrotask`-then-`rAF`, or drop the frame's work.
- A 300ms synchronous task in a click handler is a 300ms frozen page. Users experience it as "the site is broken" far below the number at which the *code* looks fine.

## Timers: `setTimeout` vs `setInterval`

| | `setTimeout` | `setInterval` |
|---|---|---|
| Fires | once, after at least the delay | repeatedly, every ~delay |
| Guarantee | minimum, not exact — subject to loop availability | drift: intervals accumulate; a slow callback stacks or skips |
| Correct for | deferral, yielding, timeouts | only self-correcting patterns |

Rules:

- `setInterval` with work whose duration varies will drift. Prefer a self-rescheduling `setTimeout`:

```js
function poll(fn, delayMs) {
  fn().finally(() => setTimeout(() => poll(fn, delayMs), delayMs));
}
```

- Nested `setTimeout(fn, 0)` before depth 5 is fast (~1ms); deeper is clamped to 4ms minimum per spec. Design as if there is a floor.
- Timer ids are numbers (browsers) or `Timeout` objects (Node) — clean up with `clearTimeout`/`clearInterval` by identity, and always on teardown.
- Never use `setTimeout` for "wait for the DOM/state to settle" — use microtasks/`queueMicrotask` or framework lifecycle, not a delay you hope is enough. A timer-based race is a defect with latency as its trigger.

## `MessageChannel` and yielding without the timer clamp

`MessageChannel` messages are macrotasks with no 4ms clamp and no priority penalty — the yield primitive used inside framework internals:

```js
const channel = new MessageChannel();
channel.port1.onmessage = () => { /* resume yielded work */ };
function yieldToLoop() {
  return new Promise((resolve) => {
    channel.port1.onmessage = () => resolve();
    channel.port2.postMessage(undefined);
  });
}
```

Use it inside long-task chunkers when the ~1–4ms timer cost matters; `setTimeout(0)` is acceptable and clearer for most work. `MessageChannel` is also the transfer format for `postMessage` between workers, windows, and Node `worker_threads`.

## Node's additions to the same model

Node has the same two-queue shape with extra phases and two quirks: `process.nextTick` callbacks run **before promise microtasks** (they have their own, higher-priority queue — a genuine difference from the browser), and timers are phase-based rather than a single macrotask queue. Full detail: `node-runtime.md`.

## Ordering guarantees, in one table

| A | B | Guarantee |
|---|---|---|
| Sync code | Anything scheduled from it | Sync code finishes first — always |
| Microtask | Microtask (later registration) | FIFO within the queue |
| Microtask | Macrotask (any) | All microtasks first — a `.then` beats a `setTimeout(0)` |
| Macrotask (timer) | `rAF` callback | Ordering is per-frame; `rAF` runs with rendering, timers in their phase |
| Two `setTimeout(fn, 0)` | Each other | In registration order (both macrotasks), subject to clamping |
| A promise reaction | The `await` continuation that scheduled it | The reaction first; the continuation is itself a microtask |
| `process.nextTick` (Node) | Promise microtask (Node) | nextTick first, in Node only |
| `setImmediate` (Node) | `setTimeout(0)` (Node) | Inside an I/O callback, `setImmediate` first; at top level, unspecified |
| Chained `then` | Sync code after the chain | All `.then` callbacks run after the synchronous code completes |

## One frame of a browser, in order

```
macrotask (input/timer/I/O) → drain microtasks → requestAnimationFrame callbacks
→ style recalculation → layout → paint → composite → (repeat at frame deadline)
```

Consequences worth memorising: `rAF` work lands before layout, so reading layout after a `rAF` write batch costs nothing; microtasks never get a frame (they drain between the macrotask and `rAF`); and a slow paint makes the *next* macrotask late — a cost paid by the loop, not by the frame's code.

Long tasks (over 50ms) also delay the next frame. In the browser, the Long Tasks API measures them; in Node, `perf_hooks` measures loop lag. The numbers you report come from those measurements, never from intuition (DELIVERY-STANDARDS).

## Each worker has its own loop

`Worker` (browser), `worker_threads` (Node), and service workers each own a call stack, a microtask queue, and macrotask queues. Consequences:

- Blocking one worker's loop freezes only that worker. This is the escape hatch for CPU-bound work — move the work, keep the UI loop free.
- Coordination across loops is asynchronous by construction: `postMessage` (structured clone) plus a message event on the other side. `SharedArrayBuffer` gives shared memory (with real synchronisation obligations) but not shared control flow.
- Timers in one loop never fire in another. A "5 second timeout" means nothing across a `postMessage` boundary unless it is implemented in the receiving loop (or with a shared clock like `Date.now()` compared after a reply).
- Debugging: a worker that appears to hang has the same starvation shapes as the main loop (recursive promises, CPU work) — profile it separately.

## Case study: a starved tab

The symptom chain, from user report to cause, as an exercise in the mechanics:

**Report:** "the page freezes on load; clicks do nothing for about a second; then everything works."

**Trace:** The app renders a list of 20k items, computed in a `.then` chain. Each `then` calls a transform that schedules the next `then`. The microtask queue therefore never empties: macrotasks — including input, timers, and the frame's `rAF` — are starved until the chain finishes. Rendering, messages, and network completions are all macrotasks; all wait.

**The wrong fixes** (each misses the mechanism):

- "Make the data smaller" — the total work is unchanged; the freeze is shorter and still exists.
- "Add `await sleep(0)` between items" — a `setTimeout(0)` per item is a macrotask, so the loop *can* advance; correct shape, but 20k timers has its own floor cost.
- "Use a web worker" — correct if the work is genuinely CPU-bound; overkill for a render that a chunking pass fixes.

**The right fix:** chunk the transform into batches of ~100, `await` a yield between batches so rendering and input resume; if the transform itself is the bottleneck (measured), move it to a worker. Both fixes follow from one mechanism: the microtask queue must empty for the loop to advance, and your batch boundary is what lets it.

**The lesson:** when a page "hangs then catches up," suspect the microtask queue before the network. Measure loop availability (frame timing, input latency), not function duration.

## Failure modes

- Assuming `.then` callbacks run "later" in a way that paints between them: microtasks all run before paint.
- Using `setTimeout(0)` to order work after a promise: a microtask (`queueMicrotask`) is the right tool, and the timer will run *after* rendering, changing behaviour.
- `setInterval` for variable-duration work; the drift compounds into duplicated or skipped ticks.
- A `.then` chain that reschedules itself, starving rendering — the tab is "responsive to clicks" only after the loop pauses.
- `requestAnimationFrame` as a timer for non-visual work; it stops firing when the tab is hidden.
- Reading layout inside a loop that writes layout: forced synchronous reflow per iteration, an O(n²) frame.