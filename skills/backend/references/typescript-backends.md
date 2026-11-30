# TypeScript Backends

Node and TypeScript backend specifics: framework choice, the process lifecycle, concurrency, typing at the service boundary, and the runtime-specific security items that have no equivalent in a typed frontend. Language-level TypeScript guidance lives in `skills/typescript-engineering/`; this document covers only the parts that differ when TypeScript runs a server.

## 1. Framework selection

| | Fastify | NestJS | Express |
|---|---|---|---|
| **Model** | Schema-first, plugin per concern | DI + decorator modules, framework opinionated | Minimal, middleware chain |
| **Built-in validation** | Yes, via JSON Schema on the route | Yes, via `ValidationPipe` and DTOs | No — you add it |
| **Built-in serialization** | Yes, fast-json-stringify on `response` schemas | No, unless you wire it | No |
| **DI / module system** | No, by design | Yes, first-class | No |
| **Overhead per request** | Lowest | Highest | Low |
| **Choose when** | An HTTP service is the deliverable | Team size or modularity requirements genuinely need the DI structure | The project already runs Express and the rewrite is not justified |

Choose Fastify for a lean HTTP service. Choose NestJS only when its DI and decorator structure maps to a real team-size or modularity requirement, not as a default (`skills/product-engineering/references/technology-selection.md` §1). Choose Express when the codebase is already Express — a migration for its own sake violates `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9 — but never add Express to a greenfield project, because its missing validation layer is the exact gap that produces `RULEBOOK/SECURITY.md` §4 defects.

Whichever is chosen, the route handler shape in `skills/backend/references/api-design.md` §2 is unchanged. A framework does not change the layering.

## 2. Async patterns

Everything in a Node backend is I/O. Two rules cover almost every defect:

**Never block the event loop.** A synchronous JSON parse of a 40 MB body, a `readFileSync` on a hot path, a bcrypt hash at the wrong cost, or a `while` loop over a large array starves every other request on the process. A CPU-bound section is a defect unless it is isolated in a worker (§7).

**Never fire and forget an unawaited promise.** A response that returns before the write completes is a response that lies.

```ts
// Bad: two requests, one in flight that nobody awaits
app.post("/api/v1/users", async (req, reply) => {
  const user = await createUser(req.body);      // awaited
  sendWelcomeEmail(user.email);                  // fire-and-forget — unhandled rejection here
  return reply.code(201).send(toUserResponse(user));
});

// Bad: parallel by accident, sequential by cost
const a = await loadA(id);
const b = await loadB(id);   // waits for no reason — both are independent reads

// Good: independent work runs concurrently; dependent work is ordered
const [a, b] = await Promise.all([loadA(id), loadB(id)]);
```

`Promise.all` fails fast: one rejection rejects the whole group. That is usually right — if either read fails the request fails. Use `Promise.allSettled` when a partial result is a defined contract, and say so in the response, not in a comment (`skills/backend/references/error-handling.md` §2 row 14).

Two things never to do with a promise: `await` inside a `forEach` callback (the loop does not wait — use `for...of`), and catching at the call site only to rethrow a bare `throw err`, which adds a stack frame and no context (`RULEBOOK/CODE-QUALITY.md` §4.2).

## 3. Connection pools and the process lifecycle

A process is a unit of deployment and a holder of state. Both have to be managed.

### 3.1 Pools are finite and per-process

A PostgreSQL pool with `max: 10` and 8 instances is 80 server connections, not 10. Multiply by every process on the box — the web process, the job worker, the migration runner. Size the pool from the server's `max_connections`, not from how many requests the app can serve, and pool near the server with `pgbouncer` in transaction mode when instance counts grow (`skills/database-engineering/references/postgresql.md` §8).

```ts
const pool = new Pool({
  connectionString: process.env.DATABASE_URL,   // missing at startup = startup failure, not a null
  max: 10,
  idleTimeoutMillis: 30_000,
  connectionTimeoutMillis: 5_000,               // fail fast rather than queue forever
});
```

A `connectionTimeoutMillis` is not optional. Without it, an exhausted pool manifests as requests that hang until the load balancer kills them, and the log shows nothing.

### 3.2 Graceful shutdown

A deployment that kills the process mid-request produces corrupt writes. Handle `SIGTERM`:

```ts
async function shutdown(signal: string) {
  server.log.info({ signal }, "shutting down");
  // 1. Stop accepting new work.
  await server.close();                 // returns a promise that resolves when idle
  // 2. Stop consumers so no new job is picked up mid-drain.
  await worker.close();
  // 3. Drain the database pool.
  await pool.end();
  process.exit(0);
}

