# Ownership and Borrowing

Ownership is Rust's core rule and its design tool. Everything else in the language — references, lifetimes, `Send`/`Sync`, panics on mutation conflicts — is a consequence of three sentences:

1. Every value has exactly one owner.
2. When the owner goes out of scope, the value is dropped.
3. You may borrow a value as long as you do not violate (1) — the borrow ends before the value is dropped, or the owner relinquishes it.

## 1. Move semantics

Assignment, function arguments, and returns **move** ownership unless the type is `Copy`.

```rust
let name = String::from("ada");      // name owns the heap buffer
let other = name;                     // name is MOVED — unusable from here on
println!("{name}");                   // compile error: borrow of moved value
```

`Copy` types (integers, floats, `bool`, `char`, shared references, tuples/arrays of `Copy`) are duplicated bitwise on move, so the original stays usable. `Copy` types must be trivially copyable: a type implementing `Drop` can never be `Copy`.

A move is not a cost. For `String`, a move copies the 24-byte header, not the heap buffer — the allocation follows the value.

## 2. `Clone` versus `Copy`

| Trait | Semantics | Use when |
|---|---|---|
| `Copy` | Bitwise duplication on move; no code runs. | Small, trivially duplicable values: ids, flags, coordinates, `&T`. |
| `Clone` | Explicit `.clone()`; may allocate and run arbitrary code. | A value with heap data that you deliberately want duplicated (`String`, `Vec`, an `Arc` bump). |

Rules:

- `#[derive(Clone)]` is free to add and is usually right for structs holding owned data.
- Prefer `Copy` for values below ~16 bytes that are duplicated frequently; it removes a `.clone()` from every call site and every loop iteration.
- A `.clone()` inside a loop over large data is a defect until proven otherwise.
- `Clone` is a *deliberate deep copy*, not a mechanism for the borrow checker.

## 3. Shared versus mutable borrows

The one rule with no exceptions:

> At any moment, a value has **any number of immutable borrows `&T`, or exactly one mutable borrow `&mut T` — never both.**

```rust
let mut numbers = vec![1, 2, 3];
let first = &numbers[0];       // immutable borrow begins
numbers.push(4);               // ERROR: cannot borrow as mutable while immutably borrowed
println!("{first}");
```

This is not a typing formality. It is the memory-safety rule that makes iterator invalidation, data races, and use-after-free impossible: if you hold a reference into a collection, that collection cannot change shape while you hold it. When the compiler refuses, the honest question is: *which of these two behaviours do I actually want?* Usually one of:

- The reference is no longer needed — drop it (end its scope) before mutating.
- The value should be *copied* out — clone the element, or make the type `Copy`.
- The mutation belongs somewhere else — restructure so the borrow and the mutation do not overlap.

Two more rules:

- Borrows are scoped, not statement-scoped. NLL (non-lexical lifetimes) ends a borrow at its **last use**, not at the closing brace — which is why the example above fails even though the `println!` is far below.
- You cannot move a value while it is borrowed. The borrow must end first.

## 4. `&` versus `&mut`

| Parameter type | Meaning | Cost |
|---|---|---|
| `&T` | Read-only access; many callers can share. | Free (a reference is a pointer). |
| `&mut T` | Exclusive access; the callee may mutate. | Free, but forbids all concurrent sharing. |
| `T` | The callee takes ownership and may drop it. | A move (cheap) or a clone (explicit). |

Signature design follows ownership intent, not convention: `fn render(&self)` reads; `fn push(&mut self, item: T)` mutates in place; `fn into_inner(self) -> Vec<T>` consumes. A `&mut` parameter on a function that never mutates is a lie; a `&` on one that needs to cache results is a lie in the other direction.

`&mut T` is never `Clone`, and a `&mut T` cannot be reborrowed to `&T` while the mutable borrow is live — again, by the same rule.

## 5. Interior mutability

When mutation must happen through a shared reference, the type names the discipline that replaces the borrow checker's static guarantee. Each has a cost and a place:

| Type | Access | Thread-safe | Use when |
|---|---|---|---|
| `Cell<T>` | `get`/`set` on `Copy` values by value | No | Single-threaded value swapping with no runtime cost. |
| `RefCell<T>` | `borrow()`/`borrow_mut()` checked at runtime, panics on conflict | No | Single-threaded shared mutation behind a shared reference; e.g. mocking, or `Rc`-shared state. |
| `Mutex<T>` | `lock()` blocks; poisoning on panic | Yes | Shared mutable state across threads. |
| `RwLock<T>` | Many readers or one writer | Yes | Read-mostly shared state across threads. |
| `OnceLock<T>` / `LazyLock<T>` (1.80) | `get_or_init`, initialised once | Yes | Lazy singletons and one-time configuration. |
| atomics (`AtomicUsize`, `AtomicBool`) | Lock-free load/store/fetch | Yes | Simple flags and counters; not structured data. |

Rules:

- **Interior mutability pushes a compile-time check to runtime.** `RefCell` panics on double mutable borrow; `Mutex` can deadlock and poison. Prefer static borrowing; use these only where the borrow graph is genuinely impossible (shared ownership across an `Rc`, cross-thread state).
- `Mutex<T>` locks the data, not just coordination code. Never "lock-free" data behind a mutex you never actually take.
- `OnceLock` replaces the lazy-static idiom and module-level `unsafe` singletons; it is the answer to "where do I put the one global".
- A `MutexGuard` is not `Send` across await points in a single task — hold it for the shortest possible scope (see `concurrency.md` §5).

## 6. `Deref` coercion

`Deref` makes `&T` convert to `&T::Target` at coercion points and enables method resolution through smart pointers (`Box<T>`, `Rc<T>`, `Arc<T>`, `MutexGuard`). Use it for:

- **Smart pointers**: `Box<T>` deref to `T`; `Rc<T>`/`Arc<T>` behind a shared reference; a guard deref to the locked data.
- **Owning wrappers** that are a stricter version of their target (`String` derefs to `str`).

Do **not** implement `Deref` for a type that merely "is like" another type to borrow methods. That is the `Deref` polymorphism anti-pattern (`traits-and-generics.md` §9): it smuggles in an implicit upcast, breaks type inference, and hides real type boundaries.

`DerefMut` requires a mutable borrow and recursed coercion; `AsRef`/`Borrow` are the explicit alternatives when you control both sides, and they are preferable.

## 7. Drop order

Values drop in **reverse declaration order** at the end of their scope, and struct fields drop in **declaration order** (first field first).

```rust
struct Session {
    cache: Cache,       // dropped second
    socket: Socket,     // dropped first — must close before the cache flushes
}

{
    let logger = Logger::open();   // dropped third
    let file = File::create(p);    // dropped second
    let lock = file.lock();        // dropped first
}
```

`Drop` runs on normal scope exit *and* on panic unwinding, which is why Rust code rarely needs `try/finally` equivalents: RAII guarantees the cleanup. Never release a resource in a non-`Drop` method and assume it will be reached — the panic path skips it.

## 8. When to clone, and when to restructure

Legitimate clones:

- The value has two genuine owners and `Arc` does not fit (rare).
- A small `Copy`-ish value crosses an API boundary that semantically copies.
- A snapshot: a record read before the source may mutate.
- Interfacing with an API that requires ownership (`Box<dyn Error>`, thread `move` closures).

Each `.clone()` you write should be attributable to one of those. The clones that are defects are the ones answering a compiler error:

```
error[E0502]: cannot borrow `orders` as mutable because it is also borrowed as immutable
```

The correct response is never "clone it until it compiles". It is: find the overlapping borrow, and decide which of the three restructurings in §3 applies. `Arc<T>` is the same escape hatch at a larger scale: if the data is only touched from one thread, `Rc`/`Box` is honest; if it is genuinely shared, `Arc` is right; adding `Arc<Mutex<_>>` to silence the borrow checker turns a design bug into a deadlock risk.

## Rules

- `&T` for reading, `&mut T` for mutation, `T` for ownership transfer — the signature states which.
- Many shared borrows or exactly one mutable, never both, at any instant.
- Interior mutability names its own discipline; prefer static borrowing and reach for `Cell`/`RefCell`/`Mutex`/`OnceLock` only where borrowing is genuinely impossible.
- `Deref` for smart pointers only, never as implicit inheritance.
- `Clone` is a deliberate value copy with a reason; it is never a compiler silencer.

## Failure modes

- `.clone()` on a `Vec<T>` parameter inside a loop to satisfy a borrow conflict, replacing an O(n) copy with an O(n²) one.
- `RefCell` used to share state that a parameter would have carried, converting a compile error into a runtime panic.
- `Arc<Mutex<T>>` around data one thread touches, adding lock overhead and deadlock surface for nothing.
- A `Mutex` held across a long operation (or an `await`), serialising work that the lock does not protect.
- Dropping a value while a reference into it still exists — prevented by the compiler, but agents write it by returning references to locals (see `lifetimes.md`).
- Copying a value and mutating the copy, then wondering why the original never changed.