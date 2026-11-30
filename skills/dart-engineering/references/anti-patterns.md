# Dart Anti-Patterns

Each entry is a real, recurring defect, the reason it is a defect, and the correction. All of them are found in code that compiles, passes a smoke test, and fails on the second week.

## 1. `!` as punctuation

```dart
final name = user!.profile!.name!;
final id = map['id']!.toString()!;
```

Sound null safety means the compiler cannot be wrong here — only your claim. When the value is null, the failure is a `TypeError` on a line that has no relationship to the cause.

**Fix.** Establish the invariant and let flow analysis promote. Use `??` with a stated default when absence is legal.

```dart
final name = user?.profile?.name ?? 'Unnamed';
```

If `!` is genuinely correct, comment the invariant:

```dart
// The route table is built from a static config where every entry
// includes a handler — see RouteTable._defaults.
final handler = routes['home']!.handler;
```

## 2. `dynamic` as an `any`

```dart
void handle(dynamic payload) { print(payload.value); }    // no check anywhere
```

`dynamic` disables static checking. Unlike TypeScript's `any`, it sits inside a *sound* type system, so the mistake is not caught at any downstream call site either — it becomes a `NoSuchMethodError` in production.

**Fix.** `Object?` for "anything, safely"; narrow once at the boundary.

```dart
void handle(Object? payload) {
  final value = payload is Map<String, Object?> ? payload['value'] : null;
  print(value);
}
```

## 3. `late` to silence the analyser

```dart
class Repo {
  late Db _db;
  Repo(Config config) {
    _db = Db.connect(config);      // constructor now has two phases
  }
}
```

The field is now in an uninitialised window, every read carries a runtime check, and the failure is a `LateInitializationError` at a call site unrelated to the construction error.

**Fix.** `final` field, initialised in the initialiser list. If lazy is the real intent, `late final x = expr;` with a comment.

## 4. Discarding a future

```dart
void onRefresh() {
  controller.reload();                       // exception here is lost, silently
}
```

An unhandled async error vanishes. No log, no crash, no test can catch it.

**Fix.**

```dart
import 'dart:async';

void onRefresh() {
  unawaited(controller.reload().catchError((Object e) => logger.warn('reload failed', error: e)));
}
```

## 5. Blocking the UI isolate

```dart
Future<Report> build() async {
  final data = await _loadRaw();
  return _compileHeavy(data);      // 200 ms of synchronous work on the UI isolate
}

Future<int> crunch() async {
  sleep(const Duration(seconds: 1));      // dart:io sleep — freezes everything
  return 0;
}
```

No timers fire, no gestures are recognised, and the jank trace points at a Dart function the caller never suspects.

**Fix.** `Isolate.run` / `compute` for CPU-bound work; `await` for I/O.

## 6. Leaking stream subscriptions and controllers

```dart
class _FeedState extends State<Feed> {
  late final Stream<Event> _events;

  @override
  void initState() {
    super.initState();
    _events = _buildStream();          // builds a new stream, every time
    _events.listen(_onEvent);          // subscription never cancelled
  }
  // no dispose()
}
```

Three defects in one block: a stream built in `initState` with no owner, an uncancelled subscription, and no `dispose`.

**Fix.**

```dart
class _FeedState extends State<Feed> {
  StreamSubscription<Event>? _sub;
  @override
  void initState() {
    super.initState();
    _sub = widget.events.listen(_onEvent);
  }
  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
```

## 7. Rebuilding whole trees; `setState` misuse

Cross-reference `skills/frontend/references/state-management.md`. The Dart-level version:

```dart
// BAD: state held too high. A counter increment rebuilds the whole screen.
class _ScreenState extends State<Screen> {
  int _count = 0;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ExpensiveList(),                     // rebuilt on every count change
      CounterBadge(onTap: () => setState(() => _count++)),
    ],
  );
}

// GOOD: state lives with the widget that owns it
class CounterBadge extends StatefulWidget { ... }
```

Related defects: `setState` called from an `async` callback after `dispose` (add `if (mounted)` or use a `context`-guarded pattern), `BuildContext` used across an `await` without checking `mounted`, and mutable state stored in a `final` static (global mutable state shared across the whole isolate).

## 8. Mutable public state

```dart
class Cart {
  List<Item> items = [];          // every caller can corrupt it
}
```

**Fix.**

```dart
class Cart {
  final List<Item> items;
  const Cart(this.items);
  Cart add(Item item) => Cart([...items, item]);
}
```

## 9. Nullable booleans as a state machine

```dart
class Checkout {
  bool? paid;
  bool? shipped;
  bool? failed;
}
```

Sixteen combinations, four legal. Nothing enforces the other twelve, and every consumer writes `if (paid == true && shipped != true)`.

**Fix.** A sealed hierarchy. See `type-system.md`.

## 10. Over-abstracting with mixins

```dart
mixin Loggable { void log(String m) => print(m); }
class A with Loggable {}            // one user
class Base {                        // exists "for structure", one implementation
  void run() {}
}
class Impl extends Base {}
```

Indirection with no reuse. The mixin is invisible at the use site; the base class is an interface nobody implements.

