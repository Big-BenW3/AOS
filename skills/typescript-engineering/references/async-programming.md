# Asynchronous Programming in TypeScript

TypeScript does not change asynchronous semantics — promises, rejection, and the event loop behave exactly as they do in JavaScript (`skills/javascript-engineering/references/promises-and-event-loop.md`). TypeScript's job is to make the *shape* of asynchronous code visible: what resolves to what, what rejects how, when work runs in parallel, and how cancellation satisfies the type system. This file is about typing all of that.

## Typing promises

An `async` function's return type is inferred as `Promise<T>` where `T` is the awaited value type. The annotation belongs on the function, not inside the body:

```ts
// Bad: Promise-of-Promise confusion, and the annotation is a lie if any path throws.
function load(id: string) {
  return fetchUser(id).then((u) => u.name);   // returns Promise<string>, fine,
}                                             // but the reader must inspect the chain

// Good: explicit on the boundary, honest about the failure mode.
async function loadName(id: UserId): Promise<string> {
  const user = await loadUser(id);            // throws on failure; see below
  return user.name;
}
```

Rules:

- Annotate the *resolved* type (`Promise<string>`), never the promise type itself (`Promise<Promise<string>>` — the compiler flattens it anyway; the double wrap is a reader tax).
- `await` unwraps one layer. `Promise.all([...])` returns `Promise<[A, B, C]>` — a tuple, preserving per-element types. Never annotate it as `Promise<any[]>`.
- A function that returns a union of sync/async (`T | Promise<T>`) is valid but forces every caller to `await` unconditionally. Declare `Promise<T>` or `T`, not both, unless the API genuinely accepts both.
- `void` returns: an `async` function returning `void` still returns `Promise<void>`. Callers that ignore it create a floating promise (below).

## The floating-promise problem

An un-awaited promise is a silently detached program: its rejection escapes to the global handler, its ordering is unobserved, and its result is discarded by accident rather than design.

```ts
saveRecord(record);                    // floating: rejection is unhandled, result ignored
void saveRecord(record);               // explicit discard: legal, and reviewable

// Correct: the caller decides what "fire and forget" means.
fireAndForget(saveRecord(record));     // the function owns the rejection handling
```

Rules:

- Enable `no-floating-promises` (typescript-eslint). It converts an entire defect class into a lint error.
- `void promise` is the explicit-discard idiom — the `void` operator marks the intent. It must be accompanied by the promise being handled *somewhere*: either the callee never rejects, or a `.catch` is attached inside the callee, or the discard is documented.
- Never "fix" a floating promise by `await`ing inside a loop you do not control (see serialisation below) and never by attaching an empty `.catch` — that is a swallowed error (see `error-handling.md` and `RULEBOOK/CODE-QUALITY.md` §4.2).

## Concurrency: `all` vs `allSettled` vs sequential

Three tools, three semantics. Choose by what should happen when one call fails:

```ts
// Promise.all — fails fast: the first rejection rejects the aggregate,
// the other results are discarded (and their rejections become unhandled).
const [user, prefs] = await Promise.all([loadUser(id), loadPrefs(id)]);

// Promise.allSettled — never rejects; per-call outcome typed as a discriminated union.
const results = await Promise.allSettled([loadUser(id), loadPrefs(id)]);
for (const r of results) {
  if (r.status === "fulfilled") use(r.value);
  else report(r.reason);              // reason: any (or unknown with useUnknownInCatchVariables)
}

// Sequential — only when order or shared-state safety requires it.
const steps = [stepOne, stepTwo, stepThree];   // strictly ordered dependency
for (const step of steps) await step();
```

Rules:

- Default to `Promise.all` for independent work whose combined success is required. Independent sequential `await`s in the same function are the most common async performance defect in TypeScript codebases.
- Use `allSettled` when partial success is meaningful: batch jobs, dashboard loads, any "report per item" operation. Check `status` before touching `value`.
- `Promise.all` with an empty array resolves immediately to `[]` — no special case needed.
- `Promise.race` returns the *first settled* promise, including a rejection. It is a timeout/cancellation primitive (below), not a "fastest wins" helper for ordinary work.
- Promise combinators over a dynamic array preserve types: `await Promise.all(ids.map(load))` is `User[]`, not `any[]`. Do not annotate away the precision.

