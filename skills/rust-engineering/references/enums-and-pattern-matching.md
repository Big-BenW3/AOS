# Enums and Pattern Matching

Rust has no null, no exceptions, and no sentinel values. Instead it has two enums in the standard library — `Option<T>` and `Result<T, E>` — and a `match` expression that must be exhaustive. That combination is the language's core vocabulary for states, failures, and branching.

## 1. Algebraic data types

An enum in Rust is a sum type: a value is *one of* the variants, and each variant carries its own data. Combined with structs (product types), it is the entire modelling toolkit:

```rust
pub enum Event {
    Created { at: Instant, by: UserId },
    Updated { at: Instant, by: UserId, field: Field },
    Deleted { at: Instant, by: UserId, reason: Option<String> },
}
```

The rule this replaces: a struct with a `kind: EventKind` field plus fields that are only valid for some kinds. That struct can represent `Created { deleted: true, reason: Some(...) }`, which is not a state in the domain. The enum cannot. Making illegal states unrepresentable is the primary design technique in Rust (CODE-QUALITY §3: honest types).

Fields in enum variants may be:

- **struct-like** (`Variant { a: T }`) — preferred; named, readable, extensible without breaking positional callers.
- **tuple-like** (`Variant(T)`) — for single-type wrappers and newtypes.
- **unit** (`Variant`) — for tag-only states.

## 2. `Option` and `Result` as the core vocabulary

```rust
let user = users.get(&id);                // Option<&User>: "maybe absent"
let total = parse_total(&row);            // Result<Money, ParseError>: "maybe failed"
```

- **`Option<T>`** means *a value may be absent*. Never "a value that might be null and might be faked with 0 or an empty string". Methods: `map`, `and_then`, `unwrap_or`, `unwrap_or_default`, `unwrap_or_else`, `ok_or`, `filter`, `take`, `as_ref`, `as_deref`, `is_some_and` (1.70).
- **`Result<T, E>`** means *a fallible operation*. `Ok` for success, `Err` for failure. Methods: `map`, `map_err`, `and_then`, `unwrap_or_else`, `ok`, `err`, `as_ref`, `transpose`, and the `?` operator (`error-handling.md` §1).
- Do not design an API returning `Result<Option<T>, E>` where `Option<Result<T, E>>` is meant (or vice versa) — they answer different questions: "a lookup may fail, and may find nothing" is `Result<Option<T>, E>`.

Never use `unwrap()`/`expect()` as the answer to an `Option` in a public path (`error-handling.md` §4).

## 3. Exhaustive matching

```rust
fn describe(job: &Job) -> String {
    match job {
        Job::Queued { payload } => format!("queued: {}", payload.kind()),
        Job::Running { worker, .. } => format!("running on {worker}"),
        Job::Done { result, .. } => format!("done: {result}"),
        Job::Failed { error, .. } => format!("failed: {error}"),
    }
}
```

The compiler verifies every variant is covered. **Exhaustiveness is the safety property**: adding a variant to the enum becomes a compile error at every `match` instead of a silent fallthrough. That is CODE-QUALITY §3's "exhaustiveness" rule made mechanical, and it is the single strongest argument for enums over booleans and strings.

Rules:

- **Never write a catch-all `_` arm to silence exhaustiveness for a domain enum you own.** Each one suppresses the compile error that a future variant would raise.
- `_` / `..` is correct for: matching digits or ranges; ignoring repeated fields (`Job::Done { result, .. }`); foreign enums marked `#[non_exhaustive]` where you cannot know all variants.
- `match` returns a value — use it as an expression, not a statement, whenever the arms produce different values.

## 4. `if let`, `let ... else`, and `matches!`

`match` with two arms is usually noise. Prefer:

```rust
// One pattern, no else.
if let Some(total) = order.total() {
    charge(total);
}

// Exhaustive-inverted: continue only in the expected case, fail otherwise.
let Some(line) = text.lines().next() else {
    return Err(ParseError::Empty);       // 'else' must diverge: return, break, continue, panic!
};

// Boolean membership test without a binding.
if matches!(state, State::Running { .. }) { ... }
```

Rules:

- `if let Some(x) = v` is a `match` with one arm and a `skip`. Use it when the `else` path is genuinely "do nothing".
- `let ... else` (1.65; version-dependent) is the guard-clause idiom: bind on success, diverge on mismatch. The `else` block must diverge — this keeps the happy path a straight line through the function, which is what CODE-QUALITY §4.1 wants.
- `if let ... else` (a two-arm `if let` with a real else) is for a binary decision; when the decision is on an enum with three states, use `match`.
- `if let` **chains** (`if let Some(a) = x && let Some(b) = y`) are recent — edition 2024 / 1.88, version-dependent. Verify against MSRV before use; otherwise nest or use a `match` on the tuple.
- `matches!` is the assertion-shaped form: `if matches!(e, Err(ParseError::Invalid))`.

## 5. Matching on references

Matching a reference with a non-ref pattern moves or copies, and the binding mode decides what the arms see:

```rust
match option_ref {
    Some(inner) => ...,          // inner binds by move/copy of the match scrutinee's mode
    None => ...,
}
```

Modern Rust determines the default binding mode from the pattern. Be explicit when the type is not `Copy`:

```rust
// Borrow the inner values: 'ref' / 'ref mut'.
match &events {
    Event::Created { by, .. } => process(by),           // by: &UserId
    Event::Failed { error, .. } => log(error),           // error: &JobError
}

// Consume the value when it is owned and you no longer need the original.
match take_event(&mut queue)? {
    Event::Deleted { reason, .. } => { if let Some(r) = reason { notify(r) } }
    other => queue.push_front(other),
}

// Match ergonomics: 'ref' when you want a reference to a field of a borrowed match target.
for record in &rows {
    if let Row { active: true, value, .. } = record { ... }   // value: &i64
}
```

