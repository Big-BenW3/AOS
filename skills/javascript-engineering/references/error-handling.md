# Error Handling

JavaScript has three error channels — `throw`/exception, promise rejection, and the callback error argument — and they behave differently in the eyes of the runtime. Choose one per API boundary, deliberately, and never mix them inside one call chain without a documented conversion.

`RULEBOOK/CODE-QUALITY.md` §4.2 is the authority: handle explicitly, never swallow, wrap with context, never expose internal detail to a client.

## Throw vs reject vs callback-err

| Mechanism | Semantics | Failure mode |
|---|---|---|
| `throw` (sync) | Unwinds the stack to the nearest `try`; the caller must catch synchronously | Thrown inside a callback or a promise executor — escapes to the global handler, far from the throwing code |
| `Promise.reject` | A settled promise; propagates through `await`/`then` to the nearest handler | Floating promise: rejection becomes `unhandledRejection`, which **crashes the process in current Node** (`node-runtime.md`) |
| `callback(err, result)` (Node convention) | Convention, not language; propagates only if every callback checks it | Callbacks that swallow the error or forget to propagate it; double-invocation of the callback |

Rules:

- **One convention per API.** A function that both calls back and rejects for the same failure reports some failures twice (unhandled rejection + error path) — pick one.
- `async` functions cannot "throw synchronously" to a caller: an `async` function always returns a promise, so all its failures are rejections. A `setTimeout(() => { throw ... })` throws into the void. This is invisible until production — review for throw sites inside callbacks and timers.
- Converting between conventions is done once, at the boundary (promisify, or a wrapper that rejects on `err`), then the inside of your code speaks one language.

## The `Error` object

The platform's error type is `Error`, with `message`, `name`, and `stack` (a string, captured at construction). The rest of the ecosystem depends on `instanceof Error` being true, `err.message` being a string, and stack being printable — so:

- **Throw `Error` instances, never strings or plain objects.** `throw "network down"` breaks `instanceof`, loses the stack, and reads as a non-error at the log aggregator.
- `Error.captureStackTrace` (V8/Node) is for internal stack-trimming tools; do not reach for it in application code.
- The `cause` option (`new Error(msg, { cause: err })`) is the standard way to keep the original failure reachable.

## `Error` subclassing

```js
class AppError extends Error {
  constructor(message, { cause } = {}) {
    super(message, { cause });
    this.name = "AppError";                 // name survives minification and process boundaries
  }
}

class ValidationError extends AppError {
  constructor(field, reason, options) {
    super(`invalid ${field}: ${reason}`, options);
    this.field = field;                     // structured context; branch on fields, not messages
  }
}

class UpstreamError extends AppError {
  constructor(url, status, options) {
    super(`upstream responded ${status}`, options);
    this.url = url;
    this.status = status;
  }
}
```

Rules:

- One hierarchy per module or service, rooted at one base (`AppError`). Callers catch the base and narrow with `instanceof`.
- Set `this.name` explicitly. `Error` sets `name` from the prototype; a wrapper that rebuilds the prototype loses it — assigning in the constructor is the safe pattern.
- Carry structured context in fields (`field`, `status`, `orderId`) so handlers branch on data. **Never branch on `err.message`** — messages are for humans and change in copy edits.
- `instanceof` fails across realms (iframe, vm, worker, different Node copies of a package). Cross-boundary failure detection uses `err.code`/a discriminant, not `instanceof` — use `code` strings ("ENOENT", "ECONNREFUSED") where the boundary is a process or a worker.

## `AggregateError`

When several operations fail together, one aggregate beats the first error:

```js
const results = await Promise.allSettled(urls.map((url) => fetch(url, { signal })));
const failures = results
  .filter((r) => r.status === "rejected")
  .map((r, i) => new UpstreamError(urls[i], 0, { cause: r.reason }));

if (failures.length > 0) {
  throw new AggregateError(failures, `${failures.length} of ${urls.length} fetches failed`);
}

// Handler: iterate the errors, keep every cause:
} catch (err) {
  if (err instanceof AggregateError) {
    err.errors.forEach((e) => log.error({ err: e }, "individual failure"));
  }
}
```

Rules:

- `AggregateError` (ES2021) is a real `Error` with `.errors` — check the runtime floor.
- Use it in `allSettled` aggregation, fan-out jobs, and any place where "one failed and I stopped counting" hides nine more failures.
- The message must state the count; each member must carry its own context and cause.

## Not swallowing

```js
// Bad: two swallows — the error vanishes and the bug becomes unreproducible.
try { await save(record); } catch {}
await save(record).catch(() => {});                    // promise-flavoured swallow
const data = JSON.parse(maybeBad);                    // throws with no context at all

// Good: narrow, wrap, rethrow with context.
try {
  await save(record);
} catch (err) {
  throw new SaveFailed(`save(record) failed for user=${record.userId}`, { cause: err });
}

// Good: where "ignore this specific error" is the real requirement, say which one:
try { await fs.access(path); } catch (err) { if (err.code !== "ENOENT") throw err; }
```

