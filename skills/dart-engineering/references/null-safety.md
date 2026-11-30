# Null Safety

Dart's null safety is **sound**. That word is not decoration and it is not what TypeScript's `strictNullChecks` or Kotlin's nullable types are. Soundness means: if the static type of an expression is non-nullable, then it *cannot* be null at runtime — not "should not be", cannot, and the compiler proves it at every program point, including through `dynamic`, through generics, and through untyped JSON boundaries where an explicit opt-out is required.

This is the most valuable property Dart has. It is also the property that agents most often defeat, one `!` at a time, until the guarantee is fictional and the codebase is worse than one without null safety at all — because now everyone *believes* the types.

## The core model

Every type is non-nullable by default. Append `?` to make it nullable.

```dart
String name = 'Ada';            // non-nullable — always a String
String? maybe = null;           // nullable — String or null
int? count;                     // initialized to null
```

Non-nullable types are **top types** in the sense that `Object?` contains `Object`:

```dart
Object? anything = 'x';
Object mustBeNonNull = anything;      // compile error — needs a check
Object afterCheck;
if (anything != null) {
  afterCheck = anything;              // promoted to Object, sound and automatic
}
```

**Never introduce a nullable type as a convenience.** Every `?` you add is a branch every consumer must write. The correct question is not "can this be null?" but "is null a meaningful state in this domain, or a signal that the model is missing a case?" Usually the latter.

## The operators, precisely

| Operator | Meaning | Notes |
|---|---|---|
| `T?` | Nullable type | A union of `T` and `null`. |
| `?.` | Null-aware member access | `a?.b` is `null` if `a` is null, otherwise `a.b`. The result is `B?`. |
| `??` | Default | `a ?? b` — `a` if non-null, else `b`. Evaluated lazily. |
| `??=` | Null-aware assignment | `a ??= b` assigns only if `a` is currently null. |
| `!` | Null assertion | Casts to non-nullable; **throws at runtime if null.** |
| `...?` | Null-aware collection spread | Skips the spread if null. |

```dart
String? city;
final label = city ?? 'Unknown';        // 'Unknown' — no cast, no throw
label.length;                            // sound: label is String

final user = repository.find(id);
final email = user?.profile?.email;     // String? — three levels, one expression
email?.toLowerCase();                     // null-safe
```

**`??` is the tool that matters.** It converts an absent value into a real value with a stated default, and the result is non-nullable. An agent that reaches for `!` where `??` works has chosen a crash over a policy.

## Why `!` is a lie

`!` does not check, convert, or validate. It tells the compiler "I know something you don't", and the compiler believes you — soundness says the compiler must believe you, because that is what soundness means. If the value *is* null, the runtime throws `TypeError: Null check operator used on a null value` and callers get a crash with no context.

```dart
// A lie with no stated justification.
final name = user!.profile!.name!;

// Three unchecked claims. If any is null, the app dies on the line, in production,
// with a stack trace pointing here rather than at the actual cause.
```

`!` is legitimate in exactly two situations:

1. **A proven invariant the compiler cannot see**, stated in a comment. Example: a `Map` literal whose keys are known and which was just populated in the branch guarded above.
2. **A `String?` from an API whose documentation guarantees non-null but whose signature is nullable.** This is a library's defect, and the workaround deserves a comment including the library's guarantee.

```dart
// The route table is built from a static config and every entry
// includes `handler`. See `RouteTable._defaults`.
final handler = routes['home']!.handler;
```

Anything else — "the analyser complained", "it worked without it", "it is a field so it must be set" — is not a reason. The last one is the reason null safety exists.

**Never use `!` on a `late` field to defer a construction error.** `late x = ...;` plus `x!` is the same defect with extra steps.

## `late`: cost and legitimate use

`late` defers initialisation and installs a **runtime check on every read**. Before first assignment, reading throws `LateInitializationError: Field '_db' has not been initialized`.

```dart
class Server {
  late final Socket _socket = _connect();     // lazy, once — legitimate
  late int _requestCount;                     // assignable — suspicious
}
```

**Legitimate uses, in order of preference:**

1. `late final x = expression;` — a genuinely expensive computation that many call sites will not touch. The computation runs once, on first access.
2. `late` in a `State` class for a `GlobalKey` assigned in `initState` — the Flutter-specific, idiomatic case.
3. `late` to break a construction-cycle in a data model that genuinely cannot be built in one pass. In this case write down *why* the cycle exists and what the alternative cost is.

**Illegitimate uses:**

- `late field;` to silence "field not initialized" when the constructor could have initialised it. This converts a compile error into a runtime crash at an arbitrary later point.
- `late` combined with `!`. Redundant and wrong; `late` already throws on uninitialised.
- `late` to hold a value that could be `null`. If null is legal, declare the type nullable and branch on it — do not buy a throw with `late`.

**The cost is not just the throw.** A `late` instance field adds a per-access check that the compiler cannot elide across most cases, and it breaks reasoning about the object's construction: there is now a window between "constructed" and "usable" in which the object exists, passes type checks, and is wrong. Prefer a `final` field initialised in the initialiser list even when that means an extra constructor parameter — the extra parameter is cheaper than the failure window.

## Flow analysis and promotion

The analyser promotes a local variable's type automatically after a check. You do not write a cast.

```dart
String describe(Object? value) {
  if (value == null) return 'none';
  if (value is String) return value.toUpperCase();      // promoted to String
  if (value case final int n when n > 0) return 'positive $n';   // pattern promotion
  return 'unknown';
}
```

