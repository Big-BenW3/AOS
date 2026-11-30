---
name: mobile-development
description: Use when building or reviewing iOS and Android applications with React Native, Expo, or Flutter — architecture, navigation, offline-first sync, performance and frame budget, native capabilities and permissions, and store release. Also use when deciding between React Native, Expo, and Flutter, or when diagnosing jank, slow startup, battery drain, or memory warnings on a real device.
---

# Mobile Development

## 1. Skill identity and objective

This skill covers building native-quality mobile applications with cross-platform stacks: React Native, Expo, and Flutter. It owns the platform behaviour that is specific to a phone — touch input, small screens, intermittent connectivity, battery and memory limits, background execution, app permissions, and app-store distribution.

The governing principle:

> **Mobile is a designed touch-first experience, not a compressed desktop.**

A desktop interface shrunk to a 390-point viewport is a failure. So is a web page in a `WebView` with a native shell. The quality matrix in `skills/product-engineering/references/engineering-quality-review.md` states the mobile row as: long work on a background isolate, subscriptions cancelled, state scoped to its owner — and never a desktop interface compressed into a phone. Every decision in this skill serves that row.

The secondary principle is that **a phone is a hostile environment**: the device is not yours, the network is not reliable, the OS can kill the process at any moment, and the user can revoke any permission at any time. Design for those conditions as normal, not as edge cases.

## 2. Activation conditions

Load this skill when the work involves any of:

- A React Native, Expo, or Flutter project, or the decision to start one (`references/core.md` first).
- Choosing between React Native, Expo, and Flutter, or between cross-platform and fully native.
- Screens, navigation, lists, forms, gestures, or layout that must work on a phone.
- Offline behaviour, local persistence, background sync, or conflict resolution.
- Startup time, frame rate, dropped frames, memory, battery, or app size.
- Native module integration, platform channels, or permissions.
- App-store submission, OTA updates, or release management.
- Diagnosing jank, ANRs, crashes, or memory warnings on device.

Do not load it for a one-line copy change in an existing mobile screen — match the surrounding conventions (`RULEBOOK/CODE-QUALITY.md` §2).

## 3. Engineering principles

1. **The framework decision comes first and is a Level 3 decision.** A new core framework requires the Owner's explicit approval (`RULEBOOK/CORE.md` §4.2). Cross-reference `skills/product-engineering/references/technology-selection.md` §1 and `references/core.md` §3.
2. **Touch-first, not thumb-shrunk.** Target sizes, reach zones, and gesture patterns are platform conventions, not preferences. Cross-reference `skills/design/references/responsive-design.md`.
3. **Never block the main isolate or the UI thread.** Any work over a frame budget belongs on a background isolate (Dart) or off the JS thread (React Native). This is the quality matrix's mobile row.
4. **Offline is a designed state, not an error state.** The app must be usable without connectivity; the network is a slow cache (`references/offline-first.md`).
5. **State discipline is identical to web.** The four ownership questions in `skills/frontend/references/state-management.md` apply unchanged: who owns it, why does it change, how does it change, what does it affect.
6. **One source of truth per value.** Derived values are computed, never stored and synchronised.
7. **Measure on a real low-end device.** A simulator or emulator lies about CPU, GPU, memory, thermal throttling, and radio behaviour (`references/mobile-performance.md`).
8. **Every capability is a permission, a review risk, and a privacy obligation.** Ask for it in context, at the moment of use (`references/native-capabilities.md`).
9. **The server is the only boundary that matters.** A mobile client is fully bypassable and inspectable; no authorization, validation, or secret lives in the bundle (`RULEBOOK/SECURITY.md` §3.1).
10. **Delete nothing you cannot re-fetch.** Persistence, sync queues, and outboxes are designed, tested, and recoverable.

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Framework | Choice stated with a reason that survives scrutiny; team expertise weighed before familiarity (`technology-selection.md` §3) |
| Architecture | Clear boundary between UI, domain logic, data layer, and platform services; domain logic is testable without a device |
| State | Local state owned by one component; shared state in one declared store; server state in a data layer, never a hand-rolled mirror |
| Navigation | Platform-conventional pattern (stack/tabs/drawer/modal), back-stack correct, deep links typed, state restored after process death |
| Layout | Responsive to window size, orientation, foldables, and dynamic type; no hardcoded device dimensions |
| Lists | Virtualised with stable keys; `renderItem` memoised; unbounded `ScrollView` lists rejected in review |
| Offline | Local persistence, an outbox for pending writes, optimistic UI with a real rollback, and conflict UX the user can resolve |
| Performance | Startup budget, 16.6 ms frame budget (8.3 ms at 120 Hz), memory ceiling, all measured on a low-end device |
| Native | Every capability justified, permission requested in context, denied state handled, store review risk assessed |
| Release | Store submission path, OTA policy understood, rollback available |

