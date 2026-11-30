# The Dart Type System

Dart is statically typed and its type system is **sound**, in the strong sense: the static type of an expression is a guarantee about the runtime type, not a preference. Combined with null safety, this means a type error caught at analysis time cannot become a runtime surprise. That is a much stronger property than TypeScript's, where unsoundness is a normal, expected part of the language and `any` is an accepted escape route.

The agent's obligation is to use that strength rather than route around it.

## Static, strong, sound

| Property | Dart | TypeScript |
|---|---|---|
| Compile-time checking | Yes, and it is a compiler in the language specification, not a linter plugin | Yes, but with documented unsoundness in sound mode |
| Runtime type checks | Present — casts and `as` are checked | Absent for the most part; a type assertion is erased |
| Null soundness | Sound by language design | Opt-in via `strictNullChecks`, still unsound in places |
| `dynamic` | Disables static checking, soundness still enforced at the boundary | Same, plus `any` which erases in more places |
| Soundness escape | `is`/`as` are *checked*; `!` throws | `as` is erased; `as any` cannot fail |

The practical consequence: **an `as` cast in Dart is checked, so it is a runtime error and not a silent lie.** A `String x = value as int` throws. But you should not write it — the compiler almost always can infer the type, and if it cannot, the code is doing something it should not be doing.

## `dynamic` vs `Object` vs `void` vs `Never`

These four are routinely confused, and the confusion produces untyped code that passes review because the signatures "look typed".

| Type | What it means | When to write it |
|---|---|---|
| `Object` | A non-nullable object of any type. Members only `Object`'s. | "I take something, I do not care what." |
| `Object?` | Any object, possibly null. | Deserialised JSON, plugin channels — anything crossing an untyped boundary. |
| `dynamic` | **Disables static checking entirely.** Any member access compiles. | Only at a boundary you immediately narrow. Never in a return type. |
| `void` | A value that must be ignored. | Side-effecting functions — and `Future<void>` for async ones. |
| `Never` | A type with no values. The bottom type. | Functions that never return. |

```dart
// BAD: `dynamic` on a signature. Every caller is now unchecked, and the
// compiler cannot warn any of them.
void emit(dynamic event) => _sink.add(event);

// GOOD: the boundary is typed; the one place that must accept anything is narrow.
void emit(Object event) => _sink.add(event);
```

```dart
// BAD: using `Object` and then casting
String name(Object value) => value as String;

// GOOD: `is` narrows, and the analyser proves the branch
String name(Object value) {
  if (value is String) return value;
  throw ArgumentError.value(value, 'value', 'expected a String');
}
```

**`dynamic` is Dart's `any`, and it is worse.** In TypeScript, `any` at least behaves consistently with the rest of the language. In Dart, `dynamic` interacts with soundness so that a member access the compiler accepted may not exist — the failure surfaces as a `NoSuchMethodError` in a place that type checked cleanly. Rule: `dynamic` appears in a public signature **only** when its immediate next action is a narrowing check. Everything else is `Object?`.

## Generics

Dart generics are reified — the type arguments exist at runtime. A `List<int>` at runtime really is a list known to hold ints, and `list is List<int>` works. This is unlike Java's erasure and it is a genuine capability.

```dart
class Cache<K, V> {
  final Map<K, V> _store = {};
  V? get(K key) => _store[key];
  void put(K key, V value) => _store[key] = value;
}
```

**Bounds** constrain the type argument, as in Java:

```dart
T maxOf<T extends Comparable<T>>(T a, T b) => a.compareTo(b) >= 0 ? a : b;
```

**Generic methods** can infer their arguments; **generic classes** cannot infer at construction from assignment context beyond the obvious cases, so write them out when it improves readability.

**Covariance.** Dart's generics are covariant, and this is sound *because* Dart has no mutable arrays. A `List<int>` is a `List<num>` is a `List<Object>` for reading, because the language cannot express writing to a `List<num>` as an `int` when it holds something wider. Related, and non-negotiable:

```dart
List<int> ints = [1, 2, 3];
List<num> nums = ints;          // fine — covariant, read-only use
nums.add(1.5);                  // compiles, and throws at runtime
```

Do not rely on this. Assign to the widest type you actually read from, and use `List<num>` as the declared type when you intend to add doubles.

**Never use raw types.** `List` means `List<dynamic>`; enable `strict-raw-types` where the team accepts it.

## `FutureOr<T>`

`FutureOr<T>` is the union `T | Future<T>`. Dart's own core APIs use it (`Future.then`, `scheduleMicrotask`) as a convenience.

```dart
FutureOr<int> compute(int a, int b) {
  if (a < 0) throw RangeError('negative');
  return a + b;                    // sometimes sync, sometimes async
}
```

**Never use `FutureOr<T>` as a return type of your own API.** It forces every caller to handle both cases, which they do by `await`ing everywhere, which means you have gained nothing and lost clarity. If an API is sometimes synchronous, expose it synchronously and wrap at the call site.

## Records

Records are anonymous, immutable, structural value types (Dart 3.0). They are the correct return type for a function that genuinely returns two independent values — the pattern that otherwise produces a one-use wrapper class.

```dart
(String, int) pick(List<String> xs) {
  final longest = xs.reduce((a, b) => a.length >= b.length ? a : b);
  return (longest, longest.length);
}

final (text, length) = pick(['a', 'bb', 'ccc']);    // positional destructure
```

Named fields make records readable at the call site:

```dart
({double lat, double lon}) parsePoint(String raw) { ... }

final point = parsePoint('51.5,-0.1');
print(point.lat);        // named field access
final (:lat, :lon) = point;      // named destructure
```

Records are **structurally** typed, so `({double lat, double lon})` and `(double lat, double lon)` are the same type. Two records with the same field names and types are interchangeable. They are equal by value, and they are `const`-constructible.

**Do not use a record where a domain type is correct.** A record with three fields that travel through five functions is a nameless tuple that readers decode by position. A small final class with named fields and a doc comment is the right answer when the shape is a concept.

## Pattern matching

Dart 3.0 patterns destructure and switch exhaustively.

```dart
// Switch expression: an expression that evaluates to a value, no fallthrough, no `break`.
String describe(Object o) => switch (o) {
  int i when i < 0 => 'negative',
  int i when i == 0 => 'zero',
  int i => 'positive',
  String s => 'string: $s',
  List<Object?>() => 'empty',
  List<Object?> l when (l.length) > 3 => 'long list',
  _ => 'other',
};
```

Pattern kinds: literal (`1`, `'x'`), wildcard (`_`), variable (`final x`, `var x`, or bare `x` in a switch case), type (`int`), null-check (`== null` / `!= null`), null-assert (`subpattern!`), relational (`> 3`, `>= 0`), cast, list (`[a, b]`), map (`{'key': v}`), record (`(a, b)` / `(:lat, :lon)`), object (`Point(x: final px, y: final py)`), and logical-or (`'a' | 'b'`).

```dart
switch (result) {
  case final Ok(value: final v):      // object pattern inside a case clause
    handle(v);
  case final Err(failure: final f) when f is Transient:
    retry();
  case final Err(failure: final f):
    report(f);
}
```

**Patterns are the correct tool for destructuring a known shape.** They are the wrong tool for ad-hoc duck typing across unrelated types — write a sealed hierarchy and an exhaustive `switch` instead.

## Sealed classes and exhaustiveness

`sealed` marks a class as a *closed* hierarchy: every direct subtype must be a `final class`, a `sealed class`, or a `mixin`/`mixin class`, and all of them must be declared in the same library. The compiler then knows the full subtype set and can require an exhaustive `switch`.

