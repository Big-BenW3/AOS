# Object-Oriented Design in Dart

Dart is a class-based object language, deliberately and without apology. It is not a "structs and free functions" language like Rust, and it is not a prototype-based one like JavaScript. Understanding what Dart *is* — class-based, with implicit interfaces, first-class mixins, and a `const` object model — is what keeps designs idiomatic rather than transliterated.

The governing rule for this document: **use Dart's OO deliberately, and default to composition and value types.** A class hierarchy is a permanent commitment. Every abstract class and mixin is a concept a future reader must learn before changing anything.

## Composition over inheritance

Prefer holding a collaborator over extending a base class.

```dart
// BAD: inheritance used to reuse behaviour. Two unrelated things
// are now coupled, and the subtype inherits members nobody wanted.
class AuditedRepository extends BaseRepository {
  Future<void> save(Item i) {
    final result = super.save(i);
    audit.log(i);
    return result;
  }
}

// GOOD: the audit concern is a collaborator, injected, testable, and
// removable without touching the repository's type.
class AuditedRepository implements Repository {
  final Repository _inner;
  final AuditLog _audit;
  const AuditedRepository(this._inner, this._audit);

  @override
  Future<void> save(Item i) async {
    await _inner.save(i);
    await _audit.record(i);
  }
}
```

The test for inheritance (ENGINEERING-PHILOSOPHY §2.7): you should be able to say "X is-a Y **in the domain**", not "X wants Y's implementation". If the sentence is about wanting code, use composition.

## Mixins: real power, real cost

A mixin declares behaviour that can be applied to any class, and it can hold state. `with` applies it; `on` constrains which classes may apply it.

```dart
mixin Disposable {
  bool _disposed = false;
  bool get isDisposed => _disposed;
  Future<void> dispose() {
    _disposed = true;
    return Future.value();
  }
}

mixin Watchable on ChangeNotifier {          // `on` constrains the target
  void emit() => notifyListeners();
}
```

Costs, and they are real:

1. **A mixin is linearised into the class.** `with A, B` means B's members win conflicts over A's. Understanding a class with three mixins means understanding the linearisation order.
2. **A mixin is invisible at the use site.** A member of a `with`-applied mixin is not declared in the class body, so readers and IDE navigation miss it.
3. **Mixins can be over-constrained.** `on` ties the mixin to a specific base, which is inheritance in disguise.
4. **Dart 3 class modifiers changed the rules.** A `mixin` cannot be extended or implemented as a class. `mixin class` is the form that can be all three. Mix *into* plain classes only.

Use a mixin when:

- Two or more classes need the **same state and behaviour** and no inheritance relationship exists between them.
- The mixin is **stateless** or holds exactly one piece of state it owns completely.
- You can name the capability in one phrase (`Loggable`, `Closable`, `Validatable`).

Do **not** use a mixin for:

- One user. That is a private helper class or a top-level function.
- Behaviour you might want later (ENGINEERING-PHILOSOPHY §3).
- Sharing data. A mixin holding four fields is a base class with worse syntax.
- Cross-cutting business logic. That is a collaborator, injected.

**`mixin class` versus `mixin`:** prefer `mixin` unless you specifically need the class to be extendable or implementable as well.

## Interfaces: every class is one

Dart has no `interface` keyword because **every class declares an implicit interface** — the full member signature set, with no implementation. `implements` consumes it.

```dart
abstract class Repository {
  Future<void> save(Item item);
  Future<Item?> find(ItemId id);
}

class HttpRepository implements Repository { ... }       // supplies all members, inherits none
class CacheRepository extends Repository { ... }        // inherits the base implementation
```

| Keyword | Inherits implementation | Use when |
|---|---|---|
| `implements` | No | Adopting a contract, possibly multiple ones |
| `extends` | Yes, single | A genuine is-a relationship with shared implementation |
| `with` | Yes, multiple | Behaviour reuse across unrelated classes |

**Two distinct `abstract`-ish roles, and the distinction is worth making:**

- **`abstract class` as a base with implementation** — the correct tool for a shared base. Subclasses inherit and override.
- **`abstract class` as a contract only** — the Java idiom. Legal in Dart, but a Dart-native `interface class` (Dart 3) or a plain class used as an interface is clearer. Reserve `abstract`-as-contract for cases where the contract genuinely needs zero implementation and zero instances.

**The single-implementation interface rule:** an interface with exactly one implementation is a name, a level of indirection, and a test seam nobody uses. Introduce it at the second real implementation (ENGINEERING-PHILOSOPHY §2.6). The test seam argument is real but narrower than people claim — you can `implements` the concrete class in the test to fake it, or use a function parameter.

## Abstract classes, mixins, interfaces: choosing

| You need | Use |
|---|---|
| Shared implementation for a closed set of subtypes | `sealed class` + `switch` |
| Shared implementation for an open set of subtypes | `abstract class` base |
| A contract, no implementation, possibly multiple implementors | `interface class` or a plain `abstract class` |
| Stateful behaviour reused across unrelated classes | `mixin` |
| API added to a type you do not own | `extension` |
| A pure function that doesn't need state | top-level function |

## Sealed hierarchies for state modelling

This is the most valuable Dart 3 feature for design, and the place where the language out-performs both TypeScript and Java idioms.