## 5. Decision-making guidance

The first decision is which stack. It is a Level 3 decision under `RULEBOOK/CORE.md` §4.2 and must not be made silently.

| Requirement | Decision | Why |
|---|---|---|
| Team ships TypeScript web, needs iOS + Android, standard platform UI | React Native with Expo | One language, shared skills, and Expo removes the native toolchain. Evaluate, do not default. |
| Team ships TypeScript web, needs heavy native customisation or a long-lived app | React Native bare (or Expo with dev builds and config plugins) | Keeps JS shared while keeping full native control. |
| Pixel-level fidelity, complex animation, or a strong in-house Dart capability | Flutter | One rendering engine across platforms; the cost is a second language and a second ecosystem (`skills/dart-engineering/`). |
| Only one platform, or a heavily platform-specific app | Fully native (Swift/Kotlin) | Cross-platform overhead does not pay for itself when the platforms are not shared. |
| An existing codebase exists | Match it, unless you have raised the cost of a second stack and obtained approval (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9) | A second stack is a permanent cost. |

**The rest of the decisions are Level 1–2 and belong in the references:** state mechanism (`react-native.md`, `flutter.md`), navigation shape (`navigation.md`), persistence and sync (`offline-first.md`), and capability use (`native-capabilities.md`).

## 6. Native language/framework capabilities

- **React Native** — the JavaScript runtime (Hermes), the JSI boundary, Fabric, and TurboModules (`references/react-native.md`).
- **Expo** — the managed/bare spectrum, `expo-router`, config plugins, EAS Build/Submit/Update (`references/expo.md`).
- **Flutter** — the widget/element/render-object trees, `setState`, platform channels, and the state-management options (`references/flutter.md`).
- **React Navigation / `expo-router` / `go_router`** — navigation, deep linking, and typed routes (`references/navigation.md`).
- **SQLite, MMKV, AsyncStorage, Realm** — local persistence (`references/offline-first.md`).
- **Camera, location, notifications, biometrics, secure storage, background execution, sensors, haptics** — `references/native-capabilities.md`.

## 7. Recommended implementation patterns

- **A layered architecture with the platform behind an interface.** UI → domain → data → platform. The domain layer has no import from React Native or Flutter, which is what makes it testable.
- **Local UI state first, shared state by declaration, server state via a data layer.** See §3.5 and `state-management.md` §3.
- **Navigation state as URL state.** The route is the single source of truth for what is on screen; it is shareable, restorable, and survives process death (`navigation.md`).
- **An outbox for every write.** Writes land locally and are queued; the queue drains on reconnect with idempotent keys.
- **Optimistic UI with a defined rollback.** Show the intent immediately, keep the pre-write value, and be able to restore it.
- **Virtualised lists with stable keys and memoised rows.** Unbounded `ScrollView` lists are rejected.
- **Theme and design tokens.** Spacing, type, colour, and motion come from a token set, not from literals sprinkled through screens (`skills/design/references/design-systems.md`).
- **Error and empty states designed, not defaulted.** Every screen has a loading, empty, and error state, per `RULEBOOK/DELIVERY-STANDARDS.md` §4.2.

## 8. Anti-patterns

- **A desktop layout compressed into a phone.** Navigation that assumes a wide viewport, hover-only affordances, tables of data with no mobile presentation.
- **Blocking the main isolate** with JSON parsing, image decoding, crypto, or a large `sort` — the frame drops and the cause is far from the symptom.
- **Leaking subscriptions** — a stream, listener, or `isolate` port never cancelled in `dispose`/cleanup.
- **State rebuilt on every frame** — a global store holding values one widget reads, or a `setState`/`setState`-equivalent in a `build`/render path.
- **Storing server data in app state** with no invalidation rule, then writing a synchronisation effect for it.
- **A `ScrollView` containing an unbounded list.**
- **`AsyncStorage` for tokens or credentials.**
- **Requesting every permission at launch**, before the user has any reason to grant it.
- **Assuming the network will be there.** No offline path, no retry, no queue, no timeout.
- **Testing only on a simulator**, then shipping a janky release.
- **A `WebView` wrapper presented as a native app.**

