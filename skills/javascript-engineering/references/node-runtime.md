# Node Runtime

Node is the same event loop as the browser, wrapped in different globals, extra loop phases, and a process lifetime that must be managed deliberately. This file covers what differs, and the four things that cause most Node-specific defects: `process.nextTick`, streams, process shutdown, and the Buffer/typed-array boundary.

Node.js API docs: https://nodejs.org/docs/latest/api/

## The Node event loop

Same two-queue structure as the browser (call stack; microtask queue; macrotask/task queues), plus **phases**: timers, pending callbacks, idle/prepare, poll, check (`setImmediate`), close. Each iteration runs the phases in order, draining the microtask queue between phases and after each callback.

The practical consequences:

- Timers (`setTimeout`) fire in the timers phase; their precision depends on loop availability, not on wall-clock scheduling.
- `setImmediate` fires in the check phase — after I/O callbacks of the current iteration. `setTimeout(fn, 0)` vs `setImmediate(fn)` ordering differs by context (top level: non-deterministic; inside an I/O callback: `setImmediate` first). Use `setImmediate` to run after I/O, `setTimeout` to run after a delay.
- `process.nextTick` is **not** the next iteration's tick — it is a dedicated queue with higher priority than promise microtasks, drained before them, and it can starve the loop exactly like a recursive promise chain. Recursive `process.nextTick` is the classic Node hang.

## `process.nextTick` vs microtasks

```js
process.nextTick(() => console.log("nextTick"));
Promise.resolve().then(() => console.log("microtask"));
setTimeout(() => console.log("timer"), 0);
// Order: "nextTick", "microtask", "timer" — nextTick drains before promise microtasks.
```

Rules:

- Prefer `queueMicrotask` (matches browser semantics) or `setImmediate` (after I/O). `process.nextTick` is for Node internals and the rare case where a callback must run before any promise reaction. Using it "to be safe" inverts the intended priority.
- Both queues drain fully before the loop advances: infinite construction in either starves I/O and rendering. A recursive `nextTick` chain will wedge the process with a 100%-CPU profile and no error.

## Streams

Node's streams are the answer to processing data larger than memory: `Readable` (source), `Writable` (sink), `Transform` (both), `Duplex` (both, independent). The mechanism that keeps them memory-safe is **backpressure**: a readable produces at whatever rate; the writable signals when to slow down.

```js
import { createReadStream, createWriteStream } from "node:fs";
import { pipeline } from "node:stream/promises";
import { createGzip } from "node:zlib";

await pipeline(
  createReadStream("./data.jsonl"),
  createGzip(),
  createWriteStream("./data.jsonl.gz")
);
```

Rules:

- **`stream/promises` `pipeline`** is the correct composition API: it forwards errors from every stream, and it destroys the remaining streams on failure. Hand-wired `.pipe()` chains do not propagate errors and leak file descriptors on partial failure — never use `.pipe()` for anything with an error path.
- In a `Transform` implementation, respect backpressure: if `readable.push()` returns `false`, wait for `drain` before continuing. Ignoring it converts bounded memory into unbounded memory.
- Consume a `Readable` async-iterably where possible (`for await (const chunk of stream)`) — it handles pause/resume and errors; the `data`/`end` events are the manual path.
- Never buffer a full stream into memory "to parse it." Stream, or use a bounded window (streams + a buffer cap).
- Object mode (`objectMode: true`) carries any value on the stream; the chunk bounds are still yours to enforce.

Backpressure failure looks like: memory climbing under load, event-loop lag growing with request rate, a process that OOMs only in production. It is the single most common Node scaling defect.

## `fs/promises` and the file system

- `node:fs/promises` for promise APIs; the callback `fs` for interop with callback-native libraries (promisify once — `node:util.promisify`).
- `fs.mkdir(path, { recursive: true })` replaces `mkdirp`; `fs.rm(path, { recursive: true, force: true })` replaces `rimraf`; `fs.readFile`/`writeFile` with encoding options replace most `graceful-fs`-era patterns (`fs.promises` already has `flag: "a"`, `flush`, etc.).
- `fs.watch` is OS-dependent and inconsistent in recursive mode — for polling-style work use a library or an explicit interval with stat calls, and state the choice.
- Atomic file writes (config, caches, lockfiles): write to a temp file, `rename` (atomic on the same filesystem). Writing directly means a crash can truncate the real file.
- Large files stream; small files read. `readFile` on a 2GB file is a memory bug.

