# Flutter

This reference owns Flutter's widget model, render pipeline, build cost, keys, responsive layout, and platform channels. It does not own Dart: null safety, the type system, futures, streams, and isolates live in `skills/dart-engineering/references/` — `core.md`, `null-safety.md`, `async-programming.md`, `streams-and-isolates.md`. A Flutter defect is frequently a Dart defect wearing a widget's clothes; route the question before answering it.

**Reference source:** Flutter https://docs.flutter.dev/

## 1. The three trees

Flutter builds three parallel structures on every frame. Confusing them is the root of most Flutter performance mistakes.

| Tree | What it is | Recreated when |
|---|---|---|
| **Widget** | The immutable configuration — "a row with two texts." Cheap descriptors. | Every `build` |
| **Element** | The node that owns a widget instance and its position in the tree. Long-lived. | The widget's type and key match an existing element |
| **RenderObject** | The object that does layout, paint, and hit-testing. Expensive. | The element's render type changes |

```dart
// A widget is a configuration object, not a view. Creating it is cheap;
// laying it out is not. 200 widgets is 200 Element comparisons; only the
// subtrees whose configuration actually changed get a new RenderObject.
class OrderRow extends StatelessWidget {
  const OrderRow({super.key, required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(order.reference),
      subtitle: Text(order.placedAt.toIso8601String()),
      trailing: Text(order.total.toStringAsFixed(2)),
    );
  }
}
```

The reconciliation rule that follows from it: **widgets should be cheap to create and cheap to discard.** A `build` method that allocates a heavy object, queries a database, or sorts a list is doing work in the wrong tree.

## 2. `StatelessWidget` versus `StatefulWidget`

- **`StatelessWidget`** — configuration only. Everything the widget needs arrives through the constructor. This is the default and it should be the majority of your classes.
- **`StatefulWidget`** — the widget is the immutable configuration; the `State` holds the mutable part. `setState` marks that `State` dirty and schedules a rebuild of its subtree.

```dart
// Bad: state that never changes, wrapped in a StatefulWidget.
class TitleWidget extends StatefulWidget {
  const TitleWidget({super.key});
  @override State<TitleWidget> createState() => _TitleWidgetState();
}

class _TitleWidgetState extends State<TitleWidget> {
  final String title = 'Orders';
  @override
  Widget build(BuildContext context) => Text(title);
}

// Good: configuration only.
class TitleWidget extends StatelessWidget {
  const TitleWidget(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Text(title);
}
```

## 3. `setState` and its blast radius

`setState` does one thing: it marks this `State` object dirty and schedules a rebuild of **the widget subtree rooted at it**.

```dart
// Bad: the whole screen rebuilds on every keystroke, and the filter is
// derived state stored instead of computed.
class _OrdersScreenState extends State<OrdersScreen> {
  String query = '';
  List<Order> allOrders = [];
  List<Order> visible = [];

  @override
  void initState() {
    super.initState();
    visible = allOrders;
  }

  void onQueryChanged(String q) {
    setState(() {
      query = q;
      visible = allOrders
          .where((o) => o.reference.contains(q))
          .toList(growable: false);
    });
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        TextField(onChanged: onQueryChanged),
        Expanded(
          child: ListView.builder(
            itemCount: visible.length,
            itemBuilder: (context, i) => OrderRow(order: visible[i]),
          ),
        ),
      ]);
}
```

Two defects here. First, the whole screen — including every `OrderRow` — is rebuilt per keystroke, because the `State` is at the screen root. Second, `visible` is derived state: it is `f(allOrders, query)` and storing it creates a second source of truth.

```dart
// Good: the field owns its own state, and the list is derived in build.
class _OrdersScreenState extends State<OrdersScreen> {
  final orders = <Order>[];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SearchField(),
        Expanded(
          child: ListView.builder(
            itemCount: orders.length,
            itemBuilder: (context, i) => OrderRow(order: orders[i]),
          ),
        ),
      ],
    );
  }
}
```

**The rules:**

