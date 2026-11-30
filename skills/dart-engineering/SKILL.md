---
name: dart-engineering
description: Dart language engineering for real systems — sound null safety, the type system, async programming, streams and isolates, collections and immutability, and idiomatic object design. Load when writing, reviewing, or refactoring Dart code, Flutter application logic, or Dart packages.
---
# Dart Engineering

## 1. Skill identity and objective

This skill makes an agent write Dart the way Dart is designed to be written, not the way TypeScript or Java is written. It covers the language itself: null safety, the type system, futures and streams, isolates, collections and immutability, and object-oriented design.

Flutter's widget layer is not in this skill — that is `skills/mobile-development/references/flutter.md`. But the boundary is deliberately porous: a Flutter defect is frequently a Dart defect wearing a widget's clothes.

The objective: **every construct in the file is the one Dart intends for that job.** Sound null safety is a compiler guarantee, and the agent's job is to stop defeating it with `!`. Asynchrony is a single event loop, not a thread pool, and the agent's job is to stop blocking it.

Nothing here overrides `RULEBOOK/CORE.md`, `RULEBOOK/CODE-QUALITY.md`, or `RULEBOOK/SECURITY.md`.

## 2. Activation conditions

Load when the work involves any of:

- Dart source files, `pubspec.yaml`, `analysis_options.yaml`, or a Flutter/Dart package.
- Null-safety errors, soundness violations, or a migration from pre-null-safety Dart.
- Futures, `async`/`await`, `Stream`s, `Isolate`s, `Completer`s, or `Zone`s.
- Dart class hierarchies: mixins, sealed classes, extensions, interfaces, generics.
- A reviewer or author pattern imported from TypeScript or Java that reads wrong in Dart.
- `dart analyze`, `dart test`, or `dart format` output the agent must interpret.

Do not load it for Flutter widget composition or rendering performance — see §13.

## 3. Engineering principles

1. **Idiomatic Dart over transplanted patterns.** Where Dart differs from TypeScript or Java, use Dart's answer. See §6.1.
2. **Let the type system carry the contract.** Sound null safety, sealed classes, and exhaustive `switch` are compile-time proof. Prefer the compiler catching a state over a test catching it.
3. **Never defeat the soundness system.** Each `!` and `as` is a claim the compiler cannot check; each needs a stated invariant or it is a defect (CODE-QUALITY §3).
4. **Make illegal states unrepresentable.** Model state as a sealed hierarchy with an exhaustive `switch`, not as four nullable booleans admitting thirty-two states.
5. **Immutability is cheap — use it.** `final` and `const` are the default. A mutable public field is a decision needing a reason.
6. **Never block the UI isolate.** Synchronous work over a frame budget belongs in `Isolate.run`. This is both a performance and a correctness rule.
7. **Async errors are errors.** An unawaited future that throws is a lost exception. `unawaited()` it deliberately or handle it.
8. **Every structure earns its keep** (ENGINEERING-PHILOSOPHY §2.6). A mixin with one user and an abstract class with one implementation are over-engineering in Dart exactly as elsewhere.

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Null safety | No `!` outside a stated invariant. Prefer `??`, `?.`, and early returns. `late` only for genuinely lazy initialisation. |
| Typing | No `dynamic` on a non-boundary type. `Object?` for "anything, safely"; `dynamic` only at a boundary you immediately narrow. |
| Exhaustiveness | `switch` over a sealed type is a compile error when a subtype is added — never replace it with `if/else`. |
| Collections | Correct type for the access pattern: `Set` for membership, `Map` for lookup, `List` for ordered sequence. `const` where possible. |
| Async | Always handle or `unawaited` a `Future`. Never run blocking work in `async` on a UI isolate. |
| Streams | Cancel every subscription. Close every controller you own. Respect backpressure. |
| Isolates | `Isolate.run` for CPU-bound work over a frame budget. Never assume shared memory. |
| Errors | Typed exceptions; never swallow. `Error` types signal programming defects and are not caught. |
| Organisation | `lib/src/` for implementation, `lib/<lib>.dart` as the deliberate export surface. |
| Lints | `dart analyze` clean. Suppression requires a comment stating why. |

## 5. Decision-making guidance