```dart
sealed class Shape {}
final class Circle extends Shape { final double radius; Circle(this.radius); }
final class Square extends Shape { final double side; Square(this.side); }

double area(Shape shape) => switch (shape) {
  Circle(radius: final r) => 3.141592653589793 * r * r,
  Square(side: final s) => s * s,
};
```

Adding `class Triangle extends Shape` in a *different* file is a compile error (sealed classes cannot be extended outside their library), and adding one inside the same library makes `area` fail to compile until the new case is handled. That is the property that makes illegal states impossible and additions safe: **the change is forced to the places it must be reviewed.**

Sealed classes cannot be instantiated directly and cannot be `abstract` as well — `sealed` implies it.

**`base`, `interface`, `final`, `sealed`, `mixin` class modifiers (Dart 3.0)** let you specify how a class may be used:

| Modifier | Extending | Implementing | Mixing in |
|---|---|---|---|
| *(none)* | yes | yes | no |
| `mixin class` | yes | yes | yes |
| `interface class` | no — only `extends` via the same library | yes | no |
| `base class` | yes, and subclasses must also be `base`/`final`/`sealed` | no outside the library | no |
| `final class` | no outside the library | no outside the library | no |
| `sealed class` | only within the same library | no | no |

The honest default is no modifier. Add `interface class` when you intend a stable contract with no implementation sharing; `base class` when you intend implementers to inherit behaviour; `final class` when nobody outside the library should extend or implement it at all.

## Type promotion

The analyser promotes types after a check. Promotion applies to local variables and `final` fields — not to mutable fields, getters, or `this`. When promotion fails, the cause is always the same: the compiler cannot prove the second read sees the same value.

```dart
String firstNonEmpty(List<String?> xs) {
  for (final x in xs) {
    if (x != null && x.isNotEmpty) return x;   // promoted: x is String here
  }
  return '';
}

Object get first {
  final items = _items;                 // local copy — the promotion works
  if (items.isEmpty) return const [];
  return items.first;                   // no `!`, no cast
}
```

## `implements` / `extends` / `with` / `on`

| Keyword | Meaning |
|---|---|
| `extends` | Single inheritance of class implementation. |
| `implements` | Adopt a class's *implicit interface* — every Dart class declares one. Multiple implementors allowed. No implementation inherited. |
| `with` | Apply one or more mixins. Order matters: later mixins shadow earlier ones. |
| `on` | Restricts which classes may apply a mixin: `mixin M on Base {}`. |

Every Dart class is implicitly an interface. `class Foo implements Bar` requires `Foo` to supply every member `Bar` declares, with nothing inherited. This is how Dart does the "interface + impl" pattern when it is genuinely needed — but per ENGINEERING-PHILOSOPHY §2.6, one implementation is not a reason to declare an interface.

## Failure modes

- **`dynamic` as an escape hatch on a signature.** Defeats static checking for every caller and every future caller. Use `Object?`.
- **Generic classes with unconstrained type parameters that are immediately cast.** The bound should have been declared.
- **`FutureOr` as a return type.** Forces every caller into a dual-mode handler.
- **A raw `List` / `Map` / `Future`.** These mean `<dynamic>` and are the soundness hole reviewers miss.
- **Records with three or more fields passed through several layers.** A nameless tuple; write the class.
- **Pattern matching used as a substitute for a discriminated state model.** Patterns are excellent *within* a sealed hierarchy; they are poor *instead of* one.
- **Overriding `==` on a generic class without considering the type arguments.** Two `Box(1)` and `Box(1.5)` with `Object`-based equality will compare equal when they should not; compare the runtime types too.
- **Reading `value as T` to "make it work."** `as` is a checked cast and a throw. If you need a cast, the API boundary was mistyped.
- **Assuming `List<num>.add(double)` on a `List<int>`-derived variable is safe.** It compiles and throws; declare the type you intend to write to.
- **Using `switch` statements with fallthrough-style `case:` bodies instead of switch expressions.** Statements with `break` are legal but lose exhaustiveness checking and read worse than `switch (x) => ...`.