## Serialisation is a decision

```ts
// Bad: N sequential round trips where the work is independent.
for (const id of ids) {
  results.push(await loadUser(id));
}

// Good: parallel, bounded if the set is large.
const users = await Promise.all(ids.map((id) => loadUser(id)));
```

The runtime mechanics (microtask draining, why `await` in a loop serialises) live in `skills/javascript-engineering/references/promises-and-event-loop.md`. The typing consequence is here: `await` inside a loop typed as `Promise<User[]>` is correct but slow; the parallel form types identically and must be your default unless the loop body has a genuine ordering constraint.

For large fan-out, bound the concurrency (a small semaphore/queue around the mapper) — unbounded `all` over thousands of IDs will exhaust sockets. The type system cannot express the bound; the comment must.

## Cancellation with `AbortSignal`

`AbortController`/`AbortSignal` is the platform cancellation primitive and `fetch` accepts it directly. Type the signal into your async signatures rather than relying on `any`:

```ts
type LoadOptions = {
  readonly signal?: AbortSignal;
  readonly timeoutMs?: number;
};

async function loadUser(id: UserId, options: LoadOptions = {}): Promise<User> {
  const res = await fetch(`/api/users/${id}`, { signal: options.signal });
  if (!res.ok) throw new UserLoadError(id, res.status);
  return decodeUser(await res.json());         // validation per type-safety.md
}

// Composing timeouts with cancellation — the platform way:
const controller = new AbortController();
const timeout = setTimeout(() => controller.abort(), options.timeoutMs ?? 0);
try {
  return await loadUser(id, { signal: controller.signal });
} finally {
  clearTimeout(timeout);
}
```

Rules:

- Aborting a rejected fetch surfaces an `AbortError` DOMException. Distinguish it from genuine failures before reporting or retrying: `err instanceof DOMException && err.name === "AbortError"`, or `controller.signal.aborted` after a rejection.
- `AbortSignal.any([...])` (newer — verify availability for your target runtime before relying on it) composes signals. Label version-dependent usage; on older runtimes, forward manually.
- A cancelled operation must leave state consistent: no partial write committed, no half-updated cache. Cancellation is an error path, and error paths have defined behaviour (ENGINEERING-PHILOSOPHY §2.2).
- Never abort-and-swallow. An aborted call that leaves a stale value in a store is a defect the type system happily types as success.

## Async iteration and `for await`

Async iterables (`AsyncIterable<T>`, `AsyncGenerator<T, TReturn, TNext>`) are for streamed or lazily produced values:

```ts
async function* paginate(first: string): AsyncGenerator<Page> {
  let cursor: string | undefined = first;
  do {
    const page = await loadPage(cursor);
    yield page.items;              // typed as the yielded element
    cursor = page.next;
  } while (cursor);
}

for await (const page of paginate(firstId)) {
  index(page);                      // sequential by construction; parallelise deliberately
}
```

Rules:

- `for await...of` also accepts sync iterables (it awaits each element). That convenience hides inconsistent return types — keep the source homogeneous.
- `AsyncGenerator` has three type parameters; the third (`TNext`) is rarely used. Annotate `AsyncGenerator<Yield>` unless you implement a custom protocol.
- Breaking out of `for await` runs the generator's `finally` — put cleanup (abort, close the stream) there.
- Errors thrown inside the generator reject the consumer's `await`, exactly like a rejected promise. Handle per `error-handling.md`.

## Top-level await

Available in ES modules (`module: esnext`/`nodenext` and appropriate `target`). It blocks module evaluation for every importer, so it is a topology decision, not a style choice:

- Legitimate: a single module that must resolve configuration or a connection before exporting, where every importer genuinely needs it (a CLI entry, a server bootstrap).
- Not legitimate: inside a library's utility module, where one importing module turning async forces the whole import graph to become async.

Type the module's exports as the awaited values; the compiler enforces that importers are inside an async context or another top-level await.

## Error typing

Every async signature must state what failure means:

```ts
// Vague: callers cannot distinguish network, auth, or not-found.
async function loadUser(id: string): Promise<User | null>

// Explicit: failure is typed, success is typed, null is a real state.
async function loadUser(id: UserId): Promise<User | UserNotFoundError>
```