- **Scope `setState` as narrowly as the widget that owns the value.** If a single field owns the query, the query lives in that field's `State`.
- **Never call `setState` in `build`.** It schedules another build during a build.
- **Never store a derived value.** If you can write `x = f(y)`, `x` is not state (`skills/frontend/references/state-management.md` §2).
- **Never call `setState` after `dispose`.** It throws; guard async work with a `mounted` check.

## 4. State-management options

State management in Flutter is a genuine choice with real trade-offs. It is also **a Level 2 decision inside an approved stack**, not a default.

| Option | What it is | Reaches for it when | Cost |
|---|---|---|---|
| `setState` + `StatefulWidget` | Local, framework-provided | One widget owns the value | Blast radius is the subtree root |
| `ValueNotifier` + `ValueListenableBuilder` | A minimal observable value | One value, few listeners, no library wanted | You manage disposal yourself |
| `ChangeNotifier` / `InheritedWidget` | Framework notification + dependency injection | A small, stable set of shared app state | Every consumer rebuilds on any notification |
| `provider` | A thin layer over `InheritedWidget` | The common mid-size app; selectors limit rebuilds | An abstraction over framework primitives — understand what it hides |
| Riverpod | Compile-safe providers, no `BuildContext` dependency | Testability matters and the app is large | A second concept to learn and to maintain |
| BLoC | Streams in, streams out (`StreamBuilder` consumes) | The team already models state as event streams | The most machinery; cross-reference `skills/dart-engineering/references/streams-and-isolates.md` |

**The rule from `skills/product-engineering/references/technology-selection.md` §6 applies:** name the state, name who reads and who writes it, name where it lives and how long it lives — then pick the smallest mechanism. Most apps need one mechanism; many need none beyond `setState`.

```dart
// ValueNotifier: no library, one value, explicit disposal.
class CartBadge extends StatefulWidget {
  const CartBadge({super.key});
  @override State<CartBadge> createState() => _CartBadgeState();
}

class _CartBadgeState extends State<CartBadge> {
  final ValueNotifier<int> _count = ValueNotifier<int>(0);

  @override
  void dispose() {
    _count.dispose();     // every notifier is disposed; a leak is a defect
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: _count,
        builder: (context, count, _) => Text('$count items'),
      );
}
```

## 5. Build performance and `const`

A `const` constructor lets the framework skip rebuilding a subtree entirely: if a widget is identical (`identical`) to the one at the same position, the element is reused and no build runs.

```dart
// Bad: a new configuration object per rebuild; the subtree cannot be skipped.
Widget buildActions() => const Row(children: [Icon(Icons.edit), Icon(Icons.delete)]);

// Good: the whole subtree is canonicalised at compile time, so the element is
// reused and no build runs inside it.
const actions = Row(children: [Icon(Icons.edit), Icon(Icons.delete)]);
```

Rules:

- **`const` every widget that can be `const`.** Lint it (`prefer_const_constructors`, `prefer_const_literals_to_create_immutables`) and fix the warnings.
- **Keep `build` pure.** No I/O, no mutation, no sorting of a large list. Compute once in `initState` or in the data layer.
- **Split the widget.** A rebuild stops at the first child that is `const` or that did not change. One giant `build` method rebuilds everything below it.

## 6. Keys

Keys tell the reconciler which element a widget corresponds to. Without them, reordering a list reassigns state to the wrong items.

| Key | Use |
|---|---|
| `Key` (none) | Default; position-based matching. Correct for static content. |
| `ValueKey<T>` | A stable domain value — an ID. The default for list items. |
| `ObjectKey` | Identity of an object, when the domain value is not unique. |
| `GlobalKey` | Extreme measure: access a `State` from elsewhere. Costs a global lookup per build and breaks subtree isolation. |
| `UniqueKey` | A different instance every time — forces a rebuild, useful for resetting. |

```dart
// Bad: index keys. Reordering the list carries each item's state to the wrong row.
ListView.builder(
  itemCount: items.length,
  itemBuilder: (context, i) => Dismissible(
    key: ValueKey(i),                    // wrong: position is not identity
    child: ItemTile(items[i]),
  ),
);

// Good: identity keys.
ListView.builder(
  itemCount: items.length,
  itemBuilder: (context, i) => Dismissible(
    key: ValueKey(items[i].id),          // right: the domain identifier
    child: ItemTile(items[i]),
  ),
);
```