for (const signal of ["SIGTERM", "SIGINT"] as const) {
  process.on(signal, () => void shutdown(signal));
}
```

Set `connectionTimeoutMillis` and a `keepAliveTimeout` slightly above the upstream proxy's timeout, or the proxy will reuse a connection the server has already closed and the client will see a reset (`skills/backend/references/api-design.md` §7).

### 3.3 `unhandledRejection` and `uncaughtException`

An unhandled rejection leaves the process in an undefined state: the operation failed, the caller never learned, and the connection may be holding a transaction open.

```ts
process.on("unhandledRejection", (reason, promise) => {
  logger.error({ reason, event: "process.unhandledRejection" }, "unhandled rejection");
  // The process state is now unknown. Log, then exit and let the supervisor restart.
  process.exit(1);
});

process.on("uncaughtException", (err) => {
  logger.fatal({ err, event: "process.uncaughtException" }, "uncaught exception");
  process.exit(1);
});
```

Both handlers exit. Catching `uncaughtException` and continuing is the one genuinely dangerous Node pattern — the process has already thrown from somewhere the runtime could not recover, and every subsequent request is a guess. Log the detail, exit, let the supervisor restart (`RULEBOOK/CODE-QUALITY.md` §4.2: never swallow; the process-level version of a bare `catch {}` is "keep running anyway").

## 4. Streams and large payloads

Buffering a large payload turns a memory-bound operation into an OOM. Use a stream when the input or the output can exceed a comfortable buffer, and always set a size limit first.

```ts
// Bad: the whole upload is in memory as a Buffer
const body = await request.file();        // unbounded if no limit configured

// Good: bounded, and piped straight to storage
app.post("/api/v1/imports", async (request, reply) => {
  const file = await request.file({ limits: { fileSize: 10 * 1024 * 1024 } });
  if (!file) throw new BadRequestError("file required");   // validation first

  await pump(file.file, storage.createWriteStream(file.filename));
  return reply.code(202).send({ jobId });
});
```

```ts
// Server-sent events: a stream out, not a buffered array
app.get("/api/v1/exports/:id/stream", async (request, reply) => {
  reply.raw.writeHead(200, { "Content-Type": "text/event-stream" });
  for await (const chunk of exportRecords(request.params.id)) {
    reply.raw.write(`data: ${JSON.stringify(chunk)}\n\n`);
    if (reply.raw.destroyed) break;          // client went away — stop reading the database
  }
  reply.raw.end();
});
```

Backpressure matters: if you ignore `drain` and keep writing to a slow consumer, you buffer without bound. The `for await` form handles it because it awaits the write's acknowledgement only when the stream signals it is full — prefer it over manual `write` loops.

## 5. TypeScript at the service boundary

Types are documentation that is checked. They cost nothing at runtime, which is also their limit: a type does not exist once the data has crossed the network.

```ts
// The boundary type — what the client actually sends
type CreateUserRequest = {
  email: string;
  displayName: string;
  inviteCode?: string;
};

// The domain type — names the concepts the service reasons about
type UserId = string & { readonly __brand: "UserId" };

type User = {
  id: UserId;
  email: string;
  displayName: string;
  createdAt: Date;
};

// The wire type — explicit fields, never the internal object
type UserResponse = {
  id: string;
  displayName: string;
  createdAt: string;   // ISO 8601, not a Date
};
```

Three rules:

**`unknown` plus a narrowing guard beats `any`.** `unknown` forces the validation to happen; `any` disables the check that would have caught it. At a boundary, the input is `unknown` until a schema has run, and no `as` assertion makes it otherwise (`RULEBOOK/CODE-QUALITY.md` §3).

```ts
// Bad: two lies, no explanation — CODE-QUALITY.md §3
const user = payload.users[0] as User!;

