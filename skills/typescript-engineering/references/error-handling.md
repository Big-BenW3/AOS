# Error Handling in TypeScript

TypeScript gives you two honest ways to report failure — a thrown exception (unchecked at the type level) and a returned error value (fully typed) — plus several dishonest ways to lose an error entirely. Choose the mechanism per module boundary, deliberately. The rules here extend `RULEBOOK/CODE-QUALITY.md` §4.2 (handle explicitly, never swallow, wrap with context) into the type system.

## The three options, ranked by use

| Mechanism | Type safety | Cost | Use when |
|---|---|---|---|
| Typed error classes (`throw`) | Thrown type is invisible in the signature unless documented; catch is `unknown` | Zero at runtime; caller must know or narrow | The failure is exceptional, unexpected, or crosses a framework boundary that already works in exceptions |
| Result type (`return`) | The failure is in the signature: `Result<T, E>` | A wrapper at every layer; `bind`-style plumbing | The failure is *expected* and part of the contract: validation, not-found, validation of user input |
| Callback-error / promise rejection conventions | Library-imposed | — | Inside a library that already defines the convention |

Rules:

- One module, one mechanism. Mixed styles inside one call chain produce handlers that cannot be complete.
- Expected, recoverable, frequent → result type. Unexpected, programming error, dependency crash → exception. Not-found reads are the classic boundary case: see below.
- Whatever you choose, `RULEBOOK/SECURITY.md` §11 governs what leaves the process: no stack traces, SQL, or internal identifiers in a response body.

## Typed error classes

```ts
export class DomainError extends Error {
  constructor(message: string, options?: { cause?: unknown }) {
    super(message, options);
    this.name = new.target.name;       // subclass name survives minification
  }
}

export class UserNotFound extends DomainError {
  constructor(readonly userId: UserId, options?: { cause?: unknown }) {
    super(`user not found`, options);
  }
}

export class SaveFailed extends DomainError {
  constructor(readonly context: string, options?: { cause?: unknown }) {
    super(`save failed`, options);
  }
}
```

Rules:

- `Error` subclassing with `super(message, { cause })` — the `cause` option is the supported way to chain. Set `this.name` from `new.target.name` so the stack and the type identify the concrete failure.
- One hierarchy per bounded module, rooted at one base (`DomainError`). Callers catch the base and narrow with `instanceof` or the discriminant.
- Preserve the cause. Wrapping with `{ cause: err }` keeps the original stack; replacing it destroys forensic evidence (CODE-QUALITY §4.2).
- `readonly` fields on the error carry structured context (which id, which operation) so handlers can branch without parsing the message.

## Result types

```ts
type Result<T, E = DomainError> =
  | { readonly ok: true; readonly value: T }
  | { readonly ok: false; readonly error: E };

// Producers build the failure explicitly — the compiler sees both branches.
function parseAge(raw: unknown): Result<number, string> {
  if (typeof raw !== "number" || !Number.isInteger(raw) || raw < 0) {
    return { ok: false, error: `expected a non-negative integer, got ${String(raw)}` };
  }
  return { ok: true, value: raw };
}

// Consumers narrow — the failure is in the signature, not in the docs.
const parsed = parseAge(input);
if (!parsed.ok) return showFieldError(parsed.error);
use(parsed.value);
```

Rules:

- The discriminated union (`ok`) is the discriminant; narrow before touching `value`/`error`. Never expose both as optional fields — that models eight states where two exist (CODE-QUALITY §3, exhaustiveness).
- A `Result` in the signature documents failure at the call site. An exception documents it in the doc comment, which readers skip and the compiler cannot check. When failure is a normal outcome, the result type is the honest choice.
- Provide small combinators rather than making callers re-check: `map`, `andThen`/`flatMap`, `unwrapOr`. One result module per project, not per team.
- Never return `Result` from deep inside a subsystem that throws: convert once, at the boundary that owns the contract. Do not sprinkle both mechanisms through one call chain.

## Not-found is a design decision

```ts
// Exception style: caller must know the type exists.
async function loadUser(id: UserId): Promise<User> {
  const row = await db.find(id);
  if (!row) throw new UserNotFound(id);
  return row;
}

// Result style: the absence is in the type.
async function loadUser(id: UserId): Promise<Result<User, UserNotFound>> {
  const row = await db.find(id);
  if (!row) return { ok: false, error: new UserNotFound(id) };
  return { ok: true, value: row };
}
```

Pick one per codebase and hold it. The exception style pairs with HTTP frameworks where "not found" maps to a status; the result style pairs with code where absence is an expected branch (search, caches, optional relationships). The failure mode is choosing differently in adjacent modules and forcing every consumer to handle both shapes.

## Exhaustiveness with `never`

When failure states are a union, make adding one a compile error:

```ts
type Failure =
  | { readonly kind: "not-found" }
  | { readonly kind: "forbidden" }
  | { readonly kind: "rate-limited"; readonly retryAfterMs: number };

function toResponse(failure: Failure): Response {
  switch (failure.kind) {
    case "not-found":  return notFound();
    case "forbidden":  return forbidden();
    case "rate-limited": return tooManyRequests(failure.retryAfterMs);
    default: {
      const unhandled: never = failure;      // adding a variant fails the build here
      throw new Error(`unhandled failure: ${JSON.stringify(unhandled)}`);
    }
  }
}
```