**What does not promote reliably:**

- **Fields.** Only `final` instance fields and `private final` fields are promoted (and only within the same library). Mutable fields cannot be promoted because the compiler cannot see the assignment happening in a callback. Fix: copy to a local.
- **Getters and method results.** Not promoted; the compiler cannot prove the second access equals the first. Fix: assign to a local variable once.
- **`this` itself.** Not promotable. Fix: extract to a local.

```dart
// BAD: re-evaluated, and the analyser will not promote `this._cache`
Object get firstOrEmpty {
  if (_cache.isNotEmpty) return _cache.first;      // fine, but read twice
}

// GOOD: one read, one promotion, no assumption
Object get firstOrEmpty {
  final cache = _cache;                       // local, stable
  return cache.isEmpty ? const [] : cache.first;
}
```

**Never fix a promotion warning with `!`.** If the analyser refused to promote, it is because it cannot prove the invariant. The correct response is to establish the invariant and promote it, usually by hoisting into a local `final`.

## Nullable vs optional

Dart has two distinct concepts that get conflated:

- **Nullability** — a type-level property: `String?` may be null.
- **Optional parameters** — a *signature*-level property: a parameter may be omitted, supplied or not.

They are orthogonal. A parameter can be optional and non-nullable (with a default), or required and nullable.

```dart
void connect(String host, {required String user, int port = 5432, String? sslPath});
```

`required` marks a named parameter as mandatory, which is the correct way to model "must be supplied". `int? port` with a default of `null` and then a `port!` downstream is the same defect in a different costume.

**Never use an optional parameter to model absence of a domain value.** A function that takes `User? user` and branches on null is expressing three behaviours in one function. Two functions, or a sealed parameter type.

## Null-safe design: keep nulls out of the domain model

The goal is not to handle null safely. It is to have fewer nulls.

| Anti-pattern | Null-safe design |
|---|---|
| `String? middleName` to represent "no middle name" | Absence is not a property of a name. Store the list of names you have. |
| `int? age` where age is legal for some entities only | `Age` as a nullable field is fine — but the *consumer* branches once, at a boundary, into `Minor`/`Adult` domain states. |
| `List<Item>? items` where empty is legal | `List<Item> items` and use `[]`. A null list means an uninitialised field. |
| `bool? enabled` | Three legal states means a three-state enum. `enum Status { on, off, unknown }`. |
| `Result? find(...)` returning null for "not found" | Return `Result?` from a datastore lookup — that is genuinely a lookup. But the *domain* should receive a `NotFound` case in a sealed result, not a null. |
| `String? errorMessage` | `Failure` type, or a sealed `Outcome` sealed class. |

The last row is the commonest and the most damaging. `errorMessage == null` as the success signal means the success path is typed as "an absent failure". Model success and failure as two states:

```dart
sealed class Outcome<T> {}
final class Ok<T> extends Outcome<T> { final T value; Ok(this.value); }
final class Err<T> extends Outcome<T> { final Failure failure; Err(this.failure); }
```

Now `Outcome` is never null and the failure case carries structured data instead of a nullable string.

## Migrating legacy pre-null-safety code

Migration is a mechanical, verifiable transformation, not a rewrite.

1. **Raise the SDK constraint** in `pubspec.yaml` to a null-safe version and run `dart pub get`. Everything now fails to compile — this is the intended starting state.
2. **Migrate dependencies first.** `dart pub outdated --mode=null-safety` shows what is not yet null-safe. Unmigrated dependencies are an unsound boundary; treat everything crossing that boundary as hostile input (SECURITY §4) and validate it in your code.
3. **Run the migration tool.** `dart migrate` performs an interactive, per-file, suggestion-based migration and records the applied nullability decisions so they are reviewable and reversible.
4. **Fix unsound boundaries manually.** `dynamic`, `dart:ffi`, and `package:js` interopt produce `dynamic`/`Null` — these are the places where soundness is opt-out. Every one needs validation code, not a `!`.
5. **Never add `!` to make the migration pass.** The migration's nullability hints are defaults, not truths. Review each one: if `dart migrate` inserted `!`, that is precisely the location where the model was ambiguous.
6. **Do not enable `no_nulls_in_smart_checks`-adjacent shortcuts as a halo.** Run `dart analyze` after each file and clean it.

A migration is a Level 3-class change only when it alters deployed behaviour; the mechanical migration itself is reversible per file. Record what could not be verified.

## Failure modes

- **`!` everywhere.** The compiler's guarantee converted into a rumour. Code review standard: every `!` has an adjacent comment or it is a defect.
- **`late` to silence the analyser.** Construction errors become arbitrary runtime crashes and every read costs a check.
- **Null-as-sentinel** (`''`, `-1`, `0`, `'unknown'`). A convention nothing enforces, and `null` and the sentinel both have to be handled.
- **Nullable fields that are never null.** Written `?` defensively, forcing every consumer to branch on an impossible case and permanently eroding trust in the type.
- **`dynamic` at a boundary plus `!` at the consumer.** Soundness disabled at the source, then lied about at the sink.
- **Re-casting instead of re-reading the promotion failure.** The fix for "cannot promote" is a `final` local, not `!`.
- **`??` chains longer than two.** Confirms the model is missing cases; the chain is a symptom.
- **Migrating by sprinkling `!` until it compiles.** Preserves the old bugs and hides them behind a compiler that now says nothing.
- **Assuming `late` fields are checked statically.** They are checked at runtime, on access, with an opaque `LateInitializationError`.