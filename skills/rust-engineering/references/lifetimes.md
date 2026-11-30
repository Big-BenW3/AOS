# Lifetimes

Lifetimes are the compiler's way of naming the *scope in which a reference is valid*. They exist for one reason: a function that returns or stores a reference must be able to state that the reference does not outlive the data it points into. They never appear at runtime and change nothing about generated code — they are a proof obligation, not a mechanism.

## 1. Why they exist

```rust
fn first(items: &[String]) -> &str {
    items.first().map(String::as_str).unwrap_or("")
}
```

Without a lifetime annotation this is ambiguous: does the returned `&str` borrow from `items`, or from a local `String` created inside? The compiler requires an annotation only when it cannot infer the answer. That rule — **annotate when inference cannot, and the compiler tells you exactly when** — is the whole discipline.

## 2. Elision rules (the 99% case)

Three rules, applied in order, let most functions be written with **no lifetime annotations at all**:

1. Each elided lifetime in an input position becomes a distinct lifetime parameter.
2. If there is exactly one input lifetime position, it is assigned to all elided output lifetimes.
3. If there are multiple input lifetime positions but one of them is `&self` or `&mut self`, the lifetime of `self` is assigned to all elided output lifetimes.

```rust
// Rule 1: two inputs, no output — no annotation needed.
fn longest_len(a: &str, b: &str) -> usize { a.len().max(b.len()) }

// Rule 2: one input — the output borrows from it.
fn first_word(text: &str) -> &str { text.split_whitespace().next().unwrap_or("") }

// Rule 3: self's lifetime flows to the output.
impl Cacher {
    fn value(&self) -> &Config { &self.config }
}

// Rule 1 fails: two inputs, one output, and the compiler must know which input it borrows.
fn pick(a: &str, b: &str) -> &str
//             ^  ^       ^  needs 'a: see below
```

When elision cannot decide, the compiler emits `missing lifetime specifier` and you write the annotation. That is the only time to write one.

## 3. Writing the annotation correctly

```rust
fn longest<'a>(a: &'a str, b: &'a str) -> &'a str {
    if a.len() >= b.len() { a } else { b }
}
```

`'a` means: *the same scope for both inputs and the output*. The caller may pass references valid for any scope, and the result is valid only for the shortest of them. The annotation constrains the caller, which is the point: it forces the caller to keep all inputs alive as long as it uses the result.

Common, correct annotations:

```rust
// Output borrows from only one input: name only that one.
fn first_of<'a>(primary: &'a str, fallback: &str) -> &'a str {
    primary if !primary.is_empty() else fallback   // bug: fallback has no 'a — see below
}

// A struct holding a reference states that the reference lives as long as the struct.
struct Excerpt<'a> {
    text: &'a str,
}
```

Rules:

- Lifetimes are **bounds on the input**, and the output must not exceed them. The output is never allowed to invent a longer life than its inputs (see §6, the most common wrong "fix").
- When a struct holds a reference, the struct is parameterised by it: `struct Excerpt<'a>`. This is a signal — usually the data should be owned or the lifetime should be `'static`.
- `'_` in a signature means "anonymous but inferred"; use it when the parameter's lifetime is not related to anything else. It keeps the signature readable.

## 4. Variance and subtyping

Lifetimes are ordered: a longer-lived reference is a subtype of a shorter-lived one (`'long: 'short` reads "outlives"). Variance describes how a container propagates that relationship:

| Variance in `T` | Meaning | Rust types |
|---|---|---|
| Covariant in `T` | `&'long T` is usable where `&'short T` is expected | `&'a T`, `&'a mut T` (see below), `Box<T>` |
| Invariant in `T` | The exact lifetime must match | `Cell<T>`, `RefCell<T>`, `*mut T`, `fn(T) -> T` in argument position |
| Contravariant in `'a` | The opposite relationship on lifetime parameters | `fn(&'a T)` — a function taking a shorter-lived argument accepts a longer one |

Practical consequence: the compiler *shrinks* lifetimes to fit a covariant position, which is why `&String` coerces to `&str` and a `&'static str` works anywhere a `&'a str` is wanted. You almost never write variance manually. Do know two things:

- `&mut T` is covariant in `T` but **invariant in its lifetime** — this is what prevents a mutable borrow from silently extending.
- `Cell` and `RefCell` are invariant because interior mutability can observe mutations through them; that invariance is what keeps aliasing sound.

## 5. `'static`

`'static` means "valid for the entire duration of the program". It does **not** mean "stored in a static slot", "never freed", or "a constant". Things that are genuinely `'static`:

- String literals (`&'static str`) and binary constants.
- `const` items.
- Data owned by a value that itself lives forever (a `'static` thread, a spawned task).
- Leaked allocations (`Box::leak`), which are `'static` and never freed — a real memory leak, deliberate only with a stated reason.

Where `'static` shows up wrongly: adding `+ 'static` to a trait bound to silence an error. `T: 'static` does **not** mean "no borrowed data inside"; it means "no non-static references inside". It is a real, useful bound (`spawn` requires it) and a common bludgeon when it is used to push past a design problem. If a `'static` bound appears only because the compiler asked for one you could not explain, stop and understand the bound.

## 6. Lifetime bounds on impls

