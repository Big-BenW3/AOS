# Anti-Patterns

Review checklist in code form. Each entry states the pattern, the defect it causes, and the fix. `SKILL.md` §15 is the gate.

---

## 1. Unnecessary cloning

```rust
// Bad: a clone per call to satisfy the compiler, in a loop, over owned data.
fn total(prices: &[Price]) -> Money {
    prices.iter().cloned().map(|p| p.value).sum::<u64>().into()
}


// Good: iterate by reference; Price need not even be Clone.
fn total(prices: &[Price]) -> Money {
    prices.iter().map(|p| p.value).sum::<u64>().into()
}


// Bad: cloning the whole structure to read one field.
fn user_name(user: &User) -> String {
    user.record.clone().name
}


// Good: borrow the field.
fn user_name(user: &User) -> &str {
    &user.record.name
}
```

Legitimate clones are deliberate value copies (a snapshot, crossing an API boundary that requires ownership). A `.clone()` answering a borrow error hides the design problem and usually adds an allocation in a loop (`ownership-and-borrowing.md` §8).

## 2. Excessive `.unwrap()` and `.expect()` in production paths

```rust
// Bad: three undecided failure paths in five lines, reachable from user input.
pub fn handle(raw: &str) -> Response {
    let parts: Vec<&str> = raw.split(':').collect();
    let name = parts[0].trim().parse::<f64>().unwrap();
    let config = std::fs::read_to_string("app.toml").unwrap();
    let port: u16 = config.lines().next().unwrap().parse().unwrap();
    ...
}


// Good: every reachable failure is a value the caller handles.
pub fn handle(raw: &str) -> Result<Response, HandleError> {
    let (name_raw, rest) = raw.split_once(':').ok_or(HandleError::Malformed)?;
    let name = name_raw.trim().parse::<f64>().map_err(|_| HandleError::Malformed)?;
    let config = read_config().map_err(HandleError::Config)?;
    let port = config.port;
    ...
}
```

`unwrap()` means "this failure is impossible, and I am not saying why". `expect("reason")` in production is acceptable only where the invariant is local and visible, with the reason stated in the message (`error-handling.md` §4). In a library, unwrap on input it does not control is a defect (`error-handling.md` §7).

## 3. Improper lifetime workarounds

```rust
// Bad: 'static added until the compiler stopped complaining; no caller can pass a real path.
pub fn load_config(path: &'static str) -> Config { ... }


// Good: the annotation matches the borrow, with no extra bound.
pub fn load_config(path: &str) -> Config { ... }


// Bad: an extra 'b unrelated to anything, added to move the error message.
fn describe<'a, 'b>(key: &'a str, value: &'b str) -> String { ... }


// Bad: a bound chain invented to satisfy the compiler.
impl<'a, T> Store<'a, T>
where
    T: 'static,
    'a: 'static,
{
    ...
}


// Good: the real bound is that the borrowed type outlives the borrow.
impl<'a, T: 'a> Store<'a, T> {
    ...
}
```

A lifetime annotation is a statement about borrowing relationships. If it was added to move an error message, it is wrong even when it compiles (`lifetimes.md` §9).

## 4. Unnecessary abstraction

```rust
// Bad: a trait with one implementation, injected through three signatures.
trait Clock { fn now(&self) -> Instant; }

struct SystemClock;
impl Clock for SystemClock {
    fn now(&self) -> Instant { Instant::now() }
}

fn report(c: &dyn Clock) -> Report { ... }          // nothing else will ever implement Clock


// Good: the concrete type, and the time is a parameter if the caller must control it.
fn report(now: Instant) -> Report { ... }


// Bad: a generic over one type that never varies.
fn render<T: Render>(canvas: &mut Canvas, scene: T) { ... }   // always HtmlScene


// Bad: a wrapper that forwards its arguments.
fn validate_input(input: &Input) -> Result<ValidInput, Error> {
    ValidInput::new(input)
}
```

Every structure must earn its keep (ENGINEERING-PHILOSOPHY §3). A trait with one implementation, a generic parameter with one concrete type, and a forwarding function are all prohibited without a second real call site or a named, future axis of variation.

---

## Additional patterns that produce the same class of defect

### `Rc<RefCell<T>>` everywhere