| Situation | Decision | Why |
|---|---|---|
| A value can be absent | Model as a nullable type and branch, not as a sentinel like `-1` or `""` | The compiler proves every consumer handles it. A sentinel enforces nothing. |
| Shared shape across classes | `sealed class` for a closed state set; `abstract class` if open; mixin only for real behaviour reuse | Sealed gives exhaustive `switch`; abstract keeps extension open; a mixin is not an interface. |
| Repeated behaviour with two real users | Mixin or extension only at the second use site | ENGINEERING-PHILOSOPHY §2.6. One use site is indirection. |
| CPU-bound work of unknown size | `Isolate.run` | The event loop is single-threaded; 40 ms drops frames. |
| Data crossing a boundary | Validate and convert to a domain type at the boundary, once | SECURITY §4. Then treat it as trusted in shape inside. |
| State model with four booleans | Replace with a sealed hierarchy of legal states | Four booleans admit sixteen combinations; eleven are nonsense. |
| API needed on a foreign type | Extension method | No inheritance, no wrapper class, no unsafe cast. |
| Purity vs. practicality | Take the pure one when the cost is a `final` field | Mutable public state is the costliest defect to find later. |

## 6. Native language/framework capabilities

Use the language feature before reaching for a package or a pattern from another ecosystem.

**Sound null safety.** Non-nullable by default. `?`, `!`, `??`, `??=`, `?.` are the whole toolset. Flow analysis promotes locals through `is` and `!= null` checks automatically — an explicit cast is almost never needed.

**Records and patterns (Dart 3).** Lightweight tuples, named returns, destructuring: `final (lat, lon) = parsePoint(raw);`

**Sealed classes and exhaustive switch.** Closed hierarchies, compile-checked exhaustive `switch` expressions.

**Factory, redirecting, and const constructors, initialising formals.** `class Point { final double x; const Point(this.x); }` compiles a canonicalised constant with no runtime allocation.

**Extension methods and mixins.** `mixin`/`on` for constrained behaviour reuse; `extension` for adding API to types you do not own.

**`FutureOr<T>`.** Used by Dart's own core APIs; rarely a good return type of your own.

**`Isolate.run`, `ReceivePort`/`SendPort`.** Isolates pass messages, not memory. Flutter's `compute()` is a thin convenience over the same mechanism.

**The event loop.** One queue for events, one for microtasks; microtasks drain between events. `scheduleMicrotask` exists; abusing it is a defect.

### 6.1 Where transplants go wrong

| Transplanted habit | Why it fails in Dart | Do instead |
|---|---|---|
| Classes with everything `public` (Java) | Dart has no `public` keyword; every field is public unless prefixed `_`. Underscore = library-private. | Prefix implementation members `_`. Export only the intended surface. |
| `optional` fields + setters as the default state model | Creates objects in illegal states, then null safety patches the symptom with `!`. | `final` fields, const constructor, `required` params. |
| `interface` + one `Impl` class (Java Spring) | One use site, indirection with no change axis. | Use the concrete type. Introduce the abstraction at the second call site. |
| `any`/`unknown` escape hatch (TS) | `dynamic` compiles to no static check at all. | `Object?` plus narrowing; `dynamic` only at a boundary. |
| `Promise.all` for everything, then `await` in a loop anyway | Same error in Dart, but the frame budget makes it visible. | `Future.wait` for genuine concurrency; `Isolate.run` for CPU-bound work. |
| A coroutine assumption: an `async` function does not start until awaited | Futures are **eager**; the body runs synchronously to the first `await`. | `Future.microtask` or a factory when you want deferred start. |
| `synchronized`/locks around shared mutable state | Isolates do not share memory. Locks are meaningless. | Message passing via `SendPort`. |
| Reflection at runtime | `dart:mirrors` is unavailable in Flutter and AOT builds. | Explicit code generation, or hand-written serialisation. |
| Static utility classes full of `static` methods | Dart has no static class as a namespace. | Top-level functions in a well-named file. |

**The rule:** read the Dart Language Tour and Effective Dart before writing, and prefer the construct the language provides over the one your previous language trained you to reach for. https://dart.dev/language · https://dart.dev/effective-dart · https://api.dart.dev/ · https://dart.dev/tools/pub/packages

## 7. Recommended implementation patterns

**Value types with const constructors.**

```dart
@immutable
final class Money {
  final int cents;
  final String currency;
  const Money(this.cents, this.currency);
  Money operator +(Money other) => Money(cents + other.cents, currency);
  @override
  bool operator ==(Object o) => o is Money && o.cents == cents && o.currency == currency;
  @override
  int get hashCode => Object.hash(cents, currency);
}
```

**State as a sealed hierarchy with an exhaustive switch.**