```rust
impl<'a, T> Parser<'a, T>
where
    T: AsRef<str>,
    'a: 'static,          // usually WRONG: demands 'static inputs
{
    ...
}

// Right: the bound describes a real relationship between the type and the data.
impl<'a, T: 'a> Handler<'a, T> {
    ...
}
```

`T: 'a` means "T outlives 'a" — the correct and common form, because it states that whatever T contains (a reference inside T) lives at least as long as the scope 'a for which T is used. `'a: 'static` demands the input be program-lifetime data, which is almost never true and is the classic "I added bounds until it compiled" mistake.

For `dyn Trait`, lifetime bounds default to inference in most positions (edition-dependent since 1.31); `Box<dyn Trait + 'a>` states it explicitly where it matters.

## 7. HRTB: `for<'a>`

A **higher-ranked trait bound** says "for every possible lifetime", which is what function pointers and closures that get called with many different lifetimes need:

```rust
fn run_with<F>(callback: F)
where
    F: for<'a> Fn(&'a str) -> usize,
{
    let owned = String::from("data");
    callback(&owned);       // &'x str for some local lifetime 'x
}
```

`for<'a> Fn(&'a str) -> usize` reads: *callable with a `&str` of any lifetime*. Without it, the compiler tries to pick one lifetime for all calls and rejects the call above.

Where HRTBs appear in practice:

- `Fn` trait bounds on higher-order functions (`traits-and-generics.md` §12).
- `impl Trait` parameter positions — RPIT and APIT elide HRTB for you, which is one reason they are preferred.
- Traits with lifetime-parameterised methods, e.g. `Iterator::next(&'a mut self)`.

Almost never hand-written once you use `impl Fn(&str) -> usize` in the parameter position — elision handles it. Write `for<'a>` only when the compiler asks, and understand which quantity is universally quantified.

## 8. When to avoid manual lifetimes

| Situation | Prefer |
|---|---|
| Returning a borrow from `self` | Rely on rule 3 (elision). No annotation. |
| Two inputs, output borrows from one | Name only that input's lifetime. |
| A struct holding references | Usually a design smell: take ownership of the data (`String`, `Vec`), or borrow at the call site instead. |
| Sharing a reference between threads/ownership | `Arc<T>` — the lifetime becomes the `Arc`'s, not the borrow's. |
| Long causal chains of `<'a, 'b>` | Stop. The type has more dimensions than the problem. Return owned values or restructure. |

`for<'a>` is the deepest marker: if a signature needs it in application code, the abstraction is probably misunderstandable. Closures and `impl Trait` usually remove the need entirely.

## 9. Common wrong "fixes", in code

**Returning a reference to a temporary.**

```rust
fn greet(name: &str) -> &str {
    &format!("hello, {name}")   // ERROR E0515: cannot return reference to a temporary
}
```

The `String` from `format!` dies at the closing brace. The fix is to change the return type to `String` — the correct expression of "the caller owns the result":

```rust
fn greet(name: &str) -> String {
    format!("hello, {name}")
}
```

**`Arc<Mutex<T>>` as a lifetime eraser.**

```rust
// "Fix": shares everything forever to avoid naming a lifetime.
fn build(store: Arc<Mutex<Store>>, inputs: Vec<&str>) -> Arc<Mutex<Result>>
```

The lifetime did not disappear; it became a runtime cost, a lock, and a lifetime measured in "whoever holds the Arc". The fix is `'a` on the borrow, or returning owned data.

**Returning owned data to dodge borrowing.**

```rust
fn name(&self) -> String {
    self.inner.name.clone()          // allocates every call because the signature is too timid
}
```

`fn name<'a>(&'a self) -> &'a str` is often correct and free. Clone to dodge a lifetime buys an allocation at every call site and hides the fact that the data was borrowed.

**Adding `'static` until it compiles.**

```rust
fn load(path: &'static str) -> Config       // now no caller can pass a runtime-built path
```

Each added `'static` shrinks the API until only constants work. Do not.

**Copying the struct so it can be returned.**

```rust
fn describe(&self) -> Describe { self.clone().into() }   // clone per call as an API shape
```

Prefer `impl Clone` semantics at the call site, or return a lightweight view.

## Rules

- Lifetimes are named only when elision cannot decide — the compiler tells you when, with a specific error.
- The annotation constrains the *inputs*; the output may never outlive them.
- `T: 'a` is the correct bound form; `'a: 'static` is almost always a wrong fix.
- `for<'a>` is for universally quantified call sites — it appears in higher-order code, rarely elsewhere.
- `'static` is a bound on references inside T, not a synonym for "global".
- When a lifetime fight lasts more than one turn, the design is wrong: return owned data or share with `Arc`.

## Failure modes

- `format!` in a return position, which the compiler rejects and the agent "fixes" with a `Box::leak` or an `unsafe transmute`.
- Adding `'static` or `T: 'static` bounds to force a compilation, silently excluding every dynamic caller.
- `Arc<Mutex<T>>` used as the answer to a borrow conflict that a parameter would have solved.
- A struct parameterised by `<'a>` that is copied at every call site because "lifetimes are contagious".
- `for<'a>` written into application signatures where a plain `&str` parameter would have compiled.
- Ignoring the compiler's `help:` text and adding annotations until the error moves rather than disappearing.