```rust
// Bad: shared mutable state accessed through two runtime-checked indirections,
// with aliasing the compiler can no longer see.
let state: Rc<RefCell<State>> = Rc::new(RefCell::new(State::default()));
let view = state.clone();
view.borrow_mut().count += 1;


// Good: ownership or parameters, checked at compile time; interior mutability only
// where a genuinely shared owner requires it (a mock, an observer callback).
fn increment(state: &mut State) {
    state.count += 1;
}
```

`Rc<RefCell<_>>` converts compile errors into runtime panics (a double `borrow_mut()` panics) and hides the data flow. Use it where a shared observer owns the data and nothing else can; never as the default container for "state".

### `.unwrap()` in libraries

A `pub fn` that panics on caller data remaps the caller's recoverable problem into the process's crash. Return `Result` (above, §2). `unwrap()` belongs in tests, in `main` for a tool where crash-on-error is the specified behaviour with a comment, and nowhere else.

### `String` parameters where `&str` works

```rust
// Bad: forces a heap allocation at every call site to call a read-only function.
fn greet(name: String) -> String { format!("hello, {name}") }


// Good: borrow; `impl AsRef<str>` when the call site has both `String` and `&str`.
fn greet(name: &str) -> String { format!("hello, {name}") }
```

`String` in a signature means "this function takes ownership". Reserve it for constructors and setters that store the value. Clippy's `ptr_arg` covers the same issue for `&Vec<T>` / `&String` parameters that only read.

### `Vec<T>` where a slice or iterator works

```rust
// Bad: clones a whole vector to read it (ptr_arg flags the &Vec version).
fn active(items: &Vec<Item>) -> Vec<&Item> {
    items.iter().filter(|i| i.active).collect()
}


// Good: a slice accepts a Vec, an array, and a reference to a Vec.
fn active(items: &[Item]) -> Vec<&Item> {
    items.iter().filter(|i| i.active).collect()
}


// Good: when the caller can consume it lazily, return an iterator instead of a Vec.
fn active(items: &[Item]) -> impl Iterator<Item = &Item> {
    items.iter().filter(|i| i.active)
}
```

### Over-generic functions

```rust
// Bad: a generic with one concrete type at every call site, plus a bound chain.
fn parse<T: Into<Config>>(raw: T) -> Result<Session, ParseError>
where
    String: Into<T>,
{
    ...
}


// Good: the concrete type.
fn parse(raw: &str) -> Result<Session, ParseError> { ... }
```

Generics earn their place when the behaviour is identical across types and callers profit. A generic that exists "for flexibility" costs monomorphisation, compile time, and readability, and buys nothing.

### Lifetime annotations added to silence the compiler

Covered in §3. The tell: the annotation exists, the author cannot explain the borrowing relationship it asserts, and a later edit to one signature breaks another signature the author never touched.

### Returning owned data to dodge borrowing

```rust
// Bad: a clone per call because the signature avoided a lifetime.
impl Report {
    fn title(&self) -> String {
        self.inner.title.clone()
    }
}


// Good: the borrow is the correct contract, and elision makes it one line.
impl Report {
    fn title(&self) -> &str {
        &self.inner.title
    }
}
```

Opposite error: returning a reference to a temporary (`&format!(...)`), which the compiler rejects and an agent "fixes" with `Box::leak` or an `unsafe` extension of the lifetime — a memory-safety defect dressed up as a lifetime fix.

### `unsafe` without a safety comment

```rust
// Bad: unsafe with no invariant, no origin, no proof.
unsafe { std::slice::from_raw_parts(ptr, len) }


// Good: origin, invariant, and window all stated; a test proves it.
// SAFETY: `ptr` is `Buffer::as_ptr` on a live `Buffer` of exactly `len` bytes;
// no mutable alias exists during this call because `self` is exclusively borrowed.
unsafe { std::slice::from_raw_parts(ptr, len) }
```

An `unsafe` block without a `// SAFETY:` comment is a defect even when it is correct, because the next reader cannot tell the difference. See `memory-and-performance.md` §9.

### Deep trait hierarchies