Rules:

- An empty `catch` is a defect by name (CODE-QUALITY §4.2). Every catch either handles, narrows and rethrows with context, or explicitly ignores one identified error condition.
- `catch` that only logs at the wrong layer turns one failure into four log lines. Log at the boundary that owns the user-visible outcome.
- Wrapping: add context once, at the layer where the context exists (which id, which operation). Stop wrapping after that; a chain of identical "caused by" frames buries the original stack.
- JSON parsing: wrap with `try`/`catch` at the boundary where the document's source is known, or use a validation step that reports the source and offset (schema libraries do this).

## Rethrowing with context

```js
// Wrap only what you can contextualise; propagate what is already yours.
async function charge(order, idempotencyKey) {
  try {
    return await gateway.charge(idempotencyKey, order.total);
  } catch (err) {
    if (err instanceof UpstreamError && err.status === 409) {
      throw err;                                    // already ours, already correct
    }
    throw new ChargeFailed(`charge failed for order=${order.id}`, { cause: err });
  }
}
```

Rules:

- Re-raise errors you cannot contextualise or recover from. "Rethrow to add a log line" is the anti-pattern; log and propagate at the boundary, not at every layer.
- Preserve the cause. Dropping it destroys the trail from the symptom to the origin — the trail is the entire debugging surface.
- Cleanup belongs in `finally`, and `finally` must not throw a second error over the first (write defensively; never let a cleanup failure mask the original).

## Where the strategy lives per layer

| Layer | Convention | Converts to |
|---|---|---|
| Library internals | whichever fits, one convention | `Error` subclass with `cause` |
| Service boundary | `Error` subclasses; one top handler | HTTP status + generic message, log keeps detail (SECURITY §11) |
| Worker/script entry | top-level try or handler | log with full context, non-zero exit |
| Domain logic with expected failures | typed error classes or a result type | documented in the signature |

Expected failures that callers must branch on (validation, not-found, quota) are candidates for a result type — a discriminated `{ ok, value } | { ok: false, error }` shape — so that the failure is in the signature and the compiler enforces the branch. Novel control flow is not worth a hand-rolled result type; a single shared module with small combinators is.

## Errors across serialization boundaries

When an error crosses a `postMessage`, an IPC boundary, or a process boundary (`child_process`, `worker_threads`, worker `error` events), it arrives as data: name, message, code, and any structured-clone-compatible fields. `instanceof` fails; cause chains survive only if the values are cloneable.

```js
// Rebuilding taxonomy at the receiving side:
function toAppError(raw) {
  if (raw && typeof raw.code === "string") {
    return new DependencyError(raw.code, raw.message, { cause: raw.cause });
  }
  if (raw instanceof Error) return new AppError(raw.message, { cause: raw });
  return new AppError(`unserialised failure: ${String(raw)}`);
}
```

Rules:

- At a worker boundary, design the message shape explicitly: `{ ok: false, error: { name, message, code, cause? } }`. Do not rely on the transport to carry class identity.
- Child-process failures arrive with `status`, `signal`, `stderr` — an exit code and text, not an `Error`. Convert deliberately; a non-zero exit with an empty stderr is its own category.
- Never let a serialized error carry data the boundary should not disclose (SECURITY §11): scrub stack traces out of client-facing channels, keep them in the log channel only.

## Review checklist

Applied to a diff that touches failure paths:

- [ ] Every `catch` handles, narrows-and-rethrows-with-context, or explicitly ignores one identified condition.
- [ ] No string throws; no plain objects thrown.
- [ ] Wrapping adds context once per layer; `{ cause }` is preserved; the original is reachable.
- [ ] Handlers branch on type/discriminant/`code`, never on `message` text.
- [ ] Every async rejection has a handler; nothing floats.
- [ ] The boundary between the two conventions (error-value vs exception) is named in a comment.
- [ ] Nothing internal (stacks, SQL, ids) is emitted to a client channel.

## Failure modes

- String throws (`throw "oops"`) — breaks `instanceof`, loses stacks, invisible in aggregators.
- `.catch(() => {})` and empty `try {} catch {}` — the defect CODE-QUALITY names explicitly.
- Wrapping every layer until the original error is five `cause` levels deep and the logs are unreadable.
- Branching on `err.message` — a copy edit breaks the control flow.
- Synchronous `throw` inside a callback or a promise executor; nothing catches it at the call site.
- Redacting causes "for safety" — the safety rule is about what leaves the process (SECURITY §11), not about what the log keeps.