Common failure: `match value { Some(v) => ..., None => ... }` where `value` is `&Option<String>` — the compiler tells you the mode, and the fix is either to match on `value` with `&` patterns or to dereference with `as_ref()`/`as_deref()`. `Option::as_deref` turns `Option<&String>` into `Option<&str>`, which is usually what the arm wants.

## 6. Guards, bindings, and or-patterns

```rust
match reading {
    Reading {
        unit: Unit::Celsius, value, ..
    } if value < 0.0 => reject("below absolute zero"),          // guard clause
    Reading { value, unit, .. } if value.abs() < 1e-9 => reject("noise"),
    Reading { unit: Unit::Fahrenheit, value, .. } if value < -459.67 => reject("invalid"),
    Reading { unit, value } => accept(convert(unit, value)),
}

match shape {
    Shape::Circle { radius, .. } | Shape::Sphere { radius, .. } => area(*radius),  // or-pattern
    _ => 0.0,
}
```

Rules:

- A guard is a refinement, not exhaustiveness. A `match` guarded on every arm still needs a fallback (clippy: `match_like_matches_macro` tells you if the guards are the only content — use `matches!` then).
- Guards cannot move values out of the matched binding; they see the binding, so clone-free filters work on references.
- Or-patterns bind the same set of names in every alternative — a name missing in one branch is a compile error, which is what keeps `|` honest.
- Do not use a guard as validation for arbitrary input where a proper type would do. A guarded `match` on `Reading { value, .. }` validating every branch is enum-as-validation theatre; validate once at the boundary (`Result` + parse).

## 7. `#[non_exhaustive]`

`#[non_exhaustive]` on an enum or struct says: *this will grow; other crates must handle unknown variants/cases.*

```rust
#[non_exhaustive]
pub enum Backend {
    Postgres(PostgresConfig),
    Sqlite(SqliteConfig),        // more coming
}

// Downstream MUST include the wildcard, enforced by the compiler.
match backend {
    Backend::Postgres(c) => ...,
    Backend::Sqlite(c) => ...,
    _ => unreachable!("unknown variant handled generically"),   // must diverge on new ones
}
```

Use it on enums and struct fields in a public API that will gain variants or fields. It converts a breaking change into a handled one for downstream code, at the cost of forcing a wildcard in their code — a deliberate trade, documented at the definition site. Never use it to avoid enumerating your own variants inside your own crate (it does not apply there anyway).

## 8. The newtype pattern

```rust
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct UserId(pub u64);

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Email(String);

impl Email {
    pub fn new(raw: &str) -> Result<Self, EmailError> { ... }   // validation at construction only
}
```

A newtype makes a primitive carry domain meaning: `Vec<UserId>` cannot accept an `OrderId` by accident, and validation happens once — at the constructor — instead of at every use. It costs nothing at runtime (zero-sized wrapper, erased) and is the answer to CODE-QUALITY §3's "prefer domain types over primitives where the primitive is ambiguous". Derive `Debug`, `Clone`, `Copy` for small values, and `PartialEq`/`Eq`/`Hash` for map keys; derive `Serialize`/`Deserialize` via serde with `#[serde(transparent)]` only when the wire format must be identical.

## 9. `Option`/`Result` combinators versus `match`

Combinators collapse the two- and three-line `match` into an expression:

```rust
// A lookup with a default and a transformation, in one expression.
let display = users.get(&id).map(|u| u.name.clone()).unwrap_or_else(|| "unknown".into());

// Convert an Option into an error where the error is not the default.
let config = settings.get("retry").ok_or(ConfigError::MissingRetry)?;

// Chain fallible steps without a pyramid.
let invoice = orders.get(&id).and_then(|o| o.invoice()).ok_or(Error::NoInvoice)?;
```

Use them for the common one- or two-step shapes. Use `match` when there are three or more arms, when the arms do something different (not just producing a value), or when the reader has to reason about which cases exist. A chain of `map`/`and_then`/`unwrap_or` where one branch does logging and another returns an error is harder to read than the `match` it replaced — CODE-QUALITY §4.1's straight-line rule applies.

## Rules

- Model states as enums; no `kind` field plus conditionally-valid fields.
- `Option` for absence, `Result` for failure; never a sentinel, never a faked null.
- Exhaustive `match` over enums you own; `_` only for foreign `#[non_exhaustive]` types, ranges, or ignoring repeated fields.
- `if let` for one arm, `let ... else` for guard clauses, `matches!` for membership.
- Newtypes for domain meaning; validate at construction, once.
- Explicitness on `ref`/`ref mut` when matching borrowed values by value would move.

## Failure modes

- A struct with a `state: String` field and four `bool` flags, admitting illegal combinations.
- `match` with `_ => {}` on a domain enum, so a future variant silently does nothing.
- `unwrap_or_default()` returning `0`, `""`, or an empty `Vec` where the caller should have seen an error.
- `match v { Some(x) => ... }` where `v` is borrowed, moving the inner string out of a shared reference.
- `if let` chains on edition 2021, which do not compile on the crate's MSRV.
- A newtype `Email(String)` that never validates, so the type promises a check that does not exist.
- A guard on every arm in place of a validation layer, so invalid states still exist in the type and the "validation" is four `if value >` checks nobody tests together.
- Using `unreachable!()` for `#[non_exhaustive]` foreign variants, so the upstream addition crashes instead of degrading.