Rules:

- The `default` branch must assign to `never` and then throw. Branching to throwing keeps runtime exhaustiveness even if a cast slipped past the compiler.
- The same mechanism guards narrowing: if a narrowing guard makes a value `never`, something upstream has drifted.

## Catching

```ts
// Bad: two swallows.
try { await save(record); } catch {}
const name = (err as Error).message;

// Good: narrow, wrap, rethrow with context.
try {
  await save(record);
} catch (err) {
  if (err instanceof SaveFailed) throw err;                    // already ours, propagate
  throw new SaveFailed(`save(record) failed for user=${record.userId}`, { cause: err });
}
```

Rules:

- `catch (err)` binds `unknown` (with `useUnknownInCatchVariables`, which you have enabled — see `type-safety.md`). Narrow with `instanceof` before reading `.message`.
- Wrap once, at the boundary where context is added, then stop wrapping. Triple-wrapping buries the original stack under three identical `caused by` lines.
- Catch only what you can handle or contextualise. A bare `catch` that rethrows unchanged is noise; a catch that handles nothing at all is a defect (CODE-QUALITY §4.2).
- Errors thrown by a dependency keep their identity across the boundary only if you preserve `cause`. Inspect cause chains for root cause when debugging; log the chain.

## Boundaries: where error strategy lives

```ts
// Service boundary: exceptions out, SECURITY §11 respected.
export async function handler(req: Request): Promise<Response> {
  try {
    return ok(await doWork(req));
  } catch (err) {
    log.error({ err, path: req.url }, "request failed");   // full detail, server-side
    return internalError();                                // generic, client-side
  }
}
```

Rules:

- Convert to a typed error once, at the outermost handler. Inner layers throw typed domain errors; the outer layer maps to transport shape (HTTP status, message).
- Internal detail never crosses the wire. The log keeps the stack; the response keeps a correlation id.
- Framework error boundaries (`error.tsx`, `error.tsx`-style conventions, `ErrorBoundary` in React) exist to keep a failure from blanking the whole surface. They render, they log, and they do not silently pretend success.

## Async and errors

`async` functions report failure by rejection, which `try/catch` around `await` observes. Every rule above applies unchanged; the async-specific traps (unobserved rejections from `Promise.all`, cancellation as an error path, `finally` cleanup) are in `async-programming.md`.

## Error taxonomy per module

A product-sized module typically needs five categories, one mechanism each:

| Category | Example | Mechanism |
|---|---|---|
| Input invalid | malformed request body | Result type at the parse boundary (validation layer) |
| Not found / absent | lookup miss | Result type or a typed error — one convention per module |
| Conflict | duplicate, stale version | Typed error with structured fields |
| Dependency failed | upstream 5xx, timeout | Typed error with `cause` and retry metadata |
| Programmer error | assertion violated, unreachable state | Plain `Error` thrown; fail loudly, never return |

Rules:

- Document the taxonomy in the module's doc comment (CODE-QUALITY §4.3). Callers then know what to `catch` and what to `match`.
- Every category's **user-visible behaviour** is defined: which status, which message shape, what the log keeps. That definition is part of the design, not an afterthought (ENGINEERING-PHILOSOPHY §2.2).
- Internal detail never crosses the wire; the log keeps the stack and the cause (SECURITY §11).

## Converting between conventions

When two modules with different mechanisms meet, convert once, at the seam, explicitly:

```js
// Error-value module calling an exception-throwing dependency:
async function toResult<T>(fn: () => Promise<T>): Promise<Result<T, DomainError>> {
  try {
    return ok(await fn());
  } catch (err) {
    return fail(toDomainError(err));       // one conversion, cause preserved, one place to change
  }
}

// Exception module consuming an error-value module:
const result = await parseAge(input);
if (!result.ok) throw new ValidationError("age", result.error);
return result.value;
```

Rules:

- The converter is named (`toDomainError`) and total: it has a branch for unknown error shapes, because `catch` binds `unknown` in modern settings.
- Never convert back and forth across layers. Pick the boundary where the value crosses; the two modules inside each side speak one language.
- Errors that cross a serialization boundary (worker, process, IPC) lose identity: `instanceof` fails, and only `message`, `name`, `code`, and `cause` (if structured-clone-compatible) survive. Re-establish taxonomy at the receiving side from the structured fields.

## Failure modes

- Empty `catch` blocks — the defect CODE-QUALITY §4.2 calls out by name.
- `catch (err) { throw err; }` around a whole body, adding nothing.
- Catching at the bottom of every layer and logging, so one failure produces four identical log lines.
- Result types with optional `value`/`error` fields instead of a discriminant — unrepresentable combinations become possible.
- `err as Error` in a catch without narrowing (you have `unknown`; use it).
- Reading `err.message` in a handler to decide behaviour. Messages are for humans; branch on the type or the discriminant.
- Losing the original error by constructing a new one without `{ cause }`.