```dart
sealed class Remote<T> {}
final class NotAsked<T> extends Remote<T> {}
final class Loading<T> extends Remote<T> {}
final class Success<T> extends Remote<T> { final T value; const Success(this.value); }
final class Failure<T> extends Remote<T> { final Object error; const Failure(this.error); }

Widget render<T>(Remote<T> state) => switch (state) {
  NotAsked<T>() => const Prompt(),
  Loading<T>() => const Spinner(),
  Success<T>(value: final v) => Content(v),
  Failure<T>(error: final e) => ErrorView(e),
};
```

The compiler now **enforces** that adding a state is a reviewed change: a new `final class Retrying<T>` makes `render` fail to compile until the case is written. No runtime check, no fallback branch that silently swallows a new state — which is what an `if/else` chain does.

Do not model state as a class with a `status` string plus four nullable fields. That admits thirty-two combinations of which four are legal, and nothing prevents the other twenty-eight.

## `const` constructors and immutable value types

Value types are the default for domain data, and `const` makes them cheap:

```dart
@immutable
final class Money {
  final int amount;            // minor units — avoids floating-point
  final String currency;      // ISO 4217
  const Money(this.amount, this.currency);

  static const zero = Money(0, 'USD');

  Money operator +(Money other) {
    if (currency != other.currency) {
      throw ArgumentError.value(other.currency, 'currency', 'cannot add $currency');
    }
    return Money(amount + other.amount, currency);
  }

  String format() => '${(amount / 100).toStringAsFixed(2)} $currency';

  @override
  bool operator ==(Object other) =>
      other is Money && other.amount == amount && other.currency == currency;

  @override
  int get hashCode => Object.hash(amount, currency);
}
```

The rules:

- `@immutable` documents it and enables the analyser's `must_be_immutable` lint for the class's fields.
- Every field `final`, or the class cannot have a const constructor.
- Operators `==` and `hashCode` overridden together, or neither.
- Transitions return new instances. No setters.
- A `const` static field for common values — zero allocation and `identical` comparisons.

Store money in minor units as an `int`, never a `double`. Floating-point arithmetic on currency produces results that fail the first audit.

## When a function beats a class

| Class | Function |
|---|---|
| Needs identity, lifecycle, or polymorphic dispatch | A single transformation |
| Holds state that changes over time | Derivable from inputs |
| Multiple related methods over shared state | One operation |
| Mocked in tests via an interface | Tested directly with an input and an expected output |

```dart
// BAD: a stateless class that formats a name
class NamePresenter {
  String present(String first, String last) => '$last, $first';
}

// GOOD
String presentName(String first, String last) => '$last, $first';
```

A class with only static members is a namespace wearing a class's costume. Dart has top-level functions; use them.

## Package organisation

```
lib/
  my_package.dart                 // the public API: exports only
  src/
    domain/
      money.dart
      account.dart
    data/
      account_repository.dart
    platform/
      client.dart
  src/**/src.dart                 // optional per-area barrels (use sparingly)
test/
  domain/
    money_test.dart
```

| Rule | Rationale |
|---|---|
| `lib/src/` holds everything internal. The name means "implementation". | Consumers importing `src/` break on any internal change. |
| `lib/<package>.dart` exports a deliberate, minimal surface. | The export list is the API contract. Every export is a promise. |
| Never barrel everything in `lib/src/`. | One giant export recreates the old java-style `common` package. |
| One concept per file; directory per bounded responsibility. | CODE-QUALITY §2. Grouping by type (`models/`, `utils/`) is the smell to avoid. |
| `test/` mirrors `lib/`. | A test for `src/domain/money.dart` lives at `test/domain/money_test.dart`. |
| `lib/` is the only path consumers can import. | `pub publish` enforces it. Treat it as the boundary from day one. |

Export deliberately:

```dart
// lib/my_package.dart
export 'src/domain/money.dart' show Money, Currency;
export 'src/domain/account.dart' show Account, AccountId;
```

The `show` clause is the API. Omitting it exports every public member of every file, which is how an API becomes unmaintainable.

## Failure modes

- **Deep class hierarchies.** Three levels of `extends` where a collaborator and two methods would do. Flutter's own widget tree is the exception that proves the rule — it is a framework's rendering contract, not domain logic.
- **A mixin with one user.** A private helper class reads better and costs less.
- **`abstract class` used as a contract with a single implementation.** The Java habit. Use the concrete type.
- **A base class that only forwards to a collaborator.** A wrapper that adds a name and a stack frame (CODE-QUALITY §5.1).
- **`sealed class` for an open hierarchy.** Sealed is closed by definition; if subtypes must be added in other libraries, use `abstract`.
- **Four nullable fields instead of a sealed hierarchy.** Models the states illegally and patches the symptom with `!`.
- **Mutable public state on a value object.** Every caller is a mutation site and no invariant survives.
- **A class that everything `extends` "to get the interface".** That is `implements`.
- **Public fields in `lib/src/` leaking through an unconstrained `export`.** The API becomes whatever the internals happened to be.
- **`export`-ing everything from `lib/src/` with no `show`.** Uncontrolled API surface with no contract.
- **A static-only class of helpers.** Use top-level functions.
- **Modeling money with `double`.** Use `int` minor units in a value class.