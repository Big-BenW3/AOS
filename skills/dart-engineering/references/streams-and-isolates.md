# Streams and Isolates

Streams are Dart's answer to asynchronous sequences. Isolates are Dart's answer to concurrency. They share one property that catches engineers out: **both are mechanisms for things that must be explicitly shut down**, and neither is garbage collected for you. A leaked `StreamController` and a leaked `Isolate` are the two standard Dart memory leaks, and both are entirely avoidable.

## Streams: the two kinds

A `Stream` is a sequence of events delivered over time. The kind is fixed at construction and determines the subscription rules.

| Kind | Created by | Subscriptions |
|---|---|---|
| **Single-subscription** | `StreamController()`, `async*`, `Stream.fromIterable` | Exactly one listener, for the lifetime of the stream. |
| **Broadcast** | `StreamController.broadcast()`, `Stream.fromIterable(...).asBroadcastStream()` | Any number of listeners; each gets every event from the moment it subscribes. |

```dart
final single = StreamController<int>();
final broadcast = StreamController<int>.broadcast();
```

**Single-subscription is the default and almost always the right choice.** It matches one logical producer to one consumer. Use broadcast only when multiple independent consumers genuinely need the same events, and remember that events emitted before a listener subscribes are lost to that listener.

## `StreamController`

Creating one creates a producer. You own it, so you must close it.

```dart
class Ticker {
  final _controller = StreamController<int>.broadcast();
  Stream<int> get ticks => _controller.stream;

  void start() { /* ... */ }
  void stop() { _controller.close(); }     // the close obligation
}
```

Rules:

- **Close every controller you own.** In a `StatefulWidget`, in `dispose()`. An unclosed controller holds its listeners, which hold the widget, which holds the controller.
- **Never add to a closed controller.** It throws a `StateError`. Check `controller.isClosed` only when a race is genuinely possible, and prefer a `late` guard flag.
- **A stream is not reusable after close.** Closing terminates it permanently.
- **`StreamController.broadcast` cannot have `onListen`/`onCancel` semantics that guarantee first-subscriber ordering.** Do not depend on it.
- **Never expose the controller itself.** Expose `controller.stream`. A controller handed to callers lets them add events and corrupt the invariant.

```dart
// BAD: the controller escapes the abstraction
final controller = StreamController<int>();      // field, public
void add(int v) => controller.add(v);           // but no close path, and callers can add

// GOOD: the stream is the public surface; lifecycle is owned
class EventBus {
  final _controller = StreamController<Event>.broadcast();
  Stream<Event> get events => _controller.stream;

  Future<void> dispose() => _controller.close();
}
```

## Subscriptions and cancellation

```dart
final sub = stream.listen(
  (event) => handle(event),
  onError: (Object e, StackTrace st) => logger.warn('stream error', error: e),
  onDone: () => closeDown(),
  cancelOnError: false,
);

await sub.cancel();     // required
```

**Every subscription is cancelled or the source is closed.** A subscription that is never cancelled keeps the listener alive, which keeps its owner alive. This is the single commonest Dart memory leak.

`StreamSubscription` also exposes:

- `pause()` / `resume()` — backpressure.
- `asFuture()` / `asFuture<T>(T? seedValue)` — the next event or completion as a `Future`.
- `onData(handler)` — replaces the current data handler.

## Backpressure

A single-subscription stream is **not** automatically backpressured between pause points — a slow consumer with a fast producer buffers events in memory until the subscription is paused. `pause()` and `resume()` are the mechanism, and the runtime handles the details:

```dart
final sub = stream.listen(
  (chunk) {
    processSlowly(chunk);          // if this is slower than the producer, memory grows
  },
);

// Correct for a slow consumer:
final sub = stream.listen((chunk) {
  sub.pause();
  processSlowly(chunk).then((_) => sub.resume());
});
```

The idiomatic version wraps the consumer in a buffer with a maximum:

```dart
await for (final chunk in bufferedStream(stream, maxInFlight: 4)) {
  await processSlowly(chunk);
}
```

where the generator suspends its own subscription between events. If a stream produces faster than it can be consumed and no pause point exists, that is a **design defect**, not a tuning problem.

## `async*` and `yield`

An `async*` function returns a `Stream`, and `yield` emits a value:

```dart
Stream<int> countUp(int to) async* {
  for (var i = 1; i <= to; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    yield i;
  }
}
```

```dart
Stream<String> allLines(String path) async* {
  final file = File(path).openRead();
  await for (final chunk in file) {
    for (final line in const LineSplitter().convert(chunk)) {
      yield line;
    }
  }
}
```

- `await for` iterates a stream.
- `yield*` delegates to another stream — the correct way to compose streams, and it preserves backpressure.
- `emitError(e)` inside `async*` raises a stream error; `yield*` of a stream that errors propagates it.
- An `async*` function is lazy: the body does not run until it is listened to. That is the opposite of `Future`, and it is the correct default for sequences.

## `StreamBuilder` and lifecycle

`StreamBuilder<T>` rebuilds a widget whenever the stream emits. It does **not** subscribe exactly once by default — it subscribes on every `stream` reference change:

```dart
// BAD: a new stream each build — resubscribes every frame
StreamBuilder<int>(
  stream: _buildStream(),            // construct in build(), not initState()
  builder: (context, snapshot) => ...,
);

// GOOD: one stream created once in initState, closed in dispose
class _TickerState extends State<TickerWidget> {
  late final Stream<int> _stream;
  StreamSubscription<int>? _sub;

  @override
  void initState() {
    super.initState();
    _stream = controller.stream;
    _sub = _stream.listen(null);     // only if you need a manual subscription too
  }

  @override
  void dispose() {
    _sub?.cancel();
    controller.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
    stream: _stream,
    builder: (context, snapshot) {
      if (snapshot.hasError) return ErrorView(snapshot.error!);
      if (!snapshot.hasData) return const Spinner();
      return Text('${snapshot.data}');
    },
  );
}
```