// Good: the invariant is stated and checked
function findUser(payload: SearchResponse, id: UserId): User | undefined {
  return payload.users.find((u) => u.id === id);
}
```

**Serialize explicitly.** `reply.send(user)` sends `passwordHash`, internal flags, and everything added next sprint. Map to `UserResponse` by naming the fields (`skills/backend/references/api-design.md` §6, `RULEBOOK/SECURITY.md` §10).

**Brand the identifiers that must not be mixed.** A `UserId` passed where a `ProjectId` belongs is a real bug class, and a branded nominal type costs one intersection and no runtime.

## 6. Validation and error translation

**Validation is the schema, at the boundary, once.** Zod (or Valibot, or an equivalent schema library) parses at the route edge and the handler receives a typed value. See `validation.md` for the full boundary list and the allowlist discipline; see `RULEBOOK/SECURITY.md` §4 for the requirement.

**Error translation happens in exactly one place.** Domain errors become `ApiError` values in the response mapper, not in each handler (`skills/backend/references/error-handling.md` §4.3).

```ts
// The domain throws typed errors
export class EmailTakenError extends Error {
  constructor(public readonly email: string) {
    super("email already registered");
  }
}

// One translation point, mounted once, for the whole app
app.setErrorHandler<ApiErrorShape>((err, request, reply) => {
  if (err instanceof EmailTakenError) {
    return reply.code(409).send({
      code: "email_taken",
      message: "That email is already registered.",
    });
  }
  if (err.validation) {
    return reply.code(422).send({
      code: "validation_failed",
      message: "The request was not accepted.",
      details: err.validation,        // field-level, never internal
    });
  }
  request.log.error({ err, requestId: request.id }, "unhandled");
  return reply.code(500).send({
    code: "internal_error",
    message: "Something went wrong.",
    requestId: request.id,
  });
});
```

The handler contains none of this. It throws `EmailTakenError` and the mapper decides the status and the body — which is what keeps "one error shape across the API" enforceable rather than aspirational (`skills/backend/references/api-design.md` §3).

## 7. Worker threads for CPU-bound work

Node runs one JavaScript thread per process. A route that spends 200 ms in a hash, a compression, or a parse holds the entire process for 200 ms, and every other request on it waits.

Move the CPU-bound section into a worker:

```ts
import { Worker } from "node:worker_threads";

const worker = new Worker(new URL("./hash.worker.ts", import.meta.url));

async function hashPassword(plain: string): Promise<string> {
  return new Promise((resolve, reject) => {
    worker.once("message", resolve);
    worker.once("error", reject);
    worker.postMessage(plain);
  });
}
```

The cost of a worker is real: postMessage serializes, the worker holds its own memory, and the pool has a finite size. Take it when a measured CPU section is on a hot path — not because the function looks expensive. For password hashing in particular, prefer a native binding (`argon2`, `bcrypt`) that releases the event loop rather than a pure-JS implementation you must isolate yourself (`skills/backend/references/authentication.md` §1).

## 8. Node-specific security items

These have no frontend equivalent and are not covered by types.

### 8.1 Prototype pollution

```ts
// Object.assign uses [[Set]], which invokes the __proto__ setter.
const merged = Object.assign({}, JSON.parse('{"__proto__":{"isAdmin":true}}'));
merged.isAdmin === undefined;   // but Object.prototype.isAdmin is now defined — global poisoning

// Deep-merge helpers are worse: they recurse into the key.
const merged2 = deepMerge({}, JSON.parse('{"__proto__":{"role":"admin"}}'));  // every object inherits
```

Controls:

- **`Object.create(null)` for objects keyed by untrusted strings.** No prototype, no `__proto__`, no `constructor`.
- **Reject the key set** in any code that walks untrusted objects: `__proto__`, `constructor`, `prototype`.
- **Use `Object.hasOwn(obj, key)`**, never `obj[key]`, when the key came from input.
- **Never deep-merge untrusted data** into a plain object. Validate it with a schema instead — a schema drops unknown fields, which includes polluted keys (`validation.md` §3).

```ts
// Bad: a bracket read driven by client input
const field = req.query.field;          // "__proto__"
const value = cache[field];