**Fix.** Top-level functions, or a concrete class, until the second real user exists.

## 11. `dynamic`-based JSON as a domain type

```dart
Future<void> load() async {
  final json = jsonDecode(response.body) as Map<String, dynamic>;
  final name = json['name'] as String;        // throws on a single missing key
}
```

**Fix.** Generate or write a codec that validates and converts at the boundary, once. `jsonDecode` output is hostile input (SECURITY §4).

```dart
User userFromJson(Object? raw) {
  if (raw is! Map<String, Object?>) throw FormatException('expected object');
  final name = raw['name'];
  if (name is! String || name.isEmpty) throw FormatException('missing name');
  return User(id: UserId(raw['id'] as String), name: name);
}
```

## 12. Deep widget nesting

Cross-reference `skills/mobile-development/references/flutter.md`. The Dart-level rule: when a `build` method's returned tree cannot be read at a glance, the widgets are doing layout that belongs in named methods or extracted widgets — not in a single nested expression. `Container` wrapping every child, `Padding` wrapping every `Container`, and `Align` inside `Center` inside `Padding` are all "I did not read the parent's contract."

## 13. Ignoring lints

```yaml
# analysis_options.yaml — the fix, not the defect
analyzer:
  strong-mode:
    implicit-casts: false
    implicit-dynamic: false
linter:
  rules:
    - avoid_dynamic_calls
    - unawaited_futures
    - cancel_subscriptions
    - close_sinks
    - prefer_final_locals
    - discarded_futures
    - avoid_empty_else
    - no_logic_in_create_state
```

`dart analyze` clean is the floor. Suppression requires a comment stating why; `// ignore: xyz` with no reason is an unrecorded decision.

## 14. Coroutines-style semantics

```dart
final f = readCount();          // assumed to not run — it already did
await Future.delayed(Duration.zero);   // assumed to yield to the event queue in all cases
```

See `async-programming.md`. Futures are eager; microtasks drain before events.

## 15. `as` casts instead of `is` narrowing

```dart
final user = payload.users[0] as User;          // checked cast, still a throw
```

**Fix.** `is` narrowing, or a validated codec at the boundary. `as` is safer than TypeScript's erased assertion but it is still a runtime crash on a line that static checking should have prevented.

## Rules

- No `!`, `as`, or `late` without a stated invariant in an adjacent comment.
- No `dynamic` in a signature that is not a boundary immediately followed by narrowing.
- Every `Future` awaited or explicitly `unawaited` with an error path.
- Every subscription cancelled; every owned controller closed.
- No synchronous CPU-bound work on the UI isolate above a stated threshold.
- No mutable public state; value types are `const`-constructible.
- `dart analyze` and `dart test` clean, with real output reported (DELIVERY-STANDARDS §2.2).
- Anything stateful in a widget is owned by the widget that uses it.

## Failure modes

The review-grade list. Each entry is a defect you can name in a diff without reading the ticket.

- **`user!.profile!.displayName!`** — a chain of `!` because the analyser was inconvenient. See §1.
- **`void log(dynamic message)`** — `dynamic` used as an `any` to avoid deciding the type. See §2.
- **`late Db _db;` assigned in a constructor body** — construction now has two phases and a `LateInitializationError` window. See §3.
- **`controller.load()` with no `await`, no `unawaited`, no handler** — the exception is lost. See §4.
- **SHA-256 of a payload inside an `async` function on the UI isolate** — 50 ms of frozen frames. See §5.
- **A `StreamController` created and never closed; a subscription never cancelled** — the standard Flutter memory leak. See §6.
- **A `build` method that returns a nested expression nobody can read** — layout that belongs in named methods. See §7 and §12.
- **`class Cart { List<Item> items = []; }`** — a mutable public field on a value object. See §8.
- **`bool? paid; bool? shipped; bool? failed;`** — sixteen states, four legal. See §9.
- **A `mixin` with exactly one user** — indirection, not reuse. See §10.
- **A `List<dynamic>` from `jsonDecode` used as a domain type** — the boundary was never validated, and the cast is a runtime crash waiting. See §11.
- **`setState` called from a callback the widget no longer owns** — the state update lands after disposal.
- **A class that exists to hold one static method** — Dart has no static class as a namespace; use a top-level function.
- **`class Foo implements Bar {}` with a single implementation of `Bar`** — the interface arrives at the first call site instead of the second.
- **A `catch (e)` that swallows a `CastError`** — an `Error` is a programming defect, not an exception to recover from.
- **`// ignore: ...` with no reason comment** — a suppression is a decision, and an undocumented one is a defect.
- **`await Future.delayed(Duration.zero)` used as a general-purpose yield** — microtasks drain before events; this yields to the microtask queue only when the work is already complete.
- **An `as` cast on data that crossed a boundary** — narrowing with `is`, or a validated codec, is the correct tool. See §15.
- **`const` on a list of non-const elements** — does not compile; make the elements `const`, do not drop the `const`.
- **A mutable collection exposed as a public field** — every caller becomes a mutation site and the class holds no invariant.
- **`List.contains` inside a loop** — quadratic by accident; use a `Set`.