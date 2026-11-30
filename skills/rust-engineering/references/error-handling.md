# Error Handling

Rust has no exceptions. Failure is a value in the type, handled at the call site, propagated with `?`. That is the whole mechanism — and the two decisions it demands from you are the rest of this document: **which failures are recoverable and which are unrecoverable**, and **what shape an error must take for the caller to act on it**.

## 1. Recoverable versus unrecoverable

| | Recoverable | Unrecoverable |
|---|---|---|
| Examples | Missing record, malformed user input, timeout, full disk, protocol desync | A `Vec` index out of range in data the program built itself, a broken internal invariant, a bug in a `match` arm that cannot occur |
| Representation | `Result<T, E>` / `Option<T>` returned to the caller | `panic!` (which unwinds or aborts) |
| Who decides | The caller, per call site | Nobody — the process stops or the thread dies |
| In library code | **Always this** | Only for genuine programming errors |

The dividing line is **who caused the failure**. A caller's bad input is recoverable: reject it with an error and let the caller handle it. A violation of *your own* invariant is unrecoverable: the program is already in a state the author did not plan.

```rust
pub fn retry(policy: Policy, attempts: u8) -> Result<Attempt, PolicyError> {
    if attempts == 0 {
        return Err(PolicyError::ZeroAttempts);   // caller's input, caller's to fix
    }
    ...
}
```

`unwrap()` and `expect()` are `panic!` wearing a disguise. In production paths they are undecided failure handling — an assertion that a failure cannot happen, made silently, at every call site. A library that unwraps on input it does not control converts the caller's data problem into the process's crash (see §7).

## 2. The `?` operator and `From` conversions

```rust
fn load_config(path: &Path) -> Result<Config, ConfigError> {
    let raw = std::fs::read_to_string(path)?;              // io::Error → ConfigError via From
    let parsed = toml::from_str(&raw)?;                   // TomlError  → ConfigError via From
    Config::compile(parsed).map_err(ConfigError::Compile) // explicit mapping when it differs
}
```

`?` does three things: on `Err`, returns early from the function; converts the error with `From::from` when the types differ; on `Ok`/`Some`, unwraps and continues.

Rules:

- `?` only propagates into a `Result` whose error type has a `From` impl from the source error (or where the types are identical). `?` on `Option` inside a `Result` function requires special handling — it does not compile; use `.ok_or(Err)?` or `Option::transpose`.
- `?` in `main` works because `main` may return `Result<(), E: Debug>`. In tests, `-> Result<(), TestError>` buys `?` everywhere.
- **Every `From` impl is a semantic decision.** `impl From<io::Error> for AppError` says every io error is an app error with that meaning. Do not add `From` impls only to make a function compile — it quietly reclassifies failures the caller can no longer distinguish.
- `map_err(|e| AppError::Load { path, source: e })` is the explicit form, and it attaches context the caller cannot reconstruct. Prefer it when the conversion is not a plain identity.

## 3. Error enums, `Box<dyn Error>`, and library conventions

```rust
#[derive(Debug, thiserror::Error)]
pub enum StoreError {
    #[error("record {id} not found")]
    NotFound { id: RecordId },

    #[error("store unavailable: {source}")]
    Unavailable { source: std::io::Error },

    #[error("record {id} locked by {owner}")]
    Locked { id: RecordId, owner: OwnerId },
}

impl std::error::Error for StoreError {}     // derives below; shown for clarity
impl std::fmt::Display for StoreError {}     // via thiserror's #[error] attributes
```

| Strategy | Use for |
|---|---|
| Typed enum (`thiserror`) | **Libraries and domains.** Callers match on variants; adding a variant is a semver event. The default for anything with `pub` functions. |
| `Box<dyn Error + Send + Sync>` | Harboring many heterogeneous error types without committing to an enum, or a small tool where the caller only prints. |
| `anyhow::Error` | **Binaries and applications** where context chains are printed/logged and nobody matches variants. |
| `String` / `Box<dyn Error>` by value in an enum variant | Rarely justified. It discards the source chain and forces string matching downstream — an anti-pattern. |

For a `pub` function, prefer returning an owned enum. For an internal `fn`, `anyhow::Result<T>` is fine if the crate already uses it — one error strategy per crate, not one per function.

## 4. `expect` versus `unwrap`

- **`unwrap()`** — panics with a fixed message ("called `Option::unwrap()` on a `None` value"). The message does not say *which* unwrap or *why* it was safe. Use **only in tests and examples**.
- **`expect("reason")`** — panics with a message that states the invariant. Acceptable in production where the invariant is local, visible, and the panic is preferable to smuggling a fake value:

```rust
const HEADER: &str = "id,name";                       // a literal: known non-empty
let (id, name) = HEADER.split_once(',').expect("HEADER contains a comma");
let total = values.iter().sum::<u64>().to_string();   // no fallible call at all
```

Each `expect` must state *why* the failure is impossible, in a form a reviewer can check. "It should be fine" is not a reason. Outside tests, an `expect` message that does not name an invariant is a defect.

- **`unwrap_or` / `unwrap_or_default` / `unwrap_or_else`** are legitimate production tools *when the default is the semantically correct answer* (a setting absent → default, a count absent → 0). They are defects when the default masks a failure the caller needed to see. Ask: *is this default a decision, or a guess?*
- Clippy's default set flags `unwrap_used` in `pedantic`, not in the standard set; enable it deliberately on library crates with an `#[warn(clippy::unwrap_used)]` at the crate root plus a comment.