## Worker threads vs cluster

| | `worker_threads` | `cluster` |
|---|---|---|
| Model | Threads in one process, `postMessage` (structured clone) | Processes forked from the primary, sharing the port |
| Memory | `SharedArrayBuffer` possible | Full isolation per process |
| Use for | CPU-bound work, sandboxed execution | Scaling an HTTP server across cores |
| Shared state | Explicit transfer only | None — serialize everything you share |

Rules:

- **Scale I/O servers with `cluster`** (or a process manager — pm2/systemd running multiple instances): the event loop is already efficient; the bottleneck is CPU per request and memory.
- **Move CPU-bound work to `worker_threads`** (parsing, image/PDF work, crypto, big JSON). The loop must stay free; that is the whole value of a worker.
- Passing data to a worker copies via structured clone. For large data, transfer the `ArrayBuffer` (sender loses it) or share via `SharedArrayBuffer` with a synchronisation discipline — transferring your way to "zero-copy" is the correct code path.
- Workers have their own event loop and their own microtask queue; `process.nextTick` priority applies in each. Blocking work inside a worker starves the worker's own loop (the main process is protected by the isolation) — measure loop lag per thread.
- Worker startup, pool size, and task routing are a Level 2 decision with real cost; write the pooling code once, measure, do not "just spawn a worker per request."

## `Buffer` vs `Uint8Array`

`Buffer` is Node's `Uint8Array` subclass with extra semantics. Modern rule: **think in terms of `Uint8Array`/`ArrayBuffer` and use `Buffer` only at Node boundaries.**

- `Uint8Array` is the platform type: it is what `fetch` bodies give you, what `structuredClone` transfers, what Web Crypto takes, what `postMessage` shares. Code using `Uint8Array` runs in browsers, workers, and Node.
- `Buffer.from(string)`, `Buffer.from(array)`, `buf.toString("utf8")`, `buf.subarray()` are Node-only conveniences; `Buffer` instances *are* `Uint8Array`s, so passing one to a platform API works — the reverse (`Uint8Array` where Node extras are needed) requires `Buffer.from(view.buffer, view.byteOffset, view.byteLength)` or `Buffer.from(view)`.
- **`new Buffer(...)` is deprecated and dangerous** (its behaviour depends on argument type; `new Buffer(number)` allocates uninitialised memory). Never write it. Recognition matters when reading old code.
- Text conversion must name the encoding (`buf.toString("utf8")`); byte-length of a string is `Buffer.byteLength(str, "utf8")`. The classic Node defect is slicing a UTF-8 buffer mid-codepoint and producing mojibake — combine buffers with `Buffer.concat` (or accumulate bytes and decode once), never by byte-slicing strings.
- Binary protocol parsing: `DataView` (`getUint32(offset, false)` for big-endian) over a `DataView`-wrapped `ArrayBuffer`; `Buffer.readUInt32BE` is the Node-only equivalent.

## Unhandled rejections and process crashes

Current Node versions (15+) make an unhandled rejection **crash the process by default** — the earlier "warn" behaviour is gone. One floating promise is now an outage:

```js
process.on("unhandledRejection", (reason) => {
  log.fatal({ reason }, "unhandled rejection — a defect in the code, not a policy choice");
  process.exit(1);
});
```

Rules:

- The handler exists to **record and die loudly**, never to keep running. Continuing after an unhandled rejection means running in an unknown state.
- Fix the floating promise (attach a handler, `await`, or `void p.catch(...)`), not the symptom (`asynchronous-programming.md` SKILL-level guidance).
- `uncaughtException` (sync) is the same rule: log and exit. Keep the process supervised (systemd/pm2/container restart) so it comes back.
- In a request handler, an unhandled async rejection is a 500 waiting to happen; in a worker, it is a silent zombie. Either way, handle at the boundary.

## Graceful shutdown

A server that ignores SIGTERM loses in-flight requests and corrupts connections. The shape:

