# Traits and Generics

Traits are Rust's abstraction mechanism: shared behaviour with static dispatch. They are also the easiest tool in the language to misuse. The governing rule is the same as everywhere else in this skill — **a trait must name a real, named axis of variation, and every structure must earn its keep** (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6, §3).

## 1. `impl` blocks and associated functions

```rust
impl Order {
    pub fn new(customer: CustomerId) -> Self            // associated fn (constructor)
    {
        Self { customer, lines: Vec::new() }
    }

    pub fn total(&self) -> Money { self.lines.iter().map(|l| l.subtotal).sum() }
    pub fn add_line(&mut self, line: Line) { self.lines.push(line) }
    pub fn into_invoice(self) -> Invoice { Invoice::from(self) }
}
```

Rules:

- One inherent `impl` block per type per file for the same behaviour; many blocks for different concerns is fine.
- Any `fn` without `self` is an associated function (`Self::new`), not a method.
- Constructors that can fail return `Result<Self, E>`; constructors that cannot return `Self`.
- Prefer `From`/`Into` over an inherent `into_x()` for conversions between your types (`From` is §10).

## 2. Generics and monomorphisation

A generic function is compiled once per concrete instantiation ("monomorphisation"): `fn max<T: Ord>(a: T, b: T) -> T` becomes two functions for `u32` and `String`. This is why Rust generics are zero-cost, and it has a cost: **every distinct instantiation is another copy in your binary and your compile time.**

Use generics when:

- The behaviour is genuinely identical across types (`sort`, `max`, `sum`, `parse_to`).
- You want the *caller's* type to flow through a pipeline (`Iterator` adaptors, `From` implementations).
- A function applies to anything implementing a trait (`impl AsRef<str>` for ergonomic string arguments).

Do not use generics when:

- There is exactly one type it is ever called with. That is a `TypeVar` used once — write the concrete type and remove the parameter.
- The "generic" is really a dynamic operation the caller performs. Take `&dyn Trait` or a closure instead.
- You are abstracting to be able to mock in tests. Prefer designing the dependency as a parameter with a concrete type; injecting a trait for one implementation is ENGINEERING-PHILOSOPHY §3's forbidden abstraction with one call site.

## 3. `dyn Trait` versus `impl Trait` versus generics

| | `fn f(x: impl Trait)` | `fn f<T: Trait>(x: T)` | `fn f(x: &dyn Trait)` |
|---|---|---|---|
| Dispatch | Static (monomorphised) | Static (monomorphised) | Dynamic (vtable) |
| `dyn`-compatible types | Yes | Yes | Yes |
| Heterogeneous collections | No (`vec![a, b]` impossible) | No | Yes (`Vec<Box<dyn Trait>>`) |
| Compile cost | One instantiation | One instantiation | One code path |
| Runtime cost | None | None | Indirect call, no inlining |
| Inferred type parameter | Anonymous, fixed | Named, reusable across params | n/a |

In argument position, `impl Trait` and `T: Trait` are the same thing (`impl Trait` is sugar for a fresh type parameter; `T: Trait` is required when the same parameter appears in two arguments or in a bound elsewhere).

