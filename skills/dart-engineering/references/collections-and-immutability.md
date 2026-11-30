# Collections and Immutability

Dart's collections are objects with a rich, consistent API, and its `const` support is deeper than most languages'. Choosing the right collection and the right mutability contract is a correctness decision, not a style decision: the wrong collection is O(n) where it should be O(1), and a mutable collection exposed through a public API is a defect that surfaces far from its cause.

## Choose the collection by access pattern

| Need | Use | Why |
|---|---|---|
| Ordered sequence, index access | `List<T>` | O(1) index, O(1) append to a growable list. |
| Membership test | `Set<T>` | O(1) `contains`. `List.contains` is O(n) and is a real performance defect in hot paths. |
| Key → value | `Map<K, V>` | O(1) lookup, insertion-ordered by default. |
| Both sequence and membership | `List` plus a `Set` index | Two structures is honest; `list.contains` in a loop is quadratic. |
| Queue with O(1) removal from the front | `Queue<T>` (`dart:collection`) | `List.removeAt(0)` is O(n). `List` removal from the end is O(1). |
| Fixed small set of alternatives | `const <T>[...]` or an `enum` | Canonicalised, immutable, no allocation. |

```dart
final seen = <String>{};
for (final item in incoming) {
  if (!seen.add(item)) continue;        // Set.add returns false if already present
  seen.remove(item.toUpperCase());      // fine — a Set is mutable during iteration here only via other structure
}
```

Do not reach for `LinkedHashSet` explicitly; `Set` and `Map` literals are already `LinkedHashSet`/`LinkedHashMap` and preserve insertion order. Do not use `Iterable` as a storage type — it is not a collection, it is a lazy view, and iterating it twice may run the generator twice.

## Growable vs fixed-length

```dart
final a = <int>[];                       // growable — the default
final b = <int>[1, 2, 3];               // growable
final c = List<int>.filled(10, 0);      // fixed length, mutable contents
final d = List<int>.unmodifiable([1, 2]);  // fixed length, immutable contents
final e = const <int>[1, 2, 3];         // fixed, immutable, canonicalised
```

- A literal `[1, 2, 3]` is always growable unless the context is constant.
- `List.filled(n, value)` is fixed-length. `add` throws `UnsupportedError`.
- `List.generate(n, (i) => ...)` is growable.
- Fixed-length is faster to construct and smaller. Use it when the size is known and the list should not grow.

## `const` collections

`const` collections are canonicalised at compile time, allocated zero times at runtime, and deeply immutable — no element can be mutated, not only the container.

```dart
const allowedMethods = <String>{'GET', 'HEAD'};      // allocated once, globally
const grid = <List<int>>[                              // nested const works
  <int>[1, 2, 3],
  <int>[4, 5, 6],
];

bool isAllowed(String m) => allowedMethods.contains(m.toUpperCase());
```

A `const` collection is also `identical` to itself across stores:

```dart
final a = const <int>[1, 2];
final b = const <int>[1, 2];
print(identical(a, b));                                // true
```

**Use `const` for any collection whose contents are known at compile time and never vary.** This is the default choice in Flutter for widget lists and theme tables, where it removes allocation and lets the element tree skip the subtree entirely.

## Unmodifiable views

`UnmodifiableListView` and `UnmodifiableSetView` (`dart:collection`) wrap a collection in a read-only interface. The underlying collection remains mutable and reachable — this is a *defensive interface*, not an immutable value.

```dart
import 'dart:collection' show UnmodifiableListView;

class Board {
  final List<Tile> _tiles = [];
  UnmodifiableListView<Tile> get tiles => UnmodifiableListView(_tiles);
}
```

Use it when you must expose a field that changes over time (a cache, an accumulator) and you want to prevent *callers* from mutating it. Do not use it as a substitute for a const or immutable value object — the caller can still `List.of(board.tiles)` and the value can change under them.

## Immutability

Three levels, and the distinction matters:

**Shallow immutability** — the container cannot be reassigned or have elements added, but elements can be mutated. `final list = <Mutable>[...]` is shallow-immutable.

**Deep immutability** — every nested element is also immutable. Achieved by `const` collections of immutable elements, or by constructing whole object graphs from `final` fields.

**Structural immutability (copy-on-write)** — the container is immutable, but operations return new containers: `list.where(...).toList()`, `map.values.toSet()`, `const x + [y]`.

`const` is the only mechanism that produces deep immutability the compiler verifies. Everything else is a convention, and conventions are not enforced.