## 5. Error context propagation

An error must answer three questions for the reader of a log or a traceback: **what failed, where, and why the context matters**.

```rust
// Without context — the caller sees "No such file or directory (os error 2)".
std::fs::read_to_string(&path)?;

// With context — path, operation, and the original preserved as source.
std::fs::read_to_string(&path).map_err(|source| StoreError::Open {
    path: path.clone(),
    source,
})?;
```

- Keep the `source` chain intact (`std::error::Error::source`); never replace a real error with a formatted string — that destroys the type.
- `anyhow`'s `context(...)`/`with_context(|| ...)` is the standard way in binaries: it wraps and chains without touching the underlying type.
- Do not log-and-return the same error at every level (CODE-QUALITY §4.2: one log at the boundary that decides). Propagate; log once.
- Never expose internal error detail to a client — no SQL, paths, stack traces, or library versions in a response (SECURITY §11). Map to a generic message server-side; the detail stays in the log with a correlation id.

## 6. `Option` versus `Result`

| Question | Return |
|---|---|
| "A value may simply not exist" | `Option<T>` — absent is not a failure. |
| "The operation may fail, and failure has a cause" | `Result<T, E>` — the caller must see why. |
| "A value is absent *and* the caller needs to know why" | `Result<Option<T>, E>` — "fail if the lookup fails, `Ok(None)` if not found". |
| Both "no input" and "bad input" are possible | Two variants of one error enum, or `Result<Option<T>, InputError>`. Never a `Result<T, String>`. |

Never model failure as `Option` (an absent `Option` tells the caller nothing about why), and never model absence as `Result` (`Err(NotFound)` where `None` says it plainly). `Option::ok_or`/`ok_or_else` and `Result::ok` bridge the two at the boundary where the distinction is settled.

## 7. Never `panic!` in a library

A library panicking on caller-supplied data is a defect:

- It aborts the caller's program or tears down their thread, with their process as the casualty.
- It converts a recoverable condition into a denial of service (see `memory-and-performance.md` §10 on panics as an availability bug).
- It bypasses `Drop` for unwound frames' *callers* only in some configurations; with `panic = "abort"` there is no unwinding at all, so no `Drop` runs anywhere.

`panic!` is correct in library code only for: an internal invariant that cannot be false (`unreachable!()` for a case the type system already forbids), a published limit with no recovery path, or a resource exhaustion with nowhere to go. Every one of those gets a comment saying which.

Indexing (`v[i]`, slices, `Vec` ranges) panics on out-of-range. In public functions, reach for `slice::get(i)` (→ `Option`) or `first()`/`last()`, and turn the absence into an error value. `assert!` on user data is the same defect in a smaller font.

## 8. `#[must_use]` and result hygiene

`Result` is `#[must_use]`: an ignored `Result` warns. `Option` is not, but should be treated the same. `#[must_use]` on your own types and functions forces the caller to handle the outcome:

```rust
#[must_use]
pub fn verify(&self, token: &str) -> Result<Claims, AuthError> { ... }   // ignoring it is a warning
```

Never `let _ = fallible_call();` — that is a swallowed error with extra steps (CODE-QUALITY §4.2). Handle it, propagate it, or state in a comment why discarding it is the specified behaviour (e.g. a best-effort cleanup whose failure has no handling path).

## 9. Testing failure paths

A failure path without a test is a path nobody has exercised:

```rust
#[test]
fn rejects_unknown_region() {
    let err = Config::new("eu-west-1").unwrap_err();   // unwrap_err: the Err is the subject
    assert!(matches!(err, ConfigError::UnknownRegion(_)));
}

#[test]
fn propagates_source_chain() {
    let err = load(&missing_path).unwrap_err();
    let source = std::error::Error::source(&err);
    assert!(matches!(source, Some(io::Error { kind: NotFound, .. })));
}
```

- Test every error variant you define, including the ones only deep code paths produce.
- Assert on the variant, not the `Display` string — string assertions break on every message rewording.
- For `#[should_panic]`, specify the expected substring: `#[should_panic(expected = "out of range")]`.
- Integration tests should assert the *behaviour* a caller sees: an error returned, not a crash (`skills/testing/references/unit-testing.md`).

## Rules

- `Result`/`Option` for everything the caller can act on; `panic!` only for broken invariants.
- `unwrap()` in tests; `expect("invariant")` in production only with a stated reason; defaults only when they are decisions.
- Library `pub` functions return a typed error enum; binaries may use `anyhow`; one strategy per crate.
- `From` impls and `map_err` conversions are semantic choices, never compile silencers.
- Preserve the source chain, attach context once, log once.
- Every error variant and every `expect` is tested or justified in a comment.

## Failure modes

- `unwrap()` on a `parse()` of user input — a malformed request crashes the server.
- `Box<dyn Error>` by value in an enum variant, losing the source and forcing string matching downstream.
- `map_err(|_| Error::Other)` discarding the only information the caller needed.
- `expect("todo")` / `expect("should work")` on every fallible call.
- `panic!("invalid state")` in a library where `Result::Err` was available, on caller-supplied data.
- `let _ = writer.flush();` so a failed write is invisible.
- A `Display` implementation that prints a bare "error", leaving the log unreadable.