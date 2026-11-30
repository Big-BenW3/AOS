# Dart Engineering — Core

The entry point for Dart work in this repository. Read this before writing Dart; then read the specific reference for the subsystem you are touching.

## What this skill covers

Dart as a language for building real, long-lived applications: sound null safety, a sound static type system, first-class asynchrony on a single event loop, message-passing isolates, collections and immutability, and class-based object-oriented design used deliberately.

What it does not cover: Flutter's widget layer, tree diffing, and rendering (`skills/mobile-development/references/flutter.md`), or mobile architecture (`skills/mobile-development/references/core.md`). This skill is the layer under those, and it is where most "Flutter bugs" and most "Flutter performance problems" are actually decided.

## When to load it

- Any `.dart` file, `pubspec.yaml`, or `analysis_options.yaml` is in scope.
- Null-safety errors, promotions, or `late` semantics need resolving.
- Async code — `Future`, `Stream`, `Isolate`, `Zone` — is being written or reviewed.
- A class hierarchy, mixin, extension, or package layout is being designed.
- Dart code reads like it was written in TypeScript, Java, or Kotlin and then transliterated. This is the most common and most expensive defect this skill exists to catch.

## The Dart design-philosophy map

Dart makes a small number of decisions that everything else follows from. Understand these and the language stops surprising you.

**1. Sound null safety — the type is the guarantee.** Dart 3's null safety is *sound*: if the static type says non-null, it is non-null, always, at runtime, with no exceptions and no "trust me" escape in the language. This is the single most consequential decision in the language. It means a nullable type is a compiler-enforced contract that every consumer must discharge. It also means that every `!` in the codebase is an explicit lie the agent has told the compiler, and each one has to be worth it.

**2. One language for the client.** The same language, type system, and package ecosystem serves a Flutter app's UI layer, its domain logic, its tests, and its command-line tooling. There is no boundary at which "this is the scripting half" — so there is no excuse for the domain logic to be untyped, loosely coupled to the UI, or untested.

**3. Explicit intent, verified early.** `final` and `const` state the mutability contract. `const` goes further: a `const` constructor is a compile-time canonicalised value with no runtime allocation. `dart analyze` is a static checker that is meant to be clean, not tolerated. The language's bias is toward mistakes surfacing at compile time rather than at 3am.

**4. One event loop, not a thread pool.** Dart runs on isolates, and isolates share nothing. Concurrency is message passing. Asynchrony is a single event loop with an event queue and a microtask queue. This is why `await` in a hot loop hurts, why blocking work must leave the main isolate, and why "synchronized blocks" is a concept that does not translate.

**5. A real class-based object language, with modern additions.** Dart is class-based OO — interfaces are implicit, mixins are first-class, extension methods are ad-hoc API, and records/patterns/sealed classes add algebraic modelling on top. It is not a "JS with types" and it is not "Java for the web". It has a definite idiom, and the idiom is usually shorter than either alternative.

## How it relates to the rest of the repository

| Document | Relationship |
|---|---|
| `skills/mobile-development/references/flutter.md` | Flutter builds on Dart. Widget composition, `State` lifecycle, keys, and the render tree live there. This skill explains the language features Flutter's own APIs are built from — `const` constructors, sealed state hierarchies, streams feeding `StreamBuilder`. |
| `skills/mobile-development/references/mobile-performance.md` | Frame budgets and profiling. This skill supplies the language-level techniques (isolates, const, immutable rebuilds) that document spends. |
| `skills/frontend/references/state-management.md` | State-management models. The Flutter side must not reinvent what that document already settles — and it must not import React's model wholesale either, because Dart's language tools and widget tree differ. |
| `skills/frontend/references/typescript.md` | TypeScript, by contrast. Read it to see which habits are language-specific and which are general. Do not assume a TypeScript rule transfers. |
| `RULEBOOK/CODE-QUALITY.md` | §3 (type safety) is enforced here in Dart terms: no unjustified `as`/`!`, honest return types, exhaustiveness. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.6, §3 — abstraction must earn its keep. This skill repeats it; it does not relax it. |
| `RULEBOOK/SECURITY.md` | §3, §4, §7, §8 — the security floor. A Dart skill may never weaken it. |
| `RULEBOOK/PROBLEM-SOLVING.md` | §3 source hierarchy, §5 facts-versus-assumptions. Verify every API claim against the version in use. |

## Where transplants go wrong — Dart vs TypeScript and Java

This is the section that earns its keep. Each row is a pattern that is *good* practice in the source language and a defect in Dart.

