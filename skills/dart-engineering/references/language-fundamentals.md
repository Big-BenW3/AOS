# Dart Language Fundamentals

Everything in Dart is an object. Even functions, `null` (before null safety's `void`-ness), and closures are objects with a type and members. That single decision — no primitive/value-type split, no boxing at the language boundary — shapes the whole language, and it is the first thing an engineer arriving from Java or TypeScript gets wrong.

## The object model

Every value in Dart is an instance of a class. `int`, `double`, `String`, `bool`, and `Record` are classes with real members. `num`, `int`, and `double` extend `Object`; every non-nullable object extends `Object`.

```dart
final upper = 'hello'.toUpperCase();     // String is a class with real methods
final add = (int a, int b) => a + b;     // a closure is an object of type (int, int) => int
print(add is Object);                    // true
```

Functions are first-class values with their own types, expressed as function types: `int Function(int)` is a type like any other.

**Top-level declarations.** Dart allows top-level variables, getters, setters, and functions. A class is not required as a container — a utility "class" with only static members is a namespace wearing a class's costume.

## `final`, `const`, and `late`

| Modifier | Semantics | Cost |
|---|---|---|
| `final` | Assigned once; assigned at initialisation. Runtime initialisation, no re-assignment. | Free. |
| `const` | A compile-time constant. Also makes the *context* constant — a `const` constructor produces a canonicalised instance. | Zero runtime allocation for canonicalised values. |
| `late` | Deferred initialisation with a **runtime check** on first access. | Adds a check per read and a `LateInitializationError` failure mode. |

```dart
final name = computeName();
const pi = 3.141592653589793;
const list = <int>[1, 2, 3];            // deeply immutable, canonicalised

late final cache = _buildCache();      // lazy, built once, checked on access
late int counter;                      // NOT final: assignable, checked on access
```

**Use `const` wherever the value is a compile-time constant.** In Flutter this is not style — a `const` widget skips the element entirely and allocates nothing, so it removes both build and memory cost. In Dart packages, `const` class instances are canonicalised: two identical `const Point(1, 2)` are `identical`.

**Use `final` for everything else.** A `var` that is never reassigned is a declaration whose intent the reader has to rediscover.

**`late` has three distinct uses.** (1) `late final x = expr;` for expensive lazy initialisation — legitimate and common. (2) `late` fields that cannot be initialised in the constructor — suspect; usually the design is wrong. (3) `late` as a lint silencer — a defect. See `null-safety.md`.

`const` also propagates through context: inside a `const` context you can omit `const` on nested literals.

```dart
const config = <String, Object>{
  'retries': 3,
  'hosts': ['a', 'b'],                  // implicitly const
};
```

## Constructors

Dart has five forms. Each exists for a reason; picking the wrong one is a common transplant defect.

**Default / generative constructor with initialising formals.** `this.x` assigns the parameter directly to the field — the idiomatic form, and the only form that is compatible with `const`.

```dart
class Point {
  final double x, y;
  const Point(this.x, this.y);
}
```

**Named constructors.** Dart has no overloading. Multiple construction paths are named constructors.

```dart
class Result {
  final int code;
  final String? message;
  Result.ok(this.code, this.message);
  Result.serverError(String message) : code = 500, message = message;
}
```

**Factory constructors.** Do not always create a new instance. Used for caching, parsing from another type, and returning a subtype. A factory constructor cannot access `this`.

```dart
class Complex {
  final double re, im;
  const Complex(this.re, this.im);
  factory Complex.fromString(String raw) {
    final parts = raw.split('+');
    return Complex(double.parse(parts[0]), double.parse(parts[1]));
  }
}
```

**Redirecting constructors.** Delegate to another constructor of the same class with `:` `this(...)`. The body must be exactly that redirect — no initialiser list, no body.

```dart
class Vec {
  final double x, y, z;
  const Vec(this.x, this.y, this.z);
  const Vec.axisX(double v) : this(v, 0, 0);
}
```

**Const constructors.** Every field must be `final`, the initialiser list must be a constant expression, and the class must not have a mutable base state. `const` instances are canonicalised and fully immutable.

```dart
@immutable
final class Color2 {
  final int argb;
  const Color2(this.argb);
  static const black = Color2(0xFF000000);
}
```

**Initialiser lists.** Run before the body and before any `super` constructor, with `assert` available.

```dart
class User {
  final String id;
  final int age;
  User({required this.id, required int age})
      : assert(age >= 0 && age <= 150),
        age = age;
}
```

## Getters, setters, and operator overloading

A getter exposes computed state with field syntax; a setter writes it. Both are declared as member signatures with no parameter list for a getter.

```dart
class Temperature {
  double _celsius;
  Temperature(this._celsius);
  double get fahrenheit => _celsius * 9 / 5 + 32;
  set fahrenheit(double f) => _celsius = (f - 32) * 5 / 9;
}
```

Operator overloading is real and uses `operator`:

```dart
class Vec {
  final double x, y;
  const Vec(this.x, this.y);
  Vec operator +(Vec o) => Vec(x + o.x, y + o.y);
  Vec operator *(double s) => Vec(x * s, y * s);
  Vec operator -() => Vec(-x, -y);
  @override
  bool operator ==(Object o) => o is Vec && o.x == x && o.y == y;
  @override
  int get hashCode => Object.hash(x, y);
}
```

`operator ==` and `hashCode` are overridden together or neither. Breaking that contract breaks `Set` and `Map` with no error message anywhere. Note that `operator ==` over an `Object` parameter needs a type test — Dart does not narrow the parameter for you.

## Extension methods

Attach API to a type you do not own, without subclassing, wrapping, or converting. Zero runtime cost; resolved statically.

```dart
extension StringCasing on String {
  String get titleCase =>
      split(' ').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
  bool get isBlank => trim().isEmpty;
}

final name = 'ada lovelace'.titleCase;     // 'Ada Lovelace'
```

Extensions can declare members other than methods, can be generic, and can be `on` a type parameter. They are **statically resolved**: an extension in scope is used, one not imported is not. If two matching extensions are in scope, the call is ambiguous and the analyzer reports it. Do not use extensions to work around a missing member of your own class — add the member.

## Mixins

A `mixin` adds behaviour without inheritance. `with` applies it; `on` restricts which classes may apply it.

```dart
mixin Logger {
  void log(String msg) => print('[${runtimeType}] $msg');
}

mixin Retry on HttpClient {
  Future<T> withRetry<T>(Future<T> Function() body) async { ... }
}

class ApiClient extends HttpClient with Logger, Retry {}
```

Mixins are linearised (`with A, B` means B's members win over A's). They are not stateless — a mixin can hold fields, which is how `State<T>` works in Flutter. Every mixin is a permanent maintenance cost and should have at least two real users (ENGINEERING-PHILOSOPHY §2.6). See `object-oriented-design.md`.

## `typedef` and function types

```dart
typedef Reducer<T> = T Function(T state, Object action);
typedef JsonMap = Map<String, Object?>;

Reducer<int> inc = (state, action) => state + 1;
```

Dart's function-type syntax is right-associative: `int f(int g())` declares `f` as a function taking a function. Write `int Function(int) f` for clarity unless the alternative is genuinely shorter.

## Cascade notation

`..` invokes a member on the receiver and continues the expression in that scope. It replaces four statements with one expression, and it is the idiomatic way to configure a builder.

```dart
final buffer = StringBuffer()
  ..write('a')
  ..write('b')
  ..writeln('c');
```

Use cascades on construction and builder configuration. Do not use them inside a `return` where a `const` or a named constructor expresses the intent more directly.

## Collection literals and their elements

Dart's collection literals are typed, and they accept *control-flow elements* inline.

```dart
final positive = [for (final n in numbers) if (n > 0) n * n];        // collection for + if
final map = {for (final u in users) u.id: u.name};
final joined = <int>{...a, ...b};                                     // spread
final config = <String, String>{
  'host': host,
  ...defaults,                                                         // spread with default
  if (isDebug) 'debug': 'true',                                       // collection if
};
final grid = [for (var i = 0; i < 3; i++) <int>[for (var j = 0; j < 3; j++) i * 3 + j]];
```

A spread on a nullable iterable uses the null-aware `...?`.

## String interpolation and raw strings

```dart
final msg = 'Total: ${total.toStringAsFixed(2)} USD';
final path = r'C:\windows\system32';            // raw string, no escapes
final multi = '''
  line one
  line two
''';
```

Interpolation only accepts expressions, not statements. Prefer a `toString()` override on the domain type over `${'$x'}` formatting in call sites.

## `void` vs `Null` vs `Never`

| Type | Meaning | Use |
|---|---|---|
| `void` | A return type that is meant to be ignored. Callers cannot use the value. | Side-effecting functions — but note `Future<void>` is the correct async signature, not `Future<dynamic>`. |
| `Null` | The type of the value `null`. | Almost never written explicitly. A function typed `Null` that always throws is a smell. |
| `Never` | A type with **no values at all**. The bottom type. | Functions that never return: infinite loops, unconditional throws. A function returning `Never` makes the compiler treat following code as unreachable. |

```dart
Never fail(String message) => throw StateError(message);

int parseOrZero(String raw) {
  final n = int.tryParse(raw);
  if (n == null) fail('not an int: $raw');     // the compiler now knows `n` is non-null below
  return n * 2;                                  // no `!` required
}
```

`Never` on a return position is the correct way to model "this branch is impossible" without a cast.

## Version-dependent syntax

Records, patterns, switch expressions, class modifiers (`sealed`, `base`, `interface`, `final class`), and object patterns are Dart 3.0 features. `Isolate.run` requires Dart 2.19+. If the project's SDK constraint in `pubspec.yaml` is below those, the syntax does not compile. Check the constraint before using it (PROBLEM-SOLVING §5).

## Failure modes

- **Using `var` where `final` is correct.** The reader cannot tell "never reassigned" from "reassigned somewhere far away".
- **`late` on a field the constructor could have initialised.** A construction-time error becomes a `LateInitializationError` at an arbitrary call site, plus a per-read check.
- **A utility class of static methods.** No instance, no interface, no polymorphism — and Dart's top-level functions do the job.
- **A `const` constructor whose class has a non-final field.** Does not compile; the fix is `final`, not removing `const`.
- **Cascades inside `return`** where a const constructor or a named construction reads better.
- **Overriding `==` without `hashCode`.** Sets and Maps silently misbehave.
- **Reaching for an extension when a member of your own class is correct.** Extensions are statically resolved and invisible when out of scope, which makes them a surprising place to put an API.
- **A `typedef` used to alias a class.** `typedef` is for function types; a class alias is a different declaration.
- **Assuming `dart:mirrors` availability.** It is unavailable in Flutter and AOT builds; anything relying on it breaks release.
- **Writing `Null` as a return type to mean "returns nothing".** That is `void`.