Never use a `GlobalKey` to reach into a child's state. If two widgets must share a value, that value is shared state — lift it to a declared owner (`flutter.md` §4; `state-management.md` §3).

## 7. `LayoutBuilder` and responsive layout

`MediaQuery.of(context).size` is a snapshot of the whole screen. `LayoutBuilder` gives you the **constraints of your own slot**, which is what responsive composition actually needs.

```dart
class OrderList extends StatelessWidget {
  const OrderList({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemBuilder: (_, i) => const OrderCard(),
          );
        }
        return ListView.builder(itemBuilder: (_, i) => const OrderRow());
      },
    );
  }
}
```

- **Use `LayoutBuilder` for composition decisions** (one column or three, list or grid).
- **Use `MediaQuery` for chrome decisions** (is the keyboard visible, what are the safe-area insets).
- **Use `SafeArea`** for content under a notch or gesture bar — do not hardcode an inset.
- **Honour dynamic type.** `TextScaler`/`textScaleFactor` is user-controlled; a fixed-height box around text clips it. Test at 200%.
- **Foldables and tablets** are not a stretch of the phone layout; they are a different layout (`skills/design/references/responsive-design.md`).

## 8. Platform channels

A `MethodChannel` calls into native Kotlin/Swift. A `EventChannel` streams native events into Dart. Both are async and both cross a boundary.

```dart
// Dart side.
const channel = MethodChannel('com.example.fieldnotes/biometrics');

abstract class BiometricResult {
  static const success = 'success';
  static const unavailable = 'unavailable';
}

Future<String> authenticate(String reason) async {
  try {
    final ok = await channel.invokeMethod<bool>('authenticate', {'reason': reason});
    return ok == true ? BiometricResult.success : BiometricResult.unavailable;
  } on PlatformException catch (e) {
    // map the platform code; never rethrow a raw PlatformException to the UI
    return e.code == 'not_enrolled' ? 'not_enrolled' : 'failed';
  }
}
```

Rules:

- **Never call a channel from `build`.** Side effects belong in event handlers and effects.
- **Never block on a channel result.** The reply is async; a synchronous wait starves the UI isolate.
- **Pass small payloads.** Large data crosses as a file path, not inline.
- **Define the contract once, on both sides**, and treat a missing native implementation as a designed failure, not a crash.
- **Prefer a maintained plugin over a hand-written channel.** A channel is native code you now own in two languages.

## 9. The quality-matrix row

`skills/product-engineering/references/engineering-quality-review.md` defines the Mobile row: long work on a background isolate, subscriptions cancelled, state scoped to its owner. In Flutter terms:

- **Long work on a background isolate** → `compute()` / `Isolate.run` for anything over a frame budget (`skills/dart-engineering/references/streams-and-isolates.md`).
- **Subscriptions cancelled** → every `StreamSubscription`, `AnimationController`, `TextEditingController`, and `ValueNotifier` disposed in `dispose()`.
- **State scoped to its owner** → the four ownership questions in `state-management.md` §1.

**A desktop interface compressed into a phone is a failure, not a deliverable.** A `DataTable`, a wide two-pane layout, or a hover-only affordance is a defect when the target is a pocket device.

## 10. Failure modes

- **`setState` at the root** so every keystroke rebuilds the entire screen.
- **Derived state stored** and synchronised with an effect-like call, producing a stale frame.
- **A `build` method that does I/O, sorts, or mutates.**
- **Missing `const`** on every widget in a hot subtree, so nothing can be skipped.
- **Index keys** in a reorderable, dismissible, or paginated list.
- **A `GlobalKey`** used to reach into a child's state.
- **`MediaQuery.size` used for a composition decision** instead of `LayoutBuilder`.
- **Leaked subscriptions** — no `dispose`, or a stream still emitting after the widget is gone.
- **`MediaQuery`-driven layout that assumes a phone width** and breaks on a tablet or a foldable.
- **Fixed-height boxes around text** that clip at a large text scale.
- **A state library added before the state was named** (`technology-selection.md` §6).
- **Answering a Dart question here** instead of routing to `skills/dart-engineering/references/`.