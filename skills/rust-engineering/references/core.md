# Rust Engineering — Core

## What this skill covers

Rust language and standard-library engineering: how ownership and borrowing shape an API, when lifetimes appear and why, how traits and generics buy zero-cost abstractions, how enums model state, how `Result` carries failure, how threads and `async` differ, and how allocation, bounds checks, and monomorphisation decide performance.

It does not cover third-party crates (serde, tokio, anyhow, rayon), Cargo workspace organisation beyond dependency discipline, or specific ecosystems. Those are covered where they arise as language-level decisions, and the ecosystems themselves in adjacent skills.

## When to load it

Load this skill when the task writes or reviews Rust: crates, binaries, libraries, wasm modules, Solana programs, engine plugins. Do not load it for a one-line change in a file with established conventions — match those conventions instead (CODE-QUALITY §2, Consistency).

Load order inside the skill:

```
SKILL.md                          → the decision rules and the completeness gate
references/core.md                → this document: philosophy and boundaries
references/ownership-and-borrowing.md   → read early; everything derives from it
references/enums-and-pattern-matching.md → modelling state (the most Rust-specific habit)
references/error-handling.md            → Result, Option, panic, and the recoverable/unrecoverable split
references/traits-and-generics.md       → abstraction decisions
references/lifetimes.md                 → when the compiler asks for a lifetime
references/concurrency.md               → threads, Arc, locks, channels
references/async-programming.md         → only when a runtime or Future exists
references/memory-and-performance.md    → allocation, bounds checks, profiling
references/anti-patterns.md             → during review
```

## The Rust philosophy map

Rust's design goals are engineering instructions, not marketing:

| Goal | What it demands in code |
|---|---|
| **Memory safety without a garbage collector** | Ownership is a design input. APIs are shaped by who owns what and for how long, not retrofitted to satisfy the compiler. |
| **Zero-cost abstractions** | Generics, iterators, and enums compile down to what you would have written by hand. Use them freely; do not reach for `dyn` where monomorphisation costs nothing. |
| **No implicit costs** | Nothing happens that you did not write: no hidden allocations, no implicit copies, no runtime type dispatch unless you asked for it. |
| **Explicitness** | Failure is a value (`Result`). Mutability is requested (`mut`). Ownership moves are visible in the signature. |
| **Compile-time over run-time** | Classes of defect that other languages detect at test time or in production become compile errors here. That is the feature, not the friction. |

Two consequences matter most:

1. **The compiler is the reviewer.** A borrow error is not an obstacle; it is a question about your design. The answer is almost never "add a clone".
2. **Idiomatic Rust is not any other language with a stricter compiler.** Structs with private fields and getter/setter pairs, trait hierarchies for a single implementation, exceptions, and null-tolerant optionals are transplanted patterns. Rust's answer to each is: public fields, a plain function, `Result`/`Option`, and no null.

## The two decisions this skill is built around

**1. Model the domain so invalid states cannot be represented.**

`enum` over disjoint states; newtypes over primitives carrying meaning; `Result` and `Option` instead of sentinel values, out-parameters, and half-validated structs. This is what CODE-QUALITY §3 means in Rust, and it is where most of the language's power is spent.

**2. Stop there.**

Every structure must earn its keep (ENGINEERING-PHILOSOPHY §3). A trait with one implementation, a generic parameter that never varies, a `Box<dyn Error>` wrapper around an error that already has a type, an `Arc<Mutex<_>>` holding data only one thread touches — all prohibited unless a named requirement forces them. Rust makes it easy to add ceremony; the discipline is not to.

### The two decisions in code

The same requirement — a connection that can be in one of four states and can fail three ways — written twice. The first is the shape a general-purpose-language instinct produces. The second is Rust.

```rust
// BAD: boolean flags plus Option fields. Four booleans admit sixteen states;
// eleven of them cannot happen and nothing prevents them.
struct Connection {
    connected: bool,
    connecting: bool,
    failed: bool,
    session: Option<Session>,
    error: Option<String>,
}

impl Connection {
    fn is_ready(&self) -> bool {
        self.connected && self.session.is_some() && !self.failed   // the invariant lives here, unchecked
    }
}

// And failure as a string, so no caller can branch on it.
fn connect(&mut self) -> Result<bool, String> {
    self.connecting = true;
    match self.dial() {
        Ok(s) => {
            self.session = Some(s);
            self.connected = true;
            self.connecting = false;
            Ok(true)
        }
        Err(e) => {
            self.failed = true;                 // now `failed` and `connecting` are both true
            Err(format!("connection failed: {e}"))
        }
    }
}
```

```rust
// GOOD: the states are the type, and the failures are a value the caller must handle.
#[derive(Debug, thiserror::Error)]
pub enum ConnectError {
    #[error("connection {id} refused")]
    Refused { id: u64 },

    #[error("connection {id} timed out after {after_ms}ms")]
    Timeout { id: u64, after_ms: u64 },

    #[error("connection {id} was closed by the peer")]
    Closed { id: u64 },
}

pub enum Connection {
    Disconnected,
    Connecting { attempt: u32 },
    Live { session: Session, established: std::time::Instant },
    Failed { reason: ConnectError },
}

impl Connection {
    pub fn connect(&mut self, id: u64) -> Result<&Session, ConnectError> {
        let session = self.dial(id).map_err(|reason| {
            *self = Connection::Failed { reason };
            reason
        })?;
        *self = Connection::Live { session, established: std::time::Instant::now() };
        match self {
            Connection::Live { session, .. } => Ok(session),
            _ => unreachable!("just transitioned into Live"),
        }
    }
}
```