## 9. Good and bad examples

### Bad — desktop-shaped, blocking the isolate, no offline path

```dart
// Flutter: a desktop table in a phone, a sort on the UI isolate,
// and a fetch that assumes connectivity.
class OrdersScreen extends StatefulWidget {
  @override State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  List<Order> orders = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final rows = await Api.fetchOrders();          // no timeout, no offline branch
    rows.sort((a, b) => a.date.compareTo(b.date)); // UI isolate, 30k rows
    setState(() => orders = rows);
  }

  @override
  Widget build(BuildContext context) {
    return DataTable(                                // desktop artifact on a phone
      columns: const [
        DataColumn(label: Text('ID')),
        DataColumn(label: Text('Date')),
        DataColumn(label: Text('Total')),
      ],
      rows: orders.map((o) => DataRow(cells: [
        DataCell(Text(o.id)),
        DataCell(Text(o.date.toIso8601String())),
        DataCell(Text('${o.total}')),
      ])).toList(),
    );
  }
}
```

### Better — touch-first, backgrounded, offline-first, state scoped

```dart
class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key, required this.orders});

  final List<Order> orders;   // owned by the data layer, not by this widget

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) return const OrdersEmptyState();
    return ListView.builder(          // virtualised, touch-sized rows
      itemCount: orders.length,
      itemBuilder: (context, i) => OrderRow(order: orders[i]),
    );
  }
}

// The data layer owns loading, sorting, and connectivity.
class OrdersRepository {
  OrdersRepository(this._local, this._api);

  final LocalStore _local;
  final Api _api;

  Stream<List<Order>> watchOrders() => _local
      .watchOrders()
      .map((rows) => rows..sort(byDateDescending));   // derived, never stored twice

  Future<void> refresh() async {
    try {
      final remote = await _api.fetchOrders().timeout(const Duration(seconds: 10));
      await _local.replaceAll(remote);
    } on SocketException {
      /* offline is a designed state: keep serving the local cache */
    } on TimeoutException {
      /* keep the cache; the outbox will reconcile */
    }
  }
}
```

The React Native equivalents — `FlatList` with a memoised row, the fetch off the main path, and the same repository shape — are in `references/react-native.md` and `references/offline-first.md`.

## 10. Performance considerations

- **Startup** — cold start is the first impression and the metric users feel. Everything before the first frame is main-thread work: module init, synchronous storage reads, font loading, image decoding. Budget it (`references/mobile-performance.md`).
- **Frame rate** — 16.6 ms at 60 Hz, 8.3 ms at 120 Hz. One dropped frame is a visible stutter; a dropped frame every scroll is an abandoned app.
- **Memory** — images dominate. A 2048×2048 RGBA bitmap is 16 MB uncompressed; a phone kills the process at its limit and the user sees a crash, not a warning (`references/mobile-performance.md` §4).
- **Battery** — background work, GPS, and radio wakes are the three drains. Every background task needs a stated reason and a stop condition.
- **App size** — download friction and store limits; every dependency is native code the user downloads.
- **Thermal throttling** — sustained work throttles the CPU and GPU. Measure a sustained interaction, not a two-second spike.

## 11. Security considerations

- **A phone is a hostile environment and the client is never a security boundary.** The APK/IPA can be unpacked, proxied, and instrumented. Authorization, validation, and secrets belong on the server (`RULEBOOK/SECURITY.md` §3.1).
- **Secure storage, not shared storage.** Tokens and credentials go in Keychain (iOS) or Keystore (Android) via `expo-secure-store` / `react-native-keychain`. `AsyncStorage` and MMKV are plaintext files (`references/native-capabilities.md` §5).
- **Certificate pinning** for high-value APIs, with an expiry and rotation plan — and the knowledge that pinning breaks proxies and corporate MITM inspection.
- **Deep links and universal/app links are an input surface.** Validate every parameter; never let a URL path drive an authorization decision or an open redirect.
- **Never ship a secret in the bundle.** API keys in JS or in a native binary are public. Anything sensitive stays server-side behind an authenticated call.
- **Certificate validation, TLS, and cleartext.** Android blocks cleartext by default from API 28; do not loosen it.
- **Privacy obligations.** Permissions are a contract: location precision, photo access, contacts, and identifiers each require a purpose, a store privacy manifest entry, and a retention policy (`RULEBOOK/SECURITY.md` §7).