```dart
sealed class Load<T> {}
final class Loading<T> extends Load<T> {}
final class Ready<T> extends Load<T> { final T value; Ready(this.value); }
final class Failed<T> extends Load<T> { final Object error; Failed(this.error); }

Widget build<T>(Load<T> state) => switch (state) {
  Loading<T>() => const Spinner(),
  Ready<T>(value: final v) => Text('$v'),
  Failed<T>(error: final e) => Text('$e'),
};
```

Adding a fourth state is now a compile error, not a red screen in production.

**Concurrency with explicit error surfaces.**

```dart
Future<void> syncAll(List<Source> sources) async {
  final results = await Future.wait(
    sources.map((s) => _syncOne(s).then((r) => r, onError: (Object e, StackTrace st) {
      logger.warn('sync failed', error: e);
      return const SyncOutcome.failed();
    })),
  );
  _apply(results);
}
```

**Extension over inheritance for foreign types.**

```dart
extension IntDuration on int {
  Duration get ms => Duration(milliseconds: this);
  Duration get seconds => Duration(seconds: this);
}
```

## 8. Anti-patterns

```dart
// BAD: `!` as the default tool. A compiler-confirmed lie.
final name = user!.profile!.displayName!;

// GOOD: absence is part of the flow and the compiler proves the consumer handles it.
final displayName = user?.profile?.displayName ?? 'Anonymous';
```

```dart
// BAD: `dynamic` used as an `any` to avoid deciding the type.
void log(dynamic message) => print(message);

// GOOD: the boundary type is honest, and the one place needing flexibility is narrowed.
void log(Object? message) => print('$message');
```

```dart
// BAD: `late` used to silence the analyser. Construction now has two phases
// and a window in which the field exists but cannot be used.
class Repo {
  late Db _db;
  Repo() { _db = Db.connect(); }
}

// GOOD
class Repo {
  final Db _db;
  Repo(this._db);
}
```

```dart
// BAD: unawaited future whose exception disappears.
void refresh() { controller.load(); }

// GOOD: explicit, either awaited or named as fire-and-forget.
void refresh() {
  unawaited(controller.load().catchError((Object e) => logger.warn('load failed', error: e)));
}
```

```dart
// BAD: mutable public state on a value object.
class Cart { List<Item> items = []; }

// GOOD: state is final, transitions produce new values.
class Cart {
  final List<Item> items;
  const Cart(this.items);
  Cart add(Item item) => Cart([...items, item]);
}
```

## 9. Good and bad examples

```dart
// BAD: nullable booleans as a state machine.
class Checkout {
  bool? paid;
  bool? shipped;
  bool? failed;
}
// Sixteen combinations exist; only four are legal. Nothing prevents the other twelve.

// GOOD: the legal states are the only states.
sealed class Checkout {}
final class AwaitingCheckout extends Checkout {}
final class Paid extends Checkout { final Receipt receipt; Paid(this.receipt); }
final class Shipped extends Checkout { final Tracking tracking; Shipped(this.tracking); }
final class Failed extends Checkout { final String reason; Failed(this.reason); }
```

```dart
// BAD: blocking the event loop with synchronous work under `async`.
Future<String> digest(String data) async =>
    sha256Slow(utf8.encode(data));      // blocks the isolate for the whole computation

// GOOD: the computation moves off the UI isolate.
Future<String> digest(String data) async => Isolate.run(() => sha256Slow(utf8.encode(data)));
```

```dart
// BAD: a class where a function is correct.
class NameFormatter { String format(String raw) => raw.trim().toLowerCase(); }
final formatter = NameFormatter();

// GOOD: one top-level function, no ceremony.
String formatName(String raw) => raw.trim().toLowerCase();
```

## 10. Performance considerations

- **Frame budget.** Any single computation that exceeds a frame budget belongs in `Isolate.run`. Profile before optimising (PROBLEM-SOLVING §4).
- **`const` is not just style.** A `const` collection or widget is canonicalised at compile time and allocated zero times at runtime.
- **`Future.wait` vs sequential `await`.** Independent operations run concurrently; awaiting in a loop serialises them.
- **Do not over-isolate.** Isolate spawn and message serialisation have a real cost. Use them above a threshold you can name, not for every 200 µs task.
- **Streams are not lists.** A `Stream` with a slow consumer that is never paused is a memory leak waiting for a spike.
- **Measure in the framework's own terms.** Flutter performance is `mobile-performance.md`; do not micro-optimise Dart code that is not hot.

## 11. Security considerations