The full contract — typed error classes, result types, `cause`, exhaustiveness — is `references/error-handling.md`. The async-specific rules:

1. An `async` function that throws has `Promise<T>` as its *declared* type but effectively returns a union with rejection. Either catch and narrow to a `Result` type internally, or document the thrown types.
2. `catch (err)` gives `unknown` under `useUnknownInCatchVariables`. Narrow before use; never `err as Error` without a check.
3. Rejections inside `Promise.all` that are not observed become unhandled rejections. Prefer `allSettled` when the unobserved rejections are expected.

## Thenables and interop

A thenable (any object with a callable `then`) is awaitable in JavaScript; TypeScript models the promise-like contract narrowly. Interop rules:

```ts
// A library handing you a foreign thenable: await it, do not type it as Promise.
const value = await foreignThenable;           // awaited to the settled type; fine

// Typing your own API as a promise? Return a promise, not a custom thenable class.
function load(): Promise<Item> { /* ... */ }   // consumers get then/catch/finally for free

// A custom thenable class is a callback in disguise. Never return one from a typed API.
```

## Async generators and disposal

Async generators (`AsyncGenerator`) carry cleanup in their `finally`; explicitly-awaited disposal (`await using` in newer runtimes — verify the target floor before relying on it; label version-dependent) covers deterministic cleanup of resources:

```ts
async function* stream(client: Client): AsyncGenerator<Chunk> {
  try {
    while (client.connected) {
      yield await client.read();
    }
  } finally {
    await client.close();              // runs on break, return, and throw — guaranteed
  }
}

for await (const chunk of stream(client)) {
  if (enough) break;                   // break runs the finally: the connection closes
}
```

Rules:

- Put `abort`, `close`, `disconnect` in the `finally` of an async generator, and `break` becomes safe.
- For non-generator resources, an explicit `try/finally` is the portable form; `await using` is the newer ergonomic form with a real floor.
- A generator that yields without a `finally` leaves the resource open when the consumer stops early — the "cancelled but still running" defect at generator scale.

## Retry and timeout typing

```ts
type RetryPolicy = {
  readonly attempts: number;
  readonly baseDelayMs: number;
  readonly signal?: AbortSignal;
};

async function withRetry<T>(operation: (signal: AbortSignal) => Promise<T>, policy: RetryPolicy): Promise<T> {
  let lastError: unknown;
  for (let attempt = 1; attempt <= policy.attempts; attempt += 1) {
    const controller = new AbortController();
    policy.signal?.addEventListener("abort", () => controller.abort(), { once: true });
    try {
      return await operation(controller.signal);
    } catch (err) {
      lastError = err;
      if (err instanceof DOMException && err.name === "AbortError") throw err;   // not retryable
      await delay(policy.baseDelayMs * 2 ** (attempt - 1), policy.signal);
    }
  }
  throw new RetryExhaustedError(`failed after ${policy.attempts} attempts`, { cause: lastError });
}
```

Rules:

- The policy is a value, not configuration globals — the retry decision stays at the call site (CODE-QUALITY §4.1).
- Exponential backoff with jitter in production; the type system neither computes nor checks the delay. The comment states the behaviour.
- Aborts propagate through the abort listener; a retry loop that ignores its signal retries work the user already cancelled.
- ENGINEERING-PHILOSOPHY §3 governs the retry itself: retry logic is prohibited "unless the dependency is one that fails, and you have defined the failure behaviour." Idempotency is a precondition, not an afterthought.

## Failure modes

- Sequential `await` in a loop over independent work — the most common async performance defect, invisible in the types.
- `Promise.all` where one rejection should not discard the rest; the discarded rejections then crash the process.
- Floating promises: unhandled rejection arrives 200ms later with no stack of usefulness.
- `Promise.race` as a timeout without an `AbortController` — the loser keeps running and its state changes land after "cancellation."
- `any` typed catch blocks, or `err as Error` without narrowing, losing the compiler's `unknown` discipline.
- `for await` over an unbounded async iterator in a request handler — a slow upstream now controls your memory.
- Ignoring cancellation in cleanup paths: aborted fetch, committed partial write.