- **Default: static dispatch.** Use generics/`impl Trait` unless you specifically need runtime polymorphism or want to control code size.
- Use `dyn Trait` for heterogeneous collections, for a genuinely open set of implementations (plugin boundary, an interpreter's node types), or when monomorphising every call site would bloat the binary — that last one is a measured decision, not a default.
- In return position, `impl Trait` (RPIT) is the modern default: opaque return type, callers cannot name the concrete type, no `Box`. `Box<dyn Trait>` remains for recursive types (`Box<dyn Node>` for a tree) and when `Sized` must be dropped.

## 4. Object safety

`dyn Trait` is only possible for object-safe traits. The rules:

- No generic type parameters on methods (one instantiation per type breaks a single vtable).
- `Self` may not appear by value in method arguments or return types.
- No associated `const`s and no non-static (associated) functions; `where Self: Sized` methods are excluded and simply not callable through `dyn`.
- The receiver must be a reference or a pointer (`&self`, `&mut self`, `Box<Self>`).

```rust
trait Draw {
    fn draw(&self, canvas: &mut Canvas);        // object safe
}

trait NotDraw {
    fn draw<T>(&self, target: T);              // generic → not object safe
    fn duplicate(self) -> Self;                // Self by value → not object safe
}
```

When you need both (a trait with a generic method), split it: an object-safe core trait plus an extension trait for the generic operations, implemented only when callers know the concrete type.

## 5. Associated types versus generic parameters

```rust
trait Converter {
    type Output;                       // one output type per implementor
    fn convert(&self, input: &str) -> Self::Output;
}

trait Serializer<Format> {            // one impl per format
    fn serialize(&self, format: Format) -> Vec<u8>;
}
```

Use an **associated type** when there is exactly one meaningful choice per implementor (`Iterator::Item`, `Converter::Output`, `Error::Source`). Use a **generic parameter** when a single type implements the trait for several choices.

The test: *can `Foo` implement `Serializer` for both `Json` and `Toml`?* Yes → generic parameter. *Can `Foo` implement `Converter` with two different `Output`s?* No — associated type.

## 6. Blanket impls and the orphan rule

The **orphan rule**: you may implement a trait for a type only if the trait or the type is local to your crate. `impl Display for Vec<u8>` — neither local — is forbidden. This keeps coherence: two crates can never add conflicting impls to a shared type.

**Blanket impls** implement a trait for every type satisfying a bound:

```rust
impl<T: Display> Report for T { }       // every Display type gets Report — powerful and irreversible
```

Blanket impls are final once shipped: no one downstream can specialise them. Use them for genuinely mechanical relationships (`impl<T: Error> From<T> for MyError` is *not* allowed — orphan + coherence; but `impl From<MyError> for Box<dyn Error>` is what the stdlib provides).

**Extension traits** are the legitimate escape hatch: define your own trait and implement it for a foreign type.

```rust
pub trait DisplayExt { fn red(&self) -> String; }

impl DisplayExt for str {
    fn red(&self) -> String { format!("\u{1b}[31m{self}\u{1b}[0m") }
}
```

This is a *named, scoped, opt-in* addition with no override risk, and it is the idiomatic way to add behaviour to std types.

## 7. Marker traits

`Send`, `Sync`, `Copy`, `Sized`, `Unpin`, `Eq`, `Ord`. Auto traits (`Send`, `Sync`) are compiler-derived; the rest are derived or manual.

- `Send` = may be moved to another thread. `Sync` = `&T` may be shared across threads. Both are what make `concurrency.md`'s guarantees hold.
- `Copy` = bitwise duplication, `!Copy` required for types with `Drop`.
- `Sized` = known size at compile time; almost every type is, and `?Sized` appears precisely to allow `dyn Trait` and slices.
- `Eq`/`Ord` must be consistent with `PartialEq`/`PartialOrd`; a type implementing `Eq` may not implement both "equal" and "not equal" for any pair (violating one breaks `HashMap` correctness).
- Never write a marker trait in application code. They are a type-system tool with language-level meaning.

## 8. Supertraits and trait hierarchies

```rust
trait Animal { fn name(&self) -> &str; }

trait Dog: Animal {                     // supertrait: an implementation must also implement Animal
    fn bark(&self);
}
```

One level is a clear "is a kind of" statement. Two or more levels of inheritance between traits is the deep-hierarchy anti-pattern (`anti-patterns.md`): it couples unrelated implementors and complicates every future bound. Prefer composition — many small traits, one implementor — over tall hierarchies. Rust's answer to Java's abstract classes is usually a smaller trait plus a function that takes it.

## 9. `From`, `Into`, `TryFrom`

```rust
impl From<Money> for Cents {                       // infallible conversions: From
    fn from(m: Money) -> Self { Cents(m.as_cents()) }
}

impl TryFrom<&str> for Email {                     // fallible: TryFrom
    type Error = EmailError;
    fn try_from(raw: &str) -> Result<Self, Self::Error> { ... }
}

let e: Email = raw.parse()?;                       // FromStr for user input
```

- Implement `From` for every infallible conversion between your types. `Into` comes free — never implement it directly.
- Implement `TryFrom`/`TryInto` for conversions that can fail, with a specific `Error`.
- Never implement `From<ErrorTypeA>` for `ErrorTypeB` as a way to make `?` "work" — `?`'s conversion is a real semantic choice; if every error quietly becomes `String`, the caller's `match` becomes impossible.

## 10. `Iterator` is the workhorse

`Iterator` is one trait with ~90 provided methods that compose into functional pipelines with zero allocation and zero dynamic dispatch:

```rust
let report: Vec<String> = orders
    .iter()
    .filter(|o| o.is_settled())
    .sorted_by_key(|o| o.placed_at)          // external sort, stable
    .map(|o| format!("{}: {}", o.id, o.total()))
    .collect();
```

Rules:

- Prefer iterator chains to manual index loops. They are not slower; `needless_range_loop` exists because the loop is usually a bug.
- `iter()` borrows, `iter_mut()` mutates, `into_iter()` consumes. Choosing the wrong one causes either a borrow error or an accidental move — the error message names which.
- Lazy adaptors do nothing until consumed (`collect`, `sum`, `for`). Any side effect you expect during `map` happens at consumption time, not before.
- Slice algorithms (`windows`, `chunks`, `split_at`, `contains`, `binary_search`, `sort_by`) are pre-built; write the loop only when the slice method genuinely does not exist.
- Avoid `collect()` when the caller can iterate: return `impl Iterator<Item = T> + '_` (RPIT) and let the consumer decide the container.

## 11. When a trait is the wrong tool

Write a plain function when:

- The behaviour is used once. A function is callable; a trait is callable *and* bound.
- There is only one implementation. `trait Storage { fn get(&self); }` plus one `impl` is a `fn` with extra steps.
- You need it only to inject a test double. Parameterise on the concrete type, or make the seam a function closure (`impl Fn(Id) -> Option<Row>`), which is simpler than a trait + generic + bound.
- The "abstraction" mirrors the implementation (ENGINEERING-PHILOSOPHY §2.7: hides nothing that will actually change).

Name the axis of variation when you do add a trait: **different rendering backends**, **different transport protocols**, **different storage engines**. If the sentence completes as "we might need this later", stop.

## Rules

- Generic by default; `dyn` for genuine runtime polymorphism or measured code-size wins.
- Associated types for one-per-implementor choices; generic parameters for one-per-instantiation choices.
- Object safety: no generics, no `Self`-by-value; split the trait when a method breaks it.
- `From`/`TryFrom` for conversions; never `From` as a debugging convenience.
- One trait level deep; small traits composed, never tall hierarchies.
- A trait with one implementation is a function wearing a hat — remove it.

## Failure modes

- `trait Logger { fn log(&self); }` with one implementation, injected via generics into six signatures.
- A generic parameter with one concrete type, costing monomorphisation and readability for nothing.
- `Box<dyn Trait>` in a hot path where a generic would have inlined — or the reverse, a generic meant to look clever in a cold path that bloats compile times.
- Implementing `From<LocalError>` for `anyhow::Error` (or a `String` error) so `?` compiles, destroying the caller's error handling.
- A trait hierarchy three levels deep, where every implementor implements all nine methods and seven of them panic.
- An extension trait whose name collides with a future stdlib trait, causing an ambiguity at every call site.
- A generic method on an object-safe trait, discovered only when `dyn` fails to compile.