```dart
@immutable
final class Matrix {
  final List<List<double>> rows;
  const Matrix(this.rows);

  Matrix operator *(Matrix other) => Matrix([
    for (var r = 0; r < rows.length; r++)
      [for (var c = 0; c < other.rows.length; c++) dot(rows[r], column(other, c))]
  ]);
}
```

A `const` constructor forces `rows` to be a `const` list of `const` lists, so the immutability is enforced by the compiler at the construction site, not by a comment.

## `freezed`-style immutable data

`package:freezed` and `package:built_value` generate deep-copy `copyWith`, `==`/`hashCode`, and union/sealed-state classes from annotated declarations. They remove a large amount of boilerplate and they are genuinely useful when:

- The data class has **five or more fields**, so `copyWith` would otherwise be a real maintenance cost.
- The model is a **sealed union** where exhaustiveness matters (freezed generates the sealed hierarchy for you).
- The data crosses **a serialisation boundary** (JSON, Isolate message, storage) and needs a typed codec.

They do **not** earn their keep when:

- The class has one or two fields — a hand-written `final` class with `==`/`hashCode` via `Object.hash` is shorter and has no code-generation step.
- The project has no serialisation need and no union states.
- The team cannot run `build_runner`, in which case the generated files are an unreproducible build artifact — treat that as a blocker, not a preference.

`freezed` is a **dependency decision**: it adds `build_runner`, the plugin, and generated files committed to the repository. Evaluate it against CODE-QUALITY §6 and ENGINEERING-PHILOSOPHY §3 before adopting, and record the decision.

## Collection literals vs constructors

| Prefer | Over | Why |
|---|---|---|
| `const [a, b]` | `List.unmodifiable([a, b])` | Literals are canonicalised, const-aware, and shorter. |
| `{...a, ...b}` | `Set.from(a)..addAll(b)` | The spread reads as what it is and is const-compatible. |
| `{for (final u in users) u.id: u}` | `Map.fromIterable(users, key: (u) => u.id)` | Same semantics, no callback indirection. |
| `<int>[...a, ...b]` | `List.of(a)..addAll(b)` | One allocation and one type declaration. |
| `List.generate(n, (i) => f(i))` | `(for` with a counter | A clear, supported idiom. |

Constructor forms — `List.from`, `Map.from`, `Set.of`, `List.unmodifiable` — exist for the cases the literal cannot express: invariants, defensive copies, non-const conversion from another type.

```dart
// A defensive copy at a boundary, with an explicit invariant:
Set<Email> emailsOf(Iterable<Object?> raw) =>
    raw.whereType<String>().map(Email.parse).toSet();
```

The `whereType<X>()` pattern is the idiomatic, type-safe filter — it validates and narrows in one pass, which is exactly what a boundary needs (SECURITY §4).

## Collection control-flow elements

```dart
final rows = [
  for (final item in items)
    if (item.visible) Row(item.name, item.total),
];

final query = {
  'page': n.toString(),
  'limit': '50',
  if (filter != null) 'q': filter!,
};
```

Spread is null-aware with `...?`. Collection `if` and `for` are the idiomatic way to build a parameterised collection in one expression; they are not a substitute for a restructure when the expression grows past a line or two.

## Failure modes

- **`List.contains` in a loop.** Quadratic by accident. Use a `Set`.
- **A mutable collection exposed as a public field.** Every caller is now a mutation site and the class cannot maintain any invariant.
- **`UnmodifiableListView` treated as immutability.** It blocks the *caller*, not the *class* or the value.
- **`final list = <Mutable>[...]` and then mutating elements.** The type says nothing; only the element types carry the mutability contract.
- **`const` on a list of non-const elements.** Does not compile; the fix is to make the elements const, not to drop the `const`.
- **Iterating a lazy `Iterable` twice.** Values are regenerated and the generator may run twice. Materialise with `.toList()` when you need a stable collection.
- **Using `Iterable<T>` as a field type.** The reader cannot tell whether it is a list, a view, or a generator, and re-iteration may be expensive or impossible.
- **Adopting `freezed` for a two-field class.** A code-generation dependency and generated files for what `final` fields and `Object.hash` express in eight lines.
- **Returning an internal `List` and relying on the caller's good manners.** Copy at the boundary, or expose an unmodifiable view.
- **`Map.fromIterable` with a callback when a collection `for` reads better.** The literal form is the idiomatic one.