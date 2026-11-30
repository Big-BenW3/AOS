# Memory and Performance

Rust's performance story is "zero-cost abstractions": iterator chains, generics, and enums compile to what you would have written by hand, and the costs you pay are the ones you wrote (a heap allocation, a bounds check, a lock). This document covers where those costs actually are, how to see them, and what justifies `unsafe`.

The governing rule is `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.11: **do not optimize what is not hot; do not ignore what is.** Every number in this document is a rule of thumb, never a benchmark. When you need a number, measure it.

## 1. Zero-cost abstractions, in practice

What really costs nothing (given the optimizer):

- **Generics**: monomorphised, statically dispatched, inlinable.
- **Iterator chains**: `.iter().filter().map().collect()` compiles to a single loop with no intermediate allocation. Clippy's `needless_range_loop` exists because the manual loop is usually the same code.
- **Enums sized by their largest variant**: `Option<u32>` is the size of `u32` plus a niche; no pointer, no allocation.
- **`&[T]` slices**: a pointer and a length; no copying.
- **Zero-sized types (`PhantomData`, marker structs)**: occupy no space and are optimized away entirely.

What does cost, and where:

| Cost | Source |
|---|---|
| Heap allocation + free | `String`, `Vec`, `Box` construction |
| Memory fetch + indirection | `Box<T>`, `Rc<T>`, `Arc<T>`, `dyn Trait` (vtable) |
| Atomic operations | `Arc` refcount per clone/drop, atomics |
| Runtime checks | `vec[i]` bounds check, `RefCell` borrow check, `Mutex` contention |
| Panics | Unwind machinery, and the abort path with `panic = "abort"` |

## 2. `Vec`: capacity, growth, and reallocation

- `Vec` growth is amortized by doubling capacity. Each reallocation copies every element and frees the old buffer — for large collections, a doubling sequence copies about twice the final data volume.
- **`Vec::with_capacity(n)` when the size is known** (`Extend` with a size hint does the same thing automatically when collecting from a `TrustedLen` iterator).
- `vec.push` in a loop over a known count → `with_capacity` first. Clippy does not catch this; your knowledge of the input does.
- `shrink_to_fit()` / `shrink_to(len)` after building a temporary buffer, when the memory matters more than the copy.
- `Vec::new()` for empty, then `push`, avoids all over-allocation — an empty `Vec` allocates nothing until the first push.
- `SmallVec`/`SmallString`/`ArrayVec` (external crates) keep short values on the stack. Justify per CODE-QUALITY §6; the standard first answer is usually `Vec::with_capacity`.

```rust
// Allocates, and reallocates log2(n) times.
let mut out = Vec::new();
for row in rows { out.push(transform(row)); }

// One allocation, exactly sized.
let out: Vec<_> = rows.iter().map(transform).collect();
```

## 3. Avoid bounds checks — or do not

`v[i]` panics on out-of-range, which means the compiler inserts a check (and often a panic path with formatting). Three ways out, in order of preference:

1. **Iterate** (`.iter()`, `.iter_mut()`, `.into_iter()`, `.windows()`, `.chunks()`) — no index, no check, no panic path.
2. **`slice::get(i)` → `Option<&T>`** — explicit handling of absence in code that must tolerate sparse indices.
3. **`get_unchecked(i)`** — requires `unsafe` and a `// SAFETY:` comment stating the invariant that proves the index is in range, plus a debug assertion or test that would catch the invariant breaking (`debug_assert!(i < v.len())`).

Never replace a check with `unsafe` because a profile sample "looks like" the check. Verify with a profile first.

## 4. Iterator chains versus index loops

The idiomatic Rust loop is the iterator chain, and it is not a performance tax:

```rust
// Same machine code, fewer chances to be wrong.
let average = values.iter().filter(|v| **v > 0).map(|v| f64::from(*v)).sum::<f64>() / count as f64;

// The index loop with a manual accumulator — more code, same speed after optimization.
```

When you genuinely need indices, `enumerate()` provides them without losing the iterator. When you need two collections in step, `zip`. When you need chunks, `windows`/`chunks`/`chunks_exact`. The manual loop remains correct for: complex control flow (early-exit conditions that are not `find`/`position`), mutation of two disjoint halves of a slice (`split_at_mut`), and stateful iteration (`for` with a hand-rolled state machine, which is a sign the loop should be a type).

**Laziness matters.** An adaptor chain does nothing until consumed. A `.map()` with a side effect inside a chain that is never consumed is a side effect that never happens — a real source of "why is my logging missing" bugs.

## 5. Allocation strategy

- **Cow**: `std::borrow::Cow<'_, str>` for read-mostly strings and bytes — borrowed if unchanged, owned if modified, with one branch. The classic `fn normalise(input: &str) -> Cow<'_, str>`.
- **`&str` and `&[T]` parameters** avoid converting at the boundary; `impl AsRef<str>` when the call site has both.
- **`String::new()` vs `to_string()` vs `from`**: `to_string` on a `&str` allocates; `String::from` is the same operation written explicitly. Neither is slower.
- **`format!`** allocates and formats; avoid it in hot paths — reserve capacity or write into an existing `String` with `write!`.
- **Avoid `Box<dyn Error>` by value in hot error paths**; a typed enum is stack-resident.
- **Reuse buffers** across iterations of a worker loop rather than allocating per item — the pattern that turns a hot allocation into zero.

## 6. Monomorphisation: code size and compile time