## 12. Testing expectations

- **Unit-test the domain layer** without a device — the boundary that makes the architecture real (`skills/testing/references/unit-testing.md`).
- **Test the offline paths explicitly**: offline launch, flaky network, and reconnect with queued writes in the outbox (`references/offline-first.md` §8).
- **Test the permission matrix**: granted, denied, revoked after grant, and restricted.
- **Test on a real low-end device** of the target class, with the release build — not only a debug build on a simulator (`references/mobile-performance.md` §8).
- **Test state restoration** after process death: background the app, let the OS kill it, reopen.
- **Visual evidence is mandatory** for interface work — real device or emulator captures per `RULEBOOK/DELIVERY-STANDARDS.md` §4, covering empty, loading, error, and populated states.
- **Security behaviour**: confirm no secret reaches the bundle and no deep link can escalate privilege.

## 13. Related skills

| Skill | Relationship |
|---|---|
| `skills/frontend/references/state-management.md` | The state contract; applies unchanged to React Native and Flutter |
| `skills/frontend/references/react.md` | React mechanics; the same rules, a different renderer |
| `skills/dart-engineering/` | Owns Dart and Flutter's language-level behaviour; `flutter.md` defers to it |
| `skills/design/references/responsive-design.md` | Touch-first layout, breakpoints, and dynamic type |
| `skills/design/references/motion-design.md` | Platform motion conventions and reduced motion |
| `skills/backend/references/api-design.md` | The API the app consumes |
| `skills/product-engineering/references/technology-selection.md` | The RN/Expo/Flutter selection procedure |
| `skills/product-engineering/references/engineering-quality-review.md` | The Mobile row of the quality matrix |
| `skills/testing/` | Strategy, unit and integration testing, automation |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry doc: what this skill owns, the RN/Expo/Flutter decision, the constraint profile, and the routing table | Starting any mobile work or framework choice |
| `references/react-native.md` | The architecture (bridge, JSI, Fabric, TurboModules), `StyleSheet`, list virtualisation, re-render causes, and the web-vs-RN traps | Building or debugging React Native |
| `references/expo.md` | The managed/bare spectrum, `expo-router`, config plugins, EAS Build/Submit/Update, OTA and SDK upgrades | Using Expo or shipping to the stores |
| `references/flutter.md` | The three trees, `setState` and its blast radius, keys, `LayoutBuilder`, platform channels, state options | Building or debugging Flutter |
| `references/navigation.md` | Stack/tabs/drawer/modal, platform back behaviour, deep links, state preservation, the back-stack data problem | Any navigation work |
| `references/offline-first.md` | Persistence choices, sync strategies, conflict resolution, the outbox, optimistic UI, connectivity detection | The app must work without a network |
| `references/mobile-performance.md` | Startup, frame rate, memory, image cost, list windowing, bridge cost, battery, and the measurement obligation | Anything is slow, janky, or draining battery |
| `references/native-capabilities.md` | Camera, location, notifications, biometrics, secure storage, background execution, sensors, and the permission model | Using any device capability |

## 15. Completion and quality criteria

A mobile implementation is complete when:

- [ ] The framework decision is recorded with a reason that survives scrutiny, and the authority level was respected (`RULEBOOK/CORE.md` §4).
- [ ] The interface is designed touch-first; no desktop layout is compressed into a phone.
- [ ] No work over a frame budget runs on the main isolate; long work is backgrounded.
- [ ] Every subscription, listener, and controller is cancelled in disposal.
- [ ] State has one named owner per value; derived values are computed, not stored.
- [ ] Navigation is typed, deep links validated, and state restored after process death.
- [ ] Every screen has a designed empty, loading, and error state.
- [ ] The app is usable offline; the write path is queued, idempotent, and has a rollback.
- [ ] Startup, frame rate, and memory were measured **on a real low-end device**, with the release build, and the numbers recorded.
- [ ] No secret, token, or internal identifier is present in the bundle.
- [ ] Every permission is requested in context, with the denied state designed.
- [ ] Visual evidence is real device/emulator output covering the required states (`RULEBOOK/DELIVERY-STANDARDS.md` §4).
- [ ] What could not be verified is stated plainly (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2).

**Reference sources:** React Native https://reactnative.dev/ · Expo https://expo.dev/ · Flutter https://docs.flutter.dev/ · React Navigation https://reactnavigation.org/