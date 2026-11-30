# Concurrency

Rust's thread-safety guarantee is a compile-time property: the type system prevents data races, and the auto traits `Send` and `Sync` are how it does it. There is no garbage collector protecting you and no runtime checking your locks — the compiler checks the *existence* of the safety, and you still have to get the *strategy* right.

## 1. `Send` and `Sync` — thread safety as a type property

- **`Send`**: a type may be *moved* to another thread. `String`, `Vec<T>` (if `T: Send`), `Arc<T>` (if `T: Send + Sync`), most owned data.
- **`Sync`**: a type may be *shared by reference* between threads. `&T` is `Send` only if `T: Sync`. Shared references require `T: Sync`.

| Type | `Send` | `Sync` | Why |
|---|---|---|---|
| `&T`, `&mut T` | if `T: Sync` | if `T: Sync` | References inherit the target's sharing rules. |
| `Rc<T>` | No | No | No atomic reference counting; not thread-safe at all. |
| `Arc<T>` | if `T: Send + Sync` | if `T: Sync` | Atomic refcount; the standard shared-ownership type. |
| `Mutex<T>` | Yes (if `T: Send`) | Yes (if `T: Send`) | Interior locking makes `&Mutex<T>` safe to share. |
| `Cell<T>`, `RefCell<T>` | Yes | **No** | Runtime borrowing is single-threaded only. |
| `MutexGuard<T>` | No (platform-dependent; treat as no) | No | Guarding data must not leave the scope of the thread holding it. |

Two consequences:

- The compiler rejects a thread boundary a type cannot cross — that rejection is the feature. Do not route around it with `unsafe impl Send`.
- `Send`/`Sync`-ness is **automatic** and structural: your struct is `Send` when all its fields are. A field that is `!Sync` (a `Cell`, an `Rc`, a raw pointer) makes the whole struct thread-hostile, which is usually a signal the field does not belong there.

## 2. `Arc` versus `Rc`

| | `Rc<T>` | `Arc<T>` |
|---|---|---|
| Thread-safe | No | Yes |
| Refcount cost | Non-atomic increment — cheaper | Atomic increment — a real cost in tight loops |
| Method | `new`, `clone`, `strong_count`, `get_mut` (exclusive) | same, plus `Arc::new_cyclic`, `weak` |
| Downgrading | `Weak<T>` (refcounted, visit-only) | `Weak<T>` (atomic, cross-thread) |

Rules:

- `Rc` when the sharing is genuinely single-threaded — it is faster, and the compiler enforces the single-thread part.
- `Arc` when the value crosses threads or is shared into an `async` task.
- **Prefer not to share.** Passing `&T` into a scope-owned thread is cheaper and clearer than an `Arc` when the thread does not outlive the borrow (`std::thread::scope`, §4).
- `Arc::clone(&x)` or `Arc::new` at a boundary is the correct answer to "two owners"; an `Arc` added to silence a borrow error is the wrong one (`ownership-and-borrowing.md` §8).
- `Weak` only when you have a genuine cycle or a cache that must not keep values alive. Both are design signals.

## 3. `Mutex` versus `RwLock` versus atomics

| Need | Tool |
|---|---|
| Shared mutable struct, any access pattern | `std::sync::Mutex<T>` |
| Read-mostly data, many concurrent readers, rare writes | `std::sync::RwLock<T>` |
| A single counter/flag | `AtomicUsize`, `AtomicBool`, `Ordering` |
| Initialise once, then read forever | `OnceLock<T>` (1.70) / `LazyLock<T>` (1.80) |

Rules:

- **Lock data, not code.** `Mutex<T>` guards `T`; the guard is what you actually use (`let data = mutex.lock().unwrap();` — and `unwrap()` here is legitimate because a poisoned mutex means a panic while the lock was held, at which point recovering is the real decision).
- **Keep the critical section as small as possible.** Never hold a lock across I/O, a long computation, or an `.await` — you serialise work that the mutex does not protect (and in `async`, `MutexGuard` is not `Send` across an await in a single task).
- `RwLock` is not a default. Readers starve writers on some implementations, and write-heavy workloads pay for the bookkeeping. Reach for it when you can *measure* the read ratio.
- Atomics are for simple, independent words of data. Two atomics that must change together are not atomic — that is a lock.
- **Poisoning**: a panic while a `MutexGuard` is held poisons the mutex, so every later `lock()` returns `Err`. Decide once per crate: propagate the poison (`map_err` into your error), or use `lock().unwrap_or_else(|e| e.into_inner())` with a comment stating that your locked type cannot be observably corrupt. Do not silently `unwrap()`.
- `OnceLock::get_or_init(|| expensive())` is the answer to lazy globals and replaces module-level `static mut` + `unsafe` entirely.

## 4. Channels and message passing