Every generic instantiation is a separate copy of code. A function generic over `impl Iterator<Item = T>` called with 40 concrete iterator types compiles 40 copies.

- This is usually what you want (inlining, no dispatch) — but a deeply nested generic pipeline in a library can explode both binary size and compile time.
- When it does, the honest fixes are: reduce the nesting, make the layer `dyn`, or gate the generic behind a feature. Not `unsafe` and not blind `#[inline]`.
- `#[inline]` is a hint; it crosses crate boundaries when written on `pub` functions in a library (otherwise the downstream cannot call into a copy it does not have). It does not guarantee anything.
- `#[cold]` on error paths improves code layout — the common path stays compact.

## 7. Release profile

```toml
[profile.release]
opt-level = 3            # default; 2 trades compile time
lto = "thin"             # or true/fat; better code, much slower builds
codegen-units = 16       # 1 gives the optimizer more, at a cost in build time
panic = "abort"          # smaller, faster; no unwinding, no Drop on panic
```

- These are a *Level 2 decision to record* (CORE §4.1): `panic = "abort"` changes failure semantics (no `Drop` cleanup, no catch_unwind), and `lto = true` can double build times. State the reason in a comment.
- Profile, then tune. Change one setting at a time and measure; a profile change that buys nothing costs everyone's build time forever.

## 8. Profiling discipline

1. **Build release.** Debug builds measure the debug build.
2. **Establish a baseline** with a benchmark you can rerun (`cargo bench`, or a representative integration harness with real data volume).
3. **`perf record -g` / `cargo flamegraph`** (or Windows: `wpr`/ETW or `samply`) tells you the function, not the line. Do not guess the hot function; the guess is wrong more often than it is right.
4. **Change one thing.** Two changes in one commit make the measurement useless.
5. **Record the result** — the number, the workload, and the machine. An unrecorded measurement does not survive the conversation.
6. Repeat. ENGINEERING-PHILOSOPHY §2.11: algorithmic improvement beats micro-optimization, and micro-optimizations rarely survive a change in requirements.

Never state a speedup number you did not measure on this workload (CORE §6, non-negotiable 1: never claim verification you do not have; `RULEBOOK/PROBLEM-SOLVING.md` §5).

## 9. When `unsafe` is justified

`unsafe` is for six situations, and no others: calling into C, writing an unsafe abstraction with proven invariants, performance where the compiler cannot see the invariant, platform-specific intrinsics, `no_std` internals, and `unsafe` code required by your data structure (`UnsafeCell` internals).

Convenience, ergonomics, "the borrow checker would not let me", and "I read that raw pointers are faster" are not on that list.

Every `unsafe` block must carry:

```rust
// SAFETY: `ptr` came from `Vec::as_mut_ptr`, `len` is its current length, no other
// reference to these bytes exists for the duration of this call, and the allocator
// has not been moved (same process, same arena).
unsafe {
    std::slice::from_raw_parts(ptr, len)
}
```

The comment states: **the origin of the values, the invariant, and why no other code can break it in this window.** If you cannot write that sentence, the code is not ready, and it needs a test that would fail if the invariant broke.

Enable `#![warn(unsafe_op_in_unsafe_fn)]` and `#![warn(missing_docs)]` crate-level hygiene where applicable, and `clippy::undocumented_unsafe_blocks` (restriction group — enable it deliberately, with a comment). `miri` (`cargo miri test`) is the verification tool for unsafe code and belongs in CI for crates that contain it. Every `unsafe` block in a delivered crate is on the list of things the reviewer will read first — write it for that reader.

## 10. Panics as an availability concern

`panic!` is unwinding (or abort with `panic = "abort"`), and it is the failure mode `Result` exists to avoid:

- Index out of range, division by zero, arithmetic overflow (in debug), `unwrap` on `None` — all panics.
- In a long-running server or a `no_std` controller, an unexpected panic is a crash, a thread death, or (with `abort`) a process death.
- Unwind poisoning (`Mutex`) can cascade: one panic poisons the mutex, and every later `lock().unwrap()` panics too, turning one bug into a total outage.
- `catch_unwind` catches panics (with `UnwindSafe` bounds), but catching a panic is rarely the answer — a `Result` was available earlier and was misused.

Use `debug_assert!`/`assert!` for invariants you prove locally; use `#[cold]` and `Result` for anything reachable from input; use `unreachable!()` only for states the type system forbids, with a comment naming the proof. See `error-handling.md` §7 for the recoverable/unrecoverable split.

## Rules

- Profile before tuning, release builds only, one change per measurement, record the numbers you took.
- `with_capacity` when the size is known; iterators over index loops; `get` before `get_unchecked`.
- `unsafe` only from the six-item list, always with a `// SAFETY:` comment and a test.
- Profile changes (`lto`, `panic = "abort"`, `codegen-units`) are recorded decisions with stated reasons.
- No speedup claimed without a measurement on this workload.

## Failure modes

- "Optimizing" a cold path because it looked dense, while the actual hot path allocates per row.
- `get_unchecked` with a comment that asserts nothing ("should be in range"), which fails the first time the input shape changes.
- A `Vec` built with `new()` plus a million pushes, when the count was known at the call site.
- `#[inline(always)]` sprinkled across a crate, growing code size and compile times for no measured gain.
- Quoting a "3× faster" figure from memory or from another machine's benchmark — a fabricated verification, which `RULEBOOK/CORE.md` §6, non-negotiable 1 forbids.
- Switching `panic = "abort"` without checking that no code depends on unwinding or `Drop` cleanup.