| # | Transplanted pattern | Source | Why it fails in Dart | Do instead |
|---|---|---|---|---|
| 1 | Access specifiers and package-private by convention | Java | Dart has no `public`/`private` keyword. Privacy is a leading underscore, and its scope is the **library**, not the class. A `_field` is visible to every class in the same file. | Prefix implementation members `_`. Use `part`/`part of` and `lib/src` to control the real boundary. |
| 2 | Everything public, with getters and setters | Java/C# | Dart's default *is* public. A public mutable field is an implicit contract with every caller. | `final` fields. A transition is a method returning a new value. |
| 3 | Interface + single `Impl` class | Java/Spring | One implementation is not an abstraction, it is a name. ENGINEERING-PHILOSOPHY §2.6. | Use the concrete class. Introduce the interface at the second real implementation. |
| 4 | `interface`/`abstract` used interchangeably | Java | In Dart, `abstract class` declares an implicit interface *and* a base implementation; `mixin` adds behaviour with no inheritance; `interface class` (Dart 3) restricts `implements` to its library. | Decide which of the three you want: base implementation, behaviour reuse, or a stable contract. |
| 5 | `any` / `unknown` as the escape hatch | TypeScript | `dynamic` compiles to *no* static checking. It is worse than TS `any` because Dart's sound null safety means a mistake propagates unchecked into runtime. | `Object?` for "anything, safely", narrowed with `is`. `dynamic` only at a boundary you immediately validate. |
| 6 | Optional parameters everywhere, nullable fields as state | TS/Java | Produces objects in illegal states, then `!` patches the symptom. | `required` named parameters, `final` fields, and a const constructor. Absence is a sealed case, not a nullable field. |
| 7 | `Promise.all` habit, then `await` in a loop anyway | TypeScript | Same logical error, but Dart's single event loop makes it a frame drop rather than a latency blip. | `Future.wait` for real concurrency; sequential only when order matters. |
| 8 | `Promise.then` chains for sequencing | TypeScript | `then` chains lose stack traces and read as sideways control flow. `async`/`await` preserves the stack. | `async`/`await` everywhere. Reserve `then` for `Future.wait` shapes. |
| 9 | Coroutine language: an `async` function does not start until awaited | Python asyncio | `Future`s are **eager**. Calling an `async` function starts executing it immediately, synchronously, up to the first `await`. | Use `Future.sync`/`Future.microtask` or a `late`/factory when you want deferred start, and be deliberate about it. |
| 10 | Locks, `synchronized`, atomics around shared state | Java | Isolates share **no memory**. There is nothing to lock, and a "shared" value would have to be copied across a port. | Message passing via `SendPort`/`ReceivePort`, or `Isolate.run` for one-shot computation. |
| 11 | Reflection at runtime | Java | `dart:mirrors` is unavailable in Flutter and in AOT/native compilation. "Just reflect" silently breaks the release build. | Explicit code generation (`build_runner`, `json_serializable`), or hand-written serialisation. |
| 12 | Static utility classes full of `static` methods | Java | Dart has no `static` class as a namespace. Top-level functions are the idiomatic namespace. | Top-level functions in a well-named file. A class with only static members is a namespace pretending to be a type. |
| 13 | Extending every type to add a method | TS/Java | Inheritance in Dart is not the default answer; a wrapper or subclass of `String` is a permanent cost. | `extension` methods — no inheritance, no allocation, no conversion. |
| 14 | Overriding `==` and `hashCode` inconsistently | Java/TS | `hashCode` changes silently break `Set`/`Map` correctness with no error anywhere. | Override both or neither. Better: `const` value objects with `Object.hash`. |
| 15 | `try/catch (e)` around everything | TS | A Dart `Error` (`CastError`, `StateError`, `RangeError`) is a programming defect, not an exception to recover from. | Catch typed exceptions; let `Error`s crash loudly. Empty and catch-all `catch` blocks are defects (CODE-QUALITY §4.2). |
| 16 | Assuming `await` always yields to the event loop | TypeScript | An `await` on an already-completed future resumes via a microtask — it does *not* necessarily let pending UI events run first. | Microtasks drain before the next event. Use `Future.delayed(Duration.zero)` only when you genuinely want to yield to the event queue, and understand why. |

The rule underneath all sixteen: **Dart is not "TypeScript with classes" and it is not "Java for Flutter".** When a pattern needs a comment explaining why Dart does it differently, the pattern is wrong. When the language has a feature for the job, use that feature.

### The transplant in code

The same small requirement — load an order, render its state, hash a payload — written twice. The first is correct TypeScript transliterated into Dart syntax. The second is Dart. Every difference is one of the sixteen rows above, with a compiler consequence attached.

