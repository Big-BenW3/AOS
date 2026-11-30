# Async Programming

Dart's asynchrony is a single-threaded event loop. There is no thread pool that runs your `await` continuation, no green threads, and no way for two Dart statements to execute at the same time within one isolate. This is the single fact that explains nearly every async bug in Dart, and it is the fact most often ignored by engineers transplanting patterns from other languages.

## The event loop

An isolate has exactly two queues:

1. **The event queue** — messages from outside: I/O completion, timers, pointer events, isolate messages, microtask-draining requests.
2. **The microtask queue** — `Future` continuations and `scheduleMicrotask` callbacks.

The loop takes one event, runs it, then drains the entire microtask queue before taking the next event. Microtasks therefore always run before timers and I/O — they are not fair-scheduled against events.

```
event 1 → microtask → microtask → (queue empty)
event 2 → microtask
event 3 → ...
```

Consequences that matter:

- **`await` does not necessarily yield to I/O.** If the future is already complete, the continuation runs as a microtask, so timers and events scheduled before it still wait.
- **`Future.delayed(Duration.zero)` yields to the *event* queue**, because a zero-duration timer is an event. That is the one case where you explicitly want it, and it should have a comment saying why.
- **An `await` in a loop does not block other code inside the same isolate** — other code in that isolate runs on the next event turn. It does block the *continuation*, which is what serialises your work.

## `Future` is eager

An `async` function begins executing **immediately, synchronously**, when it is called — up to and including the first `await`. This is the opposite of Python's coroutines, which do not run at all until awaited.

```dart
Future<int> readCount() async {
  print('A: called');          // runs at call time, before any await
  final raw = await _load();
  print('C: after await');     // runs later, as a continuation
  return int.parse(raw);
}

final f = readCount();         // 'A: called' prints NOW, not later
print('B: after call');        // prints second
await f;
```

To defer start, return a lazy wrapper — a `Future` you construct manually, or `Future.microtask`/`Future.sync` for immediate-on-next-turn execution:

```dart
Future<int> readCount() => Future.microtask(() async { ... });
```

**The defect this causes:** a function that performs work as a side effect of being referenced. If `readCount()` writes to a cache or increments a metric, simply constructing the value triggers it. Model side effects as functions, not as eager futures you built for later.

## `async`/`await`

```dart
Future<User> loadUser(UserId id) async {
  final raw = await _db.find(id);
  if (raw == null) throw NotFoundError(id);
  return User.from(raw);        // synchronous work after the await
}
```

Rules:

- **`async` functions must return `Future<T>`**, and the async body's value is wrapped. Never write `Future<T> f() { return someAsync(); }` without `async` if the body contains `await` — that is a compile error, and the fix is the `async` keyword, not a cast.
- **`Future<void>` is the correct signature for an async side-effecting function.** Not `Future<dynamic>`, not `void`.
- **Never `await` inside a `catch` without reason.** An `await` in a catch block serialises error handling into the hot path and can swallow the original exception if the awaited work throws.
- **Return early rather than nesting.**

## Handling errors in async

Errors propagate through futures. Two options, and the choice matters:

```dart
// 1. Explicit and clear — one try, per await, with context added
Future<Report> build() async {
  try {
    final data = await _fetch();
    return _render(data);
  } on TimeoutException catch (e, st) {
    throw ReportFailedError('fetch timed out', cause: e, stackTrace: st);
  }
}

// 2. Per-operation recovery with then/onError — only when each future
//    needs independent recovery
Future<void> syncAll() async {
  final results = await Future.wait(
    sources.map((s) => _syncOne(s).catchError((Object e) => SyncOutcome.failed(e))),
  );
}
```

**Never swallow.** An empty `catch` is a defect (CODE-QUALITY §4.2). Handle the error, or rethrow with context.

**Zones.** `runZonedGuarded` captures uncaught async errors from all futures spawned in the zone, including ones nobody awaited:

```dart
runZonedGuarded(() async {
  await startApp();
}, (Object error, StackTrace stack) {
  logger.fatal('uncaught', error: error, stackTrace: stack);
});
```

Zones are also a way to override `print`, timers, and the async error handler. They are powerful and their interaction with `await` is subtle — use `runZonedGuarded` as a global error net, which is what Flutter's `FlutterError.onError` plus `runZonedGuarded` scaffolding is for, and do not build control flow on zones.

## `unawaited` and the linter

Discarding a `Future` means any exception it throws is lost — silently, with no log. The `discarded_futures` / `unawaited_futures` lints exist exactly for this.