**`snapshot.data` is `T?`**, never `T`. `snapshot.connectionState` distinguishes waiting/active/done. Always handle `hasError` and `!hasData` — those are the two states that break in production and never in a demo. Use `snapshot.requireData` only when a `null` data is genuinely impossible and you want a loud failure.

## `StreamTransformer`

Transforms a stream of `T` into a stream of `S`. Composable, lazy, and reusable:

```dart
final parsed = jsonLines.transform(
  StreamTransformer<String, Event>.fromBind((s) => s.map(Event.fromJson)),
);
```

Use `StreamTransformer.fromMap` for synchronous per-event mapping. Use custom transformers for `debounce`, `where`, `buffer`, and `asyncExpand`-style operations.

## Derived streams

| Adapter | Produces |
|---|---|
| `.map(f)` | 1→1 events |
| `.where(pred)` | filtered events |
| `.asyncMap(f)` | 1→1, awaiting each |
| `.asyncExpand(f)` | 1→n |
| `.distinct()` | collapses consecutive duplicates |
| `.handleError(h)` | recover from errors |
| `.transform(t)` | arbitrary transformation |
| `.toList()` | a `Future<List<T>>` that completes when the stream closes |
| `.fold(init, combine)` | a `Future<S>` that accumulates |

**`.toList()` on an unbounded stream never completes.** If you do not control the source's lifetime, buffer with a window or a transformer that drops.

## Isolates

An isolate is an independent unit of execution with its **own memory**. Two isolates share nothing — not by default, not with a lock, not via a static field. Every value crossing between them is **copied** through a message port.

This is the fact that transfers fail on: an isolate is not a thread, and there is no shared-memory model to reason about.

### `Isolate.run`

The pure-Dart one-shot API:

```dart
final digest = await Isolate.run(() => _sha256(payload));
```

`Isolate.run<T>(computation)` spawns an isolate, runs `computation` in it, returns the result, and shuts the isolate down. Use it for:

- Cryptographic or hashing work.
- Large JSON decode/encode.
- Image and bitmap decode.
- Any search, sort, or transform over a large collection.
- Anything that a profiler says costs more than roughly a frame budget.

`compute(callback, message)` is the Flutter equivalent and is the correct choice inside a Flutter app — it handles the port plumbing.

### `SendPort` / `ReceivePort`

For long-lived or bidirectional communication:

```dart
Future<int> sumInIsolate(List<int> values) async {
  final receivePort = ReceivePort();
  final isolate = await Isolate.spawn(
    _sumEntry,
    _SumRequest(values, receivePort.sendPort),
  );
  final total = await receivePort.first as int;
  receivePort.close();
  isolate.kill();
  return total;
}

void _sumEntry(_SumRequest request) {
  final total = request.values.fold(0, (a, b) => a + b);
  Isolate.exit(request.reply, total);
}
```

### What can cross a port

Only **sendable** values: primitives, `String`, `List`/`Map`/`Set` of sendables, `SendPort`, `TransferableTypedData` (a typed-data buffer whose backing store is *moved*, not copied), and `Capability` objects. You **cannot** send a function, a closure with captured state, a `Socket`, a class instance that is not a simple data holder, or anything holding native resources.

**Copying is the real cost.** A 50 MB payload sent between isolates is serialised, copied, and deserialised. For very large data, `TransferableTypedData` avoids the copy. For everything else, send a reference to a file or a key, not the object.

### When to reach for an isolate

| Work | Decision |
|---|---|
| A few hundred microseconds | Do nothing. An isolate costs more than the work. |
| A frame-budgeted chunk in a UI app | `compute` / `Isolate.run`. |
| A sustained background task | Long-lived isolate with a `ReceivePort`, closed when done. |
| Anything the UI jank trace blames on a Dart function | `Isolate.run`, after profiling confirms it (PROBLEM-SOLVING §4). |
| Anything that needs shared mutable state | Redesign. Isolates cannot provide it. |

**Isolate spawn is not free.** Spawning, message passing, and teardown each cost. Do not isolate per item in a list of 10,000 — one isolate with a batched message is the correct shape.

## Failure modes

- **Never cancelling a `StreamSubscription`.** The standard Dart memory leak. The source keeps the listener alive.
- **Never closing an owned `StreamController`.** Same leak, one level down.
- **Passing a single-subscription stream to `StreamBuilder` and then subscribing manually too.** The second subscription throws.
- **`StreamController` exposed publicly.** Callers can add events and break invariants.
- **Broadcast stream where single-subscription belongs.** Silent, missed, or duplicated events, with no error.
- **`builder: (_, __) => StreamBuilder(stream: _buildStream(), ...)`.** A new stream per build; resubscribes every rebuild.
- **Handling only `hasData` in a snapshot builder.** `hasError` and the initial `null` state are the two states that break in production.
- **Blocking work in a stream handler on the UI isolate.** Pauses do not help if the handler itself never yields.
- **An unbounded stream consumed into `.toList()`.** Never completes, memory grows.
- **Assuming an isolate shares state with its parent.** It does not. Any "shared" value is a copy.
- **Sending a closure or an arbitrary object between isolates.** Not sendable; it throws at runtime with a confusing message.
- **Spawning an isolate per small item.** The spawn cost dominates the work; batch instead.