```dart
// BAD: TypeScript's shape, in Dart syntax.
class OrderService {
  OrderService(this.api);

  final Api api;

  // `dynamic` because the author did not decide the type (row 5).
  Future<dynamic> fetch(String id) async {
    final body = await api.get('/orders/$id');
    final order = body['order'];            // unchecked map access
    return Order(
      id: order['id'] as String,            // `as` is a runtime crash on a line static checking should cover
      status: order['status'] as String,    // stringly-typed state (row 6)
      paidAt: order['paidAt'],              // present or absent, nobody knows
    );
  }

  // Absence is a nullable boolean pair, so illegal states exist (row 6).
  bool render(Order order) => order.paid == true && order.shipped != null;

  // Synchronous CPU work under `async` on the UI isolate (row 7 has a frame-budget twin).
  Future<String> fingerprint(Order order) async =>
      sha256Slow(utf8.encode(jsonEncode(order)));
}

// GOOD: the same three requirements, in Dart's shape.
sealed class Order {}

final class Pending extends Order {
  const Pending(this.id);
  final String id;
}

final class Paid extends Order {
  const Paid({required this.id, required this.receipt});
  final String id;
  final Receipt receipt;
}

final class Shipped extends Order {
  const Shipped({required this.id, required this.tracking});
  final String id;
  final Tracking tracking;
}

// A top-level function: Dart has no static class as a namespace (row 12).
Future<Order> loadOrder(Api api, String id) async {
  final raw = await api.get('/orders/$id');
  return OrderCodec.decode(raw);            // one validated boundary, then trusted (row 5's fix)
}

// Exhaustive by construction; adding a fourth state breaks the build here.
String describe(Order order) => switch (order) {
  Pending(:final id) => 'Order $id is awaiting payment',
  Paid(:final receipt) => 'Paid ${receipt.total} at ${receipt.at}',
  Shipped(:final tracking) => 'Shipped — ${tracking.carrier}',
};

// Off the UI isolate, because the cost is real and the loop is single-threaded.
Future<String> fingerprint(Order order) =>
    Isolate.run(() => sha256Slow(utf8.encode(jsonEncode(order))));
```

What changed, and what bought it: `dynamic` became a validated codec; `as` casts became narrowing; nullable booleans became a sealed hierarchy the compiler checks; the utility class became a function; the CPU work left the UI isolate. Nothing was added. Things were removed.

## Reference documents

| File | Contents |
|---|---|
| `language-fundamentals.md` | Object model, `final`/`const`/`late`, constructors, operators, extensions, mixins, cascades, collection elements |
| `null-safety.md` | Sound null safety, promotion, `!` and `late` cost, null-safe domain modelling, migration |
| `type-system.md` | `dynamic`/`Object`/`void`, generics, `FutureOr`, records, patterns, sealed classes, promotion |
| `collections-and-immutability.md` | List/Set/Map, `const`, unmodifiable views, shallow vs deep immutability |
| `async-programming.md` | Event loop, futures, `Future.wait`/`timeout`, `Completer`, zones |
| `streams-and-isolates.md` | Subscription kinds, controllers, backpressure, `async*`, isolate message passing |
| `object-oriented-design.md` | Composition, mixin cost, implicit interfaces, package layout |
| `anti-patterns.md` | The transplant and soundness failures, with code |

## Primary sources

| Source | URL |
|---|---|
| Dart Language Tour | https://dart.dev/language |
| Effective Dart | https://dart.dev/effective-dart |
| Dart API Reference | https://api.dart.dev/ |
| Dart Packages | https://dart.dev/tools/pub/packages |

Verify the Dart language version the project pins before relying on any feature claim. Class modifiers (`sealed`, `base`, `interface`, `final class`), records, patterns, and `Isolate.run` are all version-gated (PROBLEM-SOLVING §5).

## Failure modes

- **Writing Dart in TypeScript's dialect.** Optional everything, `dynamic` at boundaries, class-per-file with one export, dynamic dispatch where a top-level function is correct.
- **`!` as punctuation.** The compiler was right; the agent was in a hurry. Every `!` without an invariant comment is a latent crash.
- **`late` as a lint silencer.** Converts a construction error into a `LateInitializationError` at an arbitrary later point, and adds a runtime check to every read.
- **`dynamic` as an `any`.** Removes static checking entirely — Dart's soundness means nothing catches the mistake downstream.
- **Blocking the UI isolate.** A 50 ms synchronous JSON decode drops frames and the symptom appears nowhere near the cause.
- **Leaking `StreamController`s** and never cancelling subscriptions. Common, invisible, and the standard Flutter memory leak.
- **Over-abstracting.** A `mixin` with one user, an abstract interface with one implementation, a base class that exists "for structure".
- **Ignoring the analyser.** Lints are the cheapest defect detector available. Suppressing one without a reason is a decision, not a shortcut.