```rust
// Bad: four levels; every implementor carries nine methods, seven of them panics.
trait Node { fn render(&self); }
trait Element: Node { fn layout(&self); }
trait Container: Element { fn children(&self); }
trait Widget: Container { fn interact(&mut self); }

struct Button;
impl Node for Button { ... }
impl Element for Button { ... }
impl Container for Button {
    fn children(&self) { unreachable!() }        // Button has no children
}
...
```

Small, flat traits composed per implementor. A supertrait level that forces an implementor to `unreachable!()` is proof the hierarchy is wrong (`traits-and-generics.md` §8).

### `match` with a catch-all hiding cases

```rust
// Bad: an enum you own, matched with a wildcard that silently drops future variants.
match outcome {
    Outcome::Ok(v) => use_it(v),
    _ => log_ignore(),            // Cancel, Timeout, and everything future do nothing
}


// Good: every variant named; the compiler breaks the build when one is added.
match outcome {
    Outcome::Ok(v) => use_it(v),
    Outcome::Cancelled => metrics::count("cancelled"),
    Outcome::Timeout => metrics::count("timeout"),
}
```

`_` belongs on: ranges, `#[non_exhaustive]` foreign enums (where you must degrade gracefully, not `unreachable!()`), and repeated field patterns (`Variant { result, .. }`). It never belongs on a domain enum you own.

### A final note on the opposite error

Less ceremony is not the same as less code. Removing a `Result`, deleting a variant, collapsing a `match` into an `unwrap`, or dropping a `// SAFETY:` comment to shorten a file all make the diff shorter and the software worse (CODE-QUALITY §5.3). The correct Rust code for a requirement that covers failure paths is longer than the version that does not — that length is the requirement being met, not bloat.

## Failure modes

The review-grade list. Each entry is a defect you can name in a diff without reading the ticket.

- **`.clone()` on a compiler error.** The borrow checker asked a design question and got an allocation as an answer. See §1.
- **`.unwrap()` on a `Result` in a library's public path.** Converts the caller's recoverable problem into the process's crash. See §2.
- **A lifetime annotation the author cannot explain.** It exists, it compiles, and the next edit to an unrelated signature breaks this one. See §3.
- **A trait with exactly one implementation.** Indirection with no axis of variation. See §4 and the additional patterns.
- **`Rc<RefCell<T>>` as the default state container.** Converts compile errors into runtime panics and hides the data flow.
- **`Arc<Mutex<T>>` around single-threaded data.** Lock overhead and deadlock surface for nothing.
- **`unsafe impl Send for MyType`.** Defeats the compiler's only thread-safety check, to silence an error.
- **`fn f(s: String)` where `fn f(s: &str)` compiles.** Forces a heap allocation at every call site; Clippy's `ptr_arg` catches the `&String` variant.
- **`fn f(items: &Vec<T>)` where `&[T]` accepts a `Vec`, an array, and a slice.** Same allocation-forcing defect, and it rejects valid callers.
- **A generic parameter with one concrete type at every call site.** Monomorphisation, compile time, and reader cost, and it buys nothing.
- **`struct` with private fields and `get_x`/`set_x` methods.** That is Java. Use public fields for plain data records.
- **`panic!` on a caller-caused, recoverable condition.** The caller's data error became your process crash. See §2.
- **`_ => ...` on a domain enum you own.** Silently drops every future variant; use `#[non_exhaustive]` foreign enums for the wildcard.
- **A supertrait hierarchy forcing `unreachable!()`.** The level is wrong; flatten the traits and compose per implementor.
- **`unsafe` with no `// SAFETY:` comment.** A defect even when the code is correct, because the next reader cannot tell the difference.
- **`get_unchecked` with a comment that asserts nothing** ("should be in range"). Fails the first time the input shape changes.
- **Returning a reference to a temporary, "fixed" with `Box::leak`.** A memory-safety defect dressed up as a lifetime fix.
- **`Deref` implemented to borrow methods from another type.** Smuggles in an implicit upcast and hides the real type boundary.
- **`Box<dyn Error>` by value in a hot error path.** A typed enum is stack-resident and branchable.
- **A quoted speedup figure with no measurement on this workload.** A fabricated verification, which `RULEBOOK/CORE.md` §6, non-negotiable 1 forbids.
- **A `match` collapsed to `unwrap` to shorten a file.** Correctness traded for line count.