```rust
use std::sync::mpsc;
use std::thread;

let (tx, rx) = mpsc::channel::<Job>();        // multi-producer, single-consumer
for worker in 0..3 {
    let tx = tx.clone();                      // clone the producer, move into the thread
    thread::spawn(move || {
        for job in 1..=10 {
            tx.send(job).expect("receiver alive");
        }
    });
}
drop(tx);                                     // drop the original so `rx` iteration terminates
for job in rx {
    results.push(process(job));
}
```

- `std::sync::mpsc` gives a multi-producer, single-consumer channel; `sync_channel(bound)` gives a bounded (backpressuring) channel — the one to use when producers are faster than consumers.
- `mpsc::Receiver` is `!Sync` — receiving shares nothing. For a shared receiver across threads you need `Arc<Mutex<Receiver>>` or a broader framework; prefer scope-based design instead.
- The channel terminates when **all** senders are dropped. Forgetting to `drop(tx)` after the loop is the "channel never closes" bug: drop it or keep it in a scope that ends.
- `crossbeam-channel` is the common dependency upgrade for `select!` and graceful shutdown; add it only if the std channel's limits are hit, per CODE-QUALITY §6.

**Messages over shared state.** Passing ownership of data down a channel means no lock and no aliasing at all. This is the cheapest, clearest concurrency in Rust; it is under-used because `Arc<Mutex<_>>` is more familiar from other languages.

## 5. Scoped threads

`std::thread::scope` (1.63; version-dependent) lets borrowed data cross into threads, because the scope guarantees every thread joins before the borrowed data can go out of scope:

```rust
let mut totals = vec![0; CHUNKS];
std::thread::scope(|s| {
    for (i, chunk) in orders.chunks(CHUNK).enumerate() {
        s.spawn(move || totals[i] = sum(chunk));        // `orders` and `totals` are borrowed, not cloned
    }
});                                                     // all threads joined here
let grand = totals.iter().sum::<u64>();
```

This is the answer to most "I need `Arc<Mutex<Vec<_>>>`" designs: the silences clone-to-share impulse entirely, because the borrow checker can now *see* that the threads do not outlive the data. (Splitting `&mut totals` across threads requires it to be disjoint — `chunks`/`split_at_mut` or a crate like `splitmut`.)

## 6. Data parallelism with `rayon`

`rayon` (an external crate — justify per CODE-QUALITY §6) is a work-stealing fork-join pool that turns `iter()` into `par_iter()`:

```rust
use rayon::prelude::*;

let totals: Vec<u64> = orders.par_iter().map(|o| o.total()).collect();
let sum: u64 = orders.par_iter().map(sum_order).sum();
```

Use it for CPU-bound work over collections when the closure is pure and the dataset is large enough to amortise the scheduling. `rayon` is not a task runtime; do not put network calls in it without understanding blocking its worker threads.

## 7. The borrow checker as the feature

The compile error is the concurrency guarantee:

```
error[E0277]: `Rc<Counter>` cannot be sent between threads safely
```

That is not friction; it is the class of bug that other languages find in production at 3am. The correct response is to change what the code is doing (owned data through a channel, a scoped borrow, an `Arc` with a real reason), never `unsafe impl Send for MyType`.

## 8. Async concurrency versus threads

| | Threads | `async` on one executor |
|---|---|---|
| Model | OS threads, pre-emptive, blocked on syscalls | Tasks, cooperative, suspended at `.await` |
| Cost | Stack per thread (MBs), context switches | Task (hundreds of bytes), no context switch |
| Parallelism | True parallelism for CPU work | Concurrency for I/O; CPU work blocks the runtime |
| Best for | Short-lived compute, parallelism | Many concurrent I/O operations, network clients and servers |

See `async-programming.md` for the executor model. The two combine: CPU-bound work runs in `spawn_blocking` or on a `ThreadPool`; I/O-bound work runs as tasks. Mixing them inside a single function without naming the boundary is the defect.

## Rules

- `Rc` single-thread, `Arc` cross-thread, `&T` + `thread::scope` before either.
- Messages (channels) before shared mutable state.
- `Mutex` by default, `RwLock` with a measured read ratio, atomics for single words, `OnceLock` for one-time init.
- Small critical sections; nothing blocking or `.await`ing inside a lock.
- Poisoning is a per-crate decision, documented where the decision is made.
- Never `unsafe impl Send`/`unsafe impl Sync` to satisfy a compiler error.

## Failure modes

- `Arc<Mutex<RefCell<T>>>` — a thread-safe wrapper around a single-threaded interior-mutability type; the `RefCell` will panic or the `Arc` will be pointless.
- A lock held across an HTTP request or an `.await`, serialising the whole server.
- `Arc<Mutex<T>>` cloned into a thread to share data that a scope borrow would have passed directly.
- `tx.clone()` lost by moving `tx` into a thread, so the channel never closes and the consumer blocks forever.
- `unwrap()` on a poisoned mutex after an unrelated panic, producing a confusing second panic.
- Two `AtomicUsize`s updated non-atomically — a counter that reports a total no consistent state ever had.
- `unsafe impl Send for Wrapper` around a raw pointer, defeating the compiler's only thread-safety check.