```js
const server = http.createServer(handler);

for (const signal of ["SIGTERM", "SIGINT"]) {
  process.on(signal, () => {
    server.close(() => process.exit(0));                  // stop accepting, then exit
    setTimeout(() => process.exit(1), 10_000).unref();    // forced exit after drain timeout
    // also: drain queues, finish in-flight writes, close pools
  });
}
```

Rules:

- Stop accepting new work first, then finish in-flight work, then exit — with a hard timeout so a stuck dependency cannot make the process immortal (orchestrators escalate to SIGKILL anyway).
- Remove listeners, clear intervals, close pools, `await` the flush of batched writes. Shutdown is an error path: a partial write at shutdown is a corrupted state at startup.
- Health endpoints must reflect "draining" state so load balancers route away before the exit begins.
- `beforeExit` vs `exit` vs signal handlers: `exit` cannot run async work; `beforeExit` is for last synchronous flush; signal handlers are for real shutdown.

## Environment and configuration

- Environment variables arrive as `process.env.X` — always strings, possibly absent. Parse once at startup into a typed config object with validation and defaults (fail loudly on a missing required variable; never at first use inside a handler).
- `process.argv` (raw) vs `import.meta`-relative entry scripts: parse once, validate, then never touch `process.env`/`process.argv` again in business logic — pass the parsed config (no hidden global reads; CODE-QUALITY §4.1).
- Never log secrets (SECURITY §11); redact config before dumping it to a log line.
- `process.cwd()` depends on where the process was started; resolve paths from `import.meta.url` (ESM) or `__dirname` (CJS), not from cwd, when the file location is the truth.

## Exit codes and lifecycle

`process.exit(code)` terminates immediately — no pending microtasks, no `finally` blocks of in-flight work, no flush of buffered writes. Rules:

- **Zero for success, non-zero for failure.** Choose one failure code per failure class and document it (`1` for generic, `2` for usage/config, per project convention — some tools use specific codes; the convention must be stated somewhere discoverable).
- Prefer natural termination (empty event loop) over an explicit exit when there is async work to finish. `process.exit()` in a server handler kills in-flight requests.
- `beforeExit` fires when the loop empties, and cannot run async work (the process is about to end); `exit` is last and synchronous. Real shutdown is the signal-handler pattern above.
- Crash → supervisor restarts (systemd/pm2/container restart policy). The process is the unit of failure; make restarts cheap by keeping startup fast and state externalised.

## Timers and resource leaks

- Timers keep the process alive. A timer whose purpose has ended and whose reference was lost is both a leak and a boot reason to ignore shutdown signals — hold timer ids and clear them deterministically, or `unref()` timers that should not keep the process alive (`setTimeout(...).unref()`).
- `setInterval` without `clearInterval` on shutdown blocks graceful termination with a spinning loop.
- Sockets, file descriptors, and stream handles count against OS limits; the `pipeline` pattern closes them on error, and the server-close pattern releases listeners. A process whose fd count climbs under steady load is leaking — watch `process.resourceUsage()` or `/proc/<pid>/fd` counts in monitoring, not memory alone.

## Environment and configuration, applied

```js
// Once, at startup, into a validated config object:
const config = loadConfig(process.env);        // throws on missing required values, here

function loadConfig(env) {
  const port = Number.parseInt(env.PORT ?? "3000", 10);
  if (Number.isNaN(port)) throw new Error(`invalid PORT: ${env.PORT}`);
  return Object.freeze({ port, nodeEnv: env.NODE_ENV ?? "development" });
}

// Then business logic receives config — no process.env reads inside handlers.
```

Rules:

- Parse at startup, fail loudly (a typo'd env var is a startup crash, not a 500 at 3am).
- Secrets come from the environment or a secret manager — never a file committed, never a default value, never logged.
- Redact before any config dump: log the keys present, not the values.

## Failure modes

- `.pipe()` chains for anything with an error path — errors vanish and descriptors leak.
- `new Buffer()` — uninitialised memory handed to the application.
- Readable streams consumed into an unbounded array "just this once" — the one payload that isn't bounded is the one that OOMs.
- A floating promise inside a `data`/`message` event handler; the unhandled rejection crashes the process two minutes later with an unrelated stack.
- No shutdown handler: in-flight requests dropped on every deploy.
- CPU-bound work on the main thread because "async is fast" — async makes *waiting* cheap, not *computing*.