- **Never trust data from a boundary** — platform channels, JSON, plugin responses, storage. Validate and convert to a domain type once (SECURITY §4).
- **Never put a secret in a client.** A Flutter app is a public binary; keys live server-side (SECURITY §7).
- **Never use non-cryptographic randomness for a security value.** Dart's `Random()` is not a CSPRNG (SECURITY §8).
- **Never log secrets or PII.** `debugPrint` in a release build is a real information-disclosure path.
- **Frontend visibility is never authorization** (SECURITY §3.1). A disabled button is a UX affordance, not a control.
- **Validate at every boundary:** platform channel payloads, deep links, push payloads, deserialised storage. All are hostile input.

## 12. Testing expectations

- Use `package:test` (`test()`, `group()`, `expect()`) for Dart; `flutter_test` for widget work. `testWidgets` belongs in `flutter.md`.
- Test behaviour through public API, not private members. A test of a `_private` method tests the implementation, not the contract.
- Async tests: `expect(future, completion(...))` and `expectLater(stream, emitsInOrder([...]))`. Never `expect(() async => ...)` — it returns a `Future` and passes vacuously.
- Test the failure path for every `Future`: timeout, exception, and cancellation.
- Stream tests must cover the closed case and the error case, not only `emits`.
- Run `dart analyze` and `dart test`, and report the actual output (DELIVERY-STANDARDS §2.2).

## 13. Related skills

| Document | Relationship |
|---|---|
| `skills/dart-engineering/references/core.md` | The entry point and the Dart-vs-TypeScript/Java contrast table. Read first. |
| `skills/mobile-development/references/flutter.md` | Flutter's widget layer, tree, and rendering — the consumer of everything here. |
| `skills/mobile-development/references/mobile-performance.md` | Frame-budget and profiling work on the UI isolate. |
| `skills/frontend/references/state-management.md` | The state models the Flutter and React sides must not diverge on. |
| `RULEBOOK/CODE-QUALITY.md` | §3 type safety; the enforcement layer above this skill. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.6, §3 — the abstraction discipline this skill repeats, not overrides. |
| `RULEBOOK/SECURITY.md` | §3, §4, §7, §8 — the floor this skill must not contradict. |

## 14. Required reference documents

| Reference | What it provides | Read it when |
|---|---|---|
| `references/core.md` | Entry doc: coverage, design-philosophy map, relation to Flutter and TypeScript, the full transplant table | Before writing any Dart, and whenever code reads ported |
| `references/language-fundamentals.md` | Object model, `final`/`const`/`late`, every constructor form, operators, extensions, mixins, cascades, collection elements | Writing classes, constructors, or non-trivial expressions |
| `references/null-safety.md` | Sound null safety, flow analysis, why `!` is a lie, `late` cost, null-safe domain modelling, migration | Touching any nullable type, or reading any `!` in review |
| `references/type-system.md` | `dynamic` vs `Object` vs `void`, generics, `FutureOr`, records and patterns, sealed classes, promotion, `implements`/`extends`/`with`/`on` | Designing a public API, or debugging a type error |
| `references/collections-and-immutability.md` | List/Set/Map choice, `const`, unmodifiable views, deep vs shallow immutability, `freezed`-style data | Choosing a data structure or designing immutable state |
| `references/async-programming.md` | Event loop, futures, `Future.wait`/`timeout`, `Completer`, zones, blocking hazards | Writing or reviewing asynchronous code |
| `references/streams-and-isolates.md` | Subscription kinds, `StreamController`, `StreamBuilder`, backpressure, `async*`, isolate message passing | Any `Stream`, or any CPU-bound work |
| `references/object-oriented-design.md` | Composition, mixin cost, implicit interfaces, package layout | Structuring a package or class hierarchy |
| `references/anti-patterns.md` | The transplant and soundness failures, each with failing code and the fix | Reviewing code, or when a file smells |

## 15. Completion and quality criteria

A Dart change is complete when:

- [ ] `dart analyze` is clean, and every lint suppression carries a comment saying why.
- [ ] No `!`, `as`, or `late` exists without a stated invariant in an adjacent comment (CODE-QUALITY §3).
- [ ] No `dynamic` appears on a non-boundary signature.
- [ ] Every nullable field is either absent-by-design, or a legal domain state every consumer branches on.
- [ ] Every `Future` is awaited or explicitly `unawaited` with an error handler.
- [ ] Every stream subscription is cancelled and every owned `StreamController` is closed.
- [ ] No synchronous CPU-bound work runs on the UI isolate above a stated threshold.
- [ ] `dart test` output is real output, pasted, not paraphrased (DELIVERY-STANDARDS §2.2–2.3).
- [ ] The code survives a reviewer whose only language is Dart, not TypeScript.
- [ ] Every construct used was verified against https://api.dart.dev/ for the Dart version this project pins.