What changed, and what bought it: the four booleans became one enum with no illegal combination; the string error became a typed enum callers can `match`; the invariant moved from a hand-written `is_ready()` predicate into the type system. Nothing was added. The ceremony was removed, which is the whole point: **stop there.**

## Recoverable errors versus unrecoverable failures

This distinction is the spine of `references/error-handling.md` and it must be exact:

- **Recoverable**: the caller can reasonably continue — a missing key, a closed connection, a malformed input, a timeout. These are `Result` / `Option` values. The caller chooses.
- **Unrecoverable**: an invariant of the *program itself* is broken, or continuing would corrupt state or lie about what happened. These are `panic!`, and `unwrap`/`expect` in production code are its disguised forms.

`unwrap()` is a decision that a failure cannot happen. Make it in tests and examples; make it in production only where the invariant is local, visible, and stated in an `expect()` message. A library must never panic on input it does not control — that converts the caller's data error into your process crash. See also `references/memory-and-performance.md` on panics as an availability concern.

## What this skill is not

- **Not a crate tour.** `serde`, `tokio`, `anyhow`, `rayon`, `sqlx` are discussed only where they are the correct idiomatic answer or a common misapplication.
- **Not an embedded or kernel guide.** `no_std` constraints and inline assembly are out of scope; they surface only where an `unsafe` decision is at stake.
- **Not a Solana guide.** On-chain Rust has extra constraints (compute budget, account model, `no_std`-adjacent build); that lives in `skills/blockchain/references/solana.md` and `skills/blockchain/references/anchor.md`, which assume the language rules here.

## Relationship to the RULEBOOK

| Document | Relationship |
|---|---|
| `RULEBOOK/CODE-QUALITY.md` | §3 (honest types, no unsafe assertions) maps to newtypes, `#[non_exhaustive]`, and honest `Result` signatures here; §5 (bloat) maps to the anti-over-abstraction rules for traits and generics; §6 (dependencies) to `Cargo.toml` justification. CODE-QUALITY wins on general structure. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.6–2.7 and §3: the tests applied to traits, generics, and abstraction depth. Duplication is cheaper than the wrong abstraction in Rust as in every other language — and Rust's generics make wrong abstractions more tempting. |
| `RULEBOOK/SECURITY.md` | Rust's memory safety is not a security review. §4 (validation at boundaries), §5 (injection), §13 (supply chain) apply in full. |
| `RULEBOOK/PROBLEM-SOLVING.md` | §5 (facts vs assumptions, version-dependent behaviour) is the reason MSRV and version-dependent constructs are labelled throughout this skill. |
| `skills/blockchain/references/solana.md` | Solana programs are Rust with stricter constraints. This skill teaches the language; that one teaches the domain. |
| `skills/3d-development/references/threejs.md`, `performance.md` | Wasm and engine interop targets. Same language, same rules, additional FFI discipline. |
| `skills/backend/references/typescript-backends.md` | Service-layer standard for the contrasting language; the anti-transplant reference. |

## Reference links

| Topic | Link |
|---|---|
| The Rust Programming Language (the Book) | https://doc.rust-lang.org/book/ |
| Rust By Example | https://doc.rust-lang.org/rust-by-example/ |
| Rust Standard Library API | https://doc.rust-lang.org/std/ |
| Rust API Guidelines | https://rust-lang.github.io/api-guidelines/ |
| The Rustonomicon (`unsafe` reference) | https://doc.rust-lang.org/nomicon/ |
| Clippy lint list | https://doc.rust-lang.org/clippy/ |
| Cargo book | https://doc.rust-lang.org/cargo/ |
| The Rust Reference | https://doc.rust-lang.org/reference/ |

**Version discipline.** Rust stabilises features continuously. Every feature used here is labelled where its availability is recent: `let ... else` (1.65), `OnceLock` (1.70), `LazyLock` (1.80), `impl Trait` in traits (1.75), `if let` chains (1.88, edition 2024), specialization (unstable — do not use). Verify against the crate's `rust-version` before relying on a feature; never assume from memory (CORE §6.1, `RULEBOOK/PROBLEM-SOLVING.md` §5).

## Rules

- Model the domain with types so invalid states are unrepresentable, then stop adding structure.
- Borrow errors are design questions. `.clone()` and `'a` annotations are answers of last resort, and each requires a stated reason.
- `Result` for recoverable failures, `panic!` for unrecoverable ones, `unwrap()` in tests only.
- Idiomatic Rust, never another language's shape with a stricter compiler.
- Clippy clean, formatting clean, zero warnings, no blanket `#[allow]`.

## Failure modes

- Writing a `struct` with private fields plus `get_x`/`set_x` accessors, which is Java.
- A trait with one implementation, a generic parameter with one concrete type, `dyn` in a hot generic-only path.
- `unwrap()` at every fallible call, so the "interface" is a panic-on-first-misuse API.
- Compiler errors answered with `.clone()`, `Arc<Mutex<_>>`, or a lifetime, with no understanding of the original error.
- `unsafe` blocks with no `// SAFETY:` comment, and no test that would catch the invariant breaking.