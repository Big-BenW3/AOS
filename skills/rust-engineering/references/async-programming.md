# Async Programming

Rust's `async` is neither threads nor callbacks: it is compiler-generated state machines polled by an executor. The `Future` trait means "I will report `Pending` until I have a value", and every `async fn` you write compiles into an anonymous enum holding each in-flight operation. The consequences of that shape — pinning, cancellation safety, the `Send` requirement of spawned tasks — are the entire content of this document.

Use async **only when the workload is concurrent I/O**. A sequential CLI tool, a script, a batch job, and a CPU-bound library gain nothing from a runtime and lose debuggability (see §10).

## 1. `Future`, `async`/`await`

```rust
use std::future::Future;

fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output>;
```

- A future does **nothing** until polled. Awaiting it on an executor transfers it into the executor's task table; an unawaited future is never polled — like an un-called generator, there is no warning from the compiler, only `unused_must_use` and a debug build that does nothing.
- `async fn foo() -> T` desugars to `fn foo() -> impl Future<Output = T>` (a real type, invisible to callers). Inside it, each `.await` is a suspension point: the future returns `Pending` to the executor, and the executor comes back when the inner future can make progress.
- Between `.await` points your code runs atomically with respect to other tasks on the same executor: no preemption, no data races between tasks, and — critically — **no other task advances while you compute**.
- `async` blocks (`async { ... }`) are anonymous futures. They are the way to build a future conditionally and to `move` borrowed data into it.

## 2. Pinning and `Pin`

`Pin<P>` exists because async state machines may be **self-referential**: a generated future that holds a `&mut` into its own field (an enum of in-flight states) cannot be moved after it has been polled, or the internal pointer would dangle.

- `Pin<&mut T>` guarantees: *if this data has been polled, its address will not change again.*
- **You almost never construct a `Pin` yourself.** Awaiting, and every executor API (`spawn`, `tokio::spawn`, `select!`), takes `impl Future` and pins it internally.
- `Unpin` marks types that are safe to move even when pinned. Almost all named types are `Unpin`; the anonymous compiler-generated future is not.
- `Box::pin(future)` and `std::pin::pin!(future)` are for when you need to store a future by value and hand it to an API that requires `Pin<Box<_>>` (a trait object, `FuturesUnordered`).
- When a signature requires `Pin<&mut T>` — a hand-written `Future` impl or an `UnsafeUnpin`-style API — that is a design conversation, not a typing exercise. Write the `unsafe` (`unsafe impl Future`) only with a `// SAFETY:` comment stating why the data behind the pin never moves after the first poll (`ownership-and-borrowing.md` §8).

## 3. A runtime (`tokio` basics)

`tokio` is a runtime, not a language feature — `async fn` alone does nothing.

```rust
#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let listener = tokio::net::TcpListener::bind("0.0.0.0:8080").await?;
    loop {
        let (socket, _) = listener.accept().await?;
        tokio::spawn(async move { handle(socket).await });     // 'static + Send
    }
}
```

- `#[tokio::main]` builds a multi-threaded scheduler (by default: one worker per core, plus blocking pool) and runs your future to completion. It is the entry point; call it once.
- **`tokio::spawn` requires the future to be `'static` and `Send`.** `'static` because the task may outlive the spawning task; `Send` because the scheduler may run it on any worker thread. These two bounds are why `tokio::sync::MutexGuard` is a problem (it is not `Send`, and it borrows the mutex, which is not `'static`).
- `tokio::task::spawn_blocking` (or `yield_now`) is for genuinely blocking work: file I/O, CPU-bound parsing, a synchronous database driver. The default blocking pool has a cap (version-dependent; do not assume the number) — measure.
- **Multi-threaded `tokio::main` is not the only choice.** A current-thread runtime (`tokio::main(flavor = "current_thread")`) is simpler and fully adequate for sequential clients and tools; a work-stealing multi-thread runtime is for servers. Choose per actual concurrency need, not by default.

Do not mix runtimes in one process. If a library demands `async-std`, that is a dependency decision with consequences (CORE §4.2), not a detail.

## 4. Blocking inside async — the cardinal sin

The executor runs many tasks on a few threads. A blocking call in one task freezes the whole runtime: every other task, every timeout, every health check.