```dart
// BAD: if this throws, nothing reports it
void refresh() {
  controller.reload();
}

// GOOD: explicitly named as fire-and-forget, with a handler
void refresh() {
  unawaited(controller.reload().catchError((Object e) => logger.warn('reload failed', error: e)));
}
```

`unawaited(future)` is a no-op that returns the future and documents the intent. Use it from `dart:async`. If you cannot name what happens on error, the call was not fire-and-forget.

## `Future.wait`

`Future.wait` runs futures concurrently, collecting results and failing fast.

```dart
final (user, prefs, feed) = await (
  _fetchUser(),
  _fetchPrefs(),
  _fetchFeed(),
).wait;                                     // Dart 3 record-based .wait extension
```

The classic form is `Future.wait([a, b, c])`. Both are correct; the record form is `package:tuple`-free and typed. Note that `Future.wait` is eager — calling it starts all three immediately, and there is no way to cancel the others when one fails.

- Use `Future.wait` for **independent** operations.
- Use sequential `await` when the second operation **depends on** the first.
- Use `eagerError: false` if you want all futures to complete before the first error is thrown (the non-failed futures still run; you get the results and the error together).
- `Future.any` completes on the first success; `Future.every` on the first failure. Know what your selector semantics are.

## `Future.timeout`

```dart
final result = await _load().timeout(
  const Duration(seconds: 5),
  onTimeout: () => const LoadResult.timeout(),
);
```

Always specify `onTimeout` if a `TimeoutException` propagating is not what the caller expects. A timeout without a handler converts a slow dependency into an unhandled async error — a worse failure than the slow response.

## `Completer`

`Completer<T>` is a manually-completed future. It is legitimate for adapting callback-based APIs:

```dart
Future<Bitmap> decodeLegacy(ByteBuffer buffer) {
  final completer = Completer<Bitmap>();
  legacyDecoder.run(buffer, (Bitmap b) => completer.complete(b), (Object e) => completer.completeError(e));
  return completer.future;
}
```

Do not use a `Completer` where an `async` function does the same job. Do not return `completer.future` and complete it later "so the caller can't see the state" — that is what `async` already gives you.

## `scheduleMicrotask`

Runs a closure as a microtask, before the next event.

```dart
scheduleMicrotask(() { flushPendingWrites(); });
```

Almost never the right tool. It exists to break ordering cycles where an event must be processed before the current continuation finishes. If you find yourself reaching for it, the ordering problem is usually in the design.

## Blocking in async

Dart has no `async`-compatible blocking. Any of these block the isolate's event loop entirely — no timers, no events, no microtasks:

```dart
// NEVER, inside an async function on the UI isolate:
sleep(const Duration(seconds: 1));         // dart:io sleep
while (!done) {}                          // spin
final data = File(path).readAsBytesSync();
```

The symptom is a frozen UI and unfired timers. The fix is `Isolate.run` for CPU-bound work and `await` for I/O. There is no `setTimeout(0)`-style yield that helps, because the microtask queue does not let events in.

## Flutter's `compute`

`compute(callback, message)` is Flutter's convenience wrapper over an isolate spawn. It is correct and it is the idiomatic way to move heavy work off the UI thread:

```dart
final bytes = await compute(_decodeToPixels, encoded);
```

`Isolate.run` is the pure-Dart equivalent. Use `compute` in Flutter code (it handles the receive-port plumbing), `Isolate.run` in pure Dart packages. Costs and message-passing rules are in `streams-and-isolates.md`.

## Failure modes

- **`await` in a loop over independent items.** Serialises N round trips. Use `Future.wait`.
- **Discarding a future.** Its exception is lost. Use `unawaited` with a handler.
- **`Future.delayed(Duration.zero)` used as a general "yield".** It yields to the event queue, not the microtask queue; it is a real delay of one event turn and should be commented.
- **A side effect inside an `async` function called eagerly.** The work runs when the value is constructed, not when it is awaited. Return `Future.microtask(...)` or make it a plain function.
- **`timeout()` with no `onTimeout`.** Converts a slow dependency into an uncaught `TimeoutException`.
- **Catch-all `catch (e) {}` in async code.** Loses the exception and the stack. Add context and rethrow, or handle the specific type.
- **`sleep()` or `readAsBytesSync()` under `async` on the UI isolate.** Freezes the event loop; the entire app stops responding.
- **`Completer` where `async` would work.** Manual plumbing with no benefit and a real risk of the completer never being completed.
- **Assuming `Future.wait` cancels the remaining futures on first failure.** It does not. The other futures still run to completion.
- **Using zones as control flow.** Use them as a global error net only.
- **`FutureOr<T>` as a return type.** Forces callers into a dual mode for no benefit. See `type-system.md`.