// Good: prototype-free, and the key is checked
const cache: Record<string, Value> = Object.create(null);
if (!Object.hasOwn(cache, field)) throw new BadRequestError("unknown field");
const value = cache[field];
```

### 8.2 `--frozen-intrinsics`

```bash
node --frozen-intrinsics dist/server.js
```

This flag freezes `Object.prototype`, `Array.prototype`, `String.prototype`, and the other intrinsics, so any attempt to pollute them fails at the write rather than silently succeeding. It is a Node runtime flag and its exact availability and caveats are **version-dependent — verify against the Node version in the target project**. Use it as defence in depth behind `Object.create(null)`; it does not replace schema validation.

### 8.3 The rest of the runtime list

| Item | Rule |
|---|---|
| `eval`, `new Function`, `vm` | Never with untrusted input. `vm` is not a security boundary. |
| `child_process.exec` / `execSync` | Never with a concatenated string. Use `execFile` with an argument array (`RULEBOOK/SECURITY.md` §5). |
| Path construction | `path.resolve(base, userInput)` does not confine. Reject `..` and absolute paths explicitly, then confirm the resolved path starts with the base. |
| `Math.random()` / `Date.now()` | Not a random source for any security value. Use `crypto.randomBytes` (`RULEBOOK/SECURITY.md` §8). |
| ReDoS | A user-supplied regex, or a regex applied to user input with nested quantifiers, is a DoS. Anchor and bound it. |
| Header injection | Reject newlines in values set from input. Set headers through the framework API, not string concatenation. |
| Dependency surface | Every native dependency is a security commitment (`RULEBOOK/CODE-QUALITY.md` §6, `RULEBOOK/SECURITY.md` §13). |

## 9. Related documents

| Document | Relationship |
|---|---|
| `skills/backend/references/api-design.md` | §2 the layering this document's framework choice sits inside; §6 request design |
| `skills/backend/references/error-handling.md` | §4.3 the single translation point; §2 the fourteen cases |
| `skills/backend/references/validation.md` | The schema library's job at the boundary |
| `skills/backend/references/scalability.md` | §4 pooling multiplier, §7 backpressure — the operational consequences of this document's process model |
| `skills/database-engineering/references/postgresql.md` | §8 connection limits and pooling — the other side of the pool sizing |
| `skills/typescript-engineering/` | Language depth: `tsconfig`, narrowing, generics |
| `RULEBOOK/SECURITY.md` | §5 injection, §8 crypto and randomness, §13 dependencies |
| `RULEBOOK/CODE-QUALITY.md` | §3 typing, §4.2 error mechanics |

## Failure modes

- **A synchronous JSON parse or a `readFileSync` on the request path**, starving every other request on the process.
- **Fire-and-forget async work**, so a failure never reaches a caller or a log.
- **`await` inside `forEach`**, so the loop finishes before the work does.
- **No `connectionTimeoutMillis`**, so pool exhaustion presents as indefinite hangs with no error anywhere.
- **No `SIGTERM` handler**, so every deploy drops in-flight requests and truncates writes.
- **`uncaughtException` caught and loop-continued**, leaving the process in an unknown state and serving guesses.
- **Buffering an unbounded upload into memory** instead of piping a bounded stream.
- **`any` at the boundary**, so the validation that was supposed to happen is disabled by the type.
- **`reply.send(user)`** — the internal object, including `passwordHash`, as the response body.
- **Error mapping in every handler**, so the API grows several error shapes and no client can branch.
- **A CPU-bound hash on the event loop**, or a worker pool added before the CPU cost was measured.
- **`Object.assign` onto untrusted-parsed data**, polluting `Object.prototype` for the whole process.
- **`node:vm` used as a sandbox** for anything a request can reach.
- **Express chosen for a greenfield service**, so validation is now a dependency someone must remember to add.