```rust
// BAD: blocks a worker thread for the duration of the request.
async fn load(url: &str) -> Vec<u8> {
    reqwest::blocking::get(url).unwrap().bytes().to_vec()   // same library family, wrong half
}

// BAD: a CPU-bound loop that never awaits, starving all other tasks.
async fn parse_all(chunks: &[Chunk]) -> Vec<Record> {
    chunks.iter().map(|c| c.parse()).collect()             // no await point at all
}

// GOOD: await the I/O.
async fn load(url: &str) -> Result<Vec<u8>, Error> {
    Ok(reqwest::get(url).await?.bytes().await?.to_vec())
}

// GOOD: move the CPU work off the executor.
async fn parse_all(chunks: &[Chunk]) -> Vec<Record> {
    let chunks = chunks.to_vec();
    tokio::task::spawn_blocking(move || chunks.iter().map(|c| c.parse()).collect()).await?
}
```

Every blocking call is a bug until proven otherwise: `std::fs` reads on large files, `std::thread::sleep`, a synchronous database driver (`rusqlite`, `postgres` sync), `println!` in a loop (yes — line-buffered stdout locks), DNS resolution through `ToSocketAddrs`, and a `Mutex` from `std::sync` held across an await (another task on the same thread then deadlocks on it).

The exception ladder, in preference order: use the async version of the call → `spawn_blocking` → a dedicated thread with a channel. Never "await `spawn_blocking` around everything" as a habit; measure whether the runtime is even contended.

## 5. `select!` — racing futures

```rust
tokio::select! {
    result = long_computation() => { log!("computation finished: {result:?}") }
    () = cancellation.token.cancelled() => { log!("cancelled before completion") }
    _ = tokio::time::sleep(TIMEOUT) => { return Err(Error::Timeout) }
}
```

- `select!` polls all branches, returns the **first** to complete, and **drops the others** — the dropped branches stop. Cancellation is drop; there is no notification, so `tokio::sync::oneshot`/`Notify` are needed when a cleanup signal must reach the dropped side.
- Biased versus random: `select!` is random-ordered by default; `biased;` pins the order. Use `biased` when the loop must favour a shutdown signal or a ready cache.
- A `tokio::time::Sleep` future is cancellation-safe and reusable; many futures are not — see §6.
- Do not put a `select!` in a hot loop without a reason; poll overhead is real and `FuturesUnordered` is the shape when you want all of a set rather than the first.

## 6. Cancellation safety

Cancelling a task means dropping the future at whatever `.await` it happens to be suspended at. A cancellation-safe operation is one where *dropping the future mid-execution leaves the observable state as if it never started*.

| Construct | Drop behaviour |
|---|---|
| `tokio::time::Sleep` | Nothing observable; safe to drop. |
| `tokio::sync::oneshot::Sender` | The receiver gets `Err(RecvError)`; the value is lost. |
| `tokio::sync::Mutex::lock().await` | The lock is released on drop, cleanly. |
| `tokio::io::{read, write}.await` | Partially read/written — the bytes that arrived are consumed. |
| `tokio::sync::mpsc::Receiver::recv()` | Nothing consumed; safe. |
| A hand-written read-modify-write future | **Depends entirely on where the await sits.** |

The rule: **place `.await`s so that cancellation cannot leave a half-applied state.** Read all inputs first, then perform the committing operation with no await in its middle; if the operation must span an await, make it idempotent (a transaction, an idempotency key — ENGINEERING-PHILOSOPHY §2.10).

```rust
// UNSAFE under cancellation: half the rows may be written when the task is cancelled.
for row in rows {
    db.insert(row).await?;        // if cancelled between rows, the write is partial
}

// BETTER: one atomic operation, with a token passed to the database.
db.insert_all(rows, token).await?;
```

`tokio_util::sync::CancellationToken` is the standard way to signal cancellation into spawned work, and it propagates the signal without relying on drop.

## 7. `join!` versus `try_join!` versus `FuturesUnordered`

| | Waits for | Failure behaviour |
|---|---|---|
| `tokio::join!(a, b, c)` | All of them | Returns all results, including the errors — no cancellation. |
| `tokio::try_join!(a, b, c)` | All of them | **Returns on the first `Err`; the rest are cancelled.** |
| `JoinSet` / `FuturesUnordered` | However many complete, lazily | JoinHandle results surface individually; tasks keep running until joined. |

- `join!` for fan-out where all results matter and none is allowed to cancel the others.
- `try_join!` for a sequence of dependent async calls that should abort as one — the common shape for request pipelines.
- `JoinSet` when the set is dynamic (spawn tasks as work arrives, collect as they finish) and you need the handles back for cancellation.
- For bounded concurrency over an unbounded set, `tokio::sync::Semaphore` + `async` per item is the answer (§8); there is no `gather` in tokio by default.

## 8. Structured concurrency with `JoinSet`

```rust
let mut set = tokio::task::JoinSet::new();
let semaphore = tokio::sync::Semaphore::new(32);          // bound the fan-out

for item in items {
    let permit = semaphore.clone().acquire_owned().await?;
    set.spawn(async move {
        let _permit = permit;                             // released when the task ends
        handle(item).await
    });
}

while let Some(result) = set.join_next().await {          // tasks complete in any order
    result??;                                             // JoinError? then the task's own error
}
```

This is the shape of production fan-out: bounded, cancellable as a set, and each task owning its data (`move`). Note the semaphore is a real mitigation (ENGINEERING-PHILOSOPHY §2.10) — an unbounded fan-out on a user-sized input is a resource-exhaustion bug, and the bound must be sized against the downstream, not against core count.

## 9. Streams, `AsyncRead`/`AsyncWrite`, and async generators

- `Stream` (`futures` crate, not std) is the async `Iterator`: poll-based, consumed with `StreamExt::next().await`. `try_next()` for fallible streams.
- `tokio::io::AsyncRead`/`AsyncWrite` are the I/O traits; `copy_bidirectional`, `read_exact`, and `BufReader`/`BufWriter` are the workhorses. Compose them with `?` and `tokio::try_join!`, not with manual poll loops.
- **Async closures and `gen` blocks are unstable (verify before relying).** The stable idioms are: an `async { ... }` block, a parameter bound on `impl Fn(Arg) -> impl Future<Output = X> + Send` (RPITIT, 1.75; version-dependent), or a plain `async fn`. Do not write a closure that returns a future by hand.
- An `async fn` in a trait (RPITIT, 1.75+) is stable, but a future returned by it is not `Send` unless you ask: `-> impl Future<Output = X> + Send`. `async-trait` remains the option where the emit-Send requirement cannot be expressed; it boxes every call and is a real cost — label it.
- Async generators and streams must be closed (`aclose`-equivalent; a dropped `Stream` releases its resources only if the implementor implements `Drop` correctly). An abandoned stream over a socket leaks the socket.

## 10. Debugging async code

- `tokio-console` and `tracing` are the inspection tools; `tokio::time::pause()`/`advance` make time deterministic in tests.
- `taskdump`/panic-in-task backtraces: enable `tokio_unstable` only with a stated reason.
- "Slow task" warnings from the runtime mean a blocking call slipped in (§4). Believe them.
- A future that is created and never awaited does nothing — an unwired pipeline that "looks concurrent" in the code and is sequential in reality.

## Rules

- No blocking calls inside async; use async APIs, then `spawn_blocking`, not the reverse.
- Never construct a `Pin` yourself; `Pin` exists for the compiler's self-referential futures, with a `// SAFETY:` comment if you ever touch it.
- `spawn` requires `'static + Send`; scoped tasks are the answer to borrowed data (`async_scoped` or a channel), not `Arc` by reflex.
- `select!` and `JoinSet` drop the losers; place awaits so cancellation leaves no half-applied state.
- Bound fan-out with a semaphore sized against the downstream.
- Async only where concurrent I/O justifies a runtime; a sequential tool stays synchronous.

## Failure modes

- `reqwest::blocking`, `std::fs`, or `rusqlite` inside an `async fn`, freezing the whole runtime.
- `select!` in a loop, polling two futures thousands of times a second with no progress signal.
- A read-modify-write future whose second half runs after an await, cancelled between the two halves, leaving inconsistent state.
- `tokio::spawn` inside a hot loop with `'static` data cloned per iteration — allocation per task.
- `tokio::sync::Mutex` held across an await (deadlock risk when two tasks contend on one thread), or `std::sync::Mutex` held across an await (guaranteed deadlock).
- A `Stream` over a socket abandoned without closing, leaking the descriptor.
- `async fn` in a trait with unstated `Send`, and a handler that fails to compile 500 lines away for reasons nobody can trace.