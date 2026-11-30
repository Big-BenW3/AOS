# Mobile Development — Core

The entry reference for `skills/mobile-development`. Read it first. It establishes what this skill owns, what it does not own, when to load it, the React Native / Expo / Flutter decision, the constraint profile that makes mobile different from every other platform, and how it composes with `skills/frontend/`, `skills/design/`, `skills/dart-engineering/`, and the RULEBOOK.

## 1. The governing rule

> **A phone is not a small desktop. It is a different computer with different limits, a different input surface, and a different sense of when the user has left.**

Every rule in this skill follows from that sentence. The desktop assumptions that break on a phone: the network is always up, the process is never killed, the screen is wide, the pointer is precise, the keyboard is always present, storage is free, the battery is infinite, and the user is sitting down. None of them hold.

The second rule, from `skills/product-engineering/references/engineering-quality-review.md` (the Mobile row):

> **A desktop interface compressed into a phone is a failure, not a deliverable.**

Cross-reference `skills/design/references/responsive-design.md` for the layout side of that rule. This skill owns the platform side.

## 2. What this skill covers

| Reference | Owns |
|---|---|
| `react-native.md` | React Native architecture — the JS runtime, JSI, Fabric, TurboModules, `StyleSheet`, list virtualisation, re-render causes, and the native module boundary |
| `expo.md` | The managed/bare spectrum, `expo-router`, config plugins, EAS Build/Submit/Update, OTA updates, SDK upgrades |
| `flutter.md` | The widget/element/render-object trees, `setState` and its blast radius, keys, `LayoutBuilder`, platform channels, state options |
| `navigation.md` | Stack/tabs/drawer/modal, platform back behaviour, deep linking, state preservation, the back-stack data problem |
| `offline-first.md` | Persistence, sync strategies, conflict resolution, the outbox, optimistic UI, connectivity detection |
| `mobile-performance.md` | Startup, frame budget, memory, image cost, list windowing, bridge cost, battery, and the measurement obligation |
| `native-capabilities.md` | Camera, location, notifications, biometrics, secure storage, background execution, sensors, haptics, and the permission model |

## 3. The framework decision

This is a Level 3 decision under `RULEBOOK/CORE.md` §4.2 — a fundamental technology change requires the Owner's explicit approval. The procedure lives in `skills/product-engineering/references/technology-selection.md` §1 and §3; the mobile-specific reading follows.

| Option | Choose it when | The cost |
|---|---|---|
| **React Native + Expo** | The team already ships TypeScript web; the app is standard platform UI; iteration speed and one codebase matter most | Native escape hatches require leaving the managed workflow; some third-party native modules lag; the JS/Fabric boundary is a real cost on heavy scenes |
| **React Native, bare** | You need full native control, custom native modules, or long-lived native code, but want to share JS | You own the iOS and Android projects, toolchain upgrades, and Xcode/Gradle |
| **Flutter** | You need pixel-identical rendering across platforms, heavy custom animation, or you have strong in-house Dart capability | A second language and ecosystem (`skills/dart-engineering/`); platform behaviour is emulated rather than inherited, so platform-idiomatic quirks cost work |
| **Fully native (Swift / Kotlin)** | The app is single-platform, or is dominated by platform-specific capability with little shared logic | Two codebases, two teams, two everything |

**Evaluate, never default by habit.** "We already know React" is a real reason and it is the strongest one available. "Flutter is faster" is a claim that needs a measurement on *your* screens, at *your* target device class.

Two more gates before any choice:

- **What does the app actually do?** An app that is a form over a REST API, a list, and a camera is a different problem from an app with a real-time collaborative canvas. Do not buy Flutter's rendering control for the first, and do not fight React Native's bridge for the second.
- **Who will maintain it in two years?** A second stack is a permanent cost (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9).

**Reference sources:** React Native https://reactnative.dev/ · Expo https://expo.dev/ · Flutter https://docs.flutter.dev/

## 4. The constraint profile

These are the constraints that make mobile a distinct discipline. Each one has a design consequence.

| Constraint | Consequence |
|---|---|
| **Small screen** | One primary task per screen. Touch targets ≥ 44 pt / 48 dp. Thumb-reach zones matter. No hover. |
| **Touch input** | No precise pointer, no right-click, no keyboard shortcuts. Gestures must be discoverable and cancellable. |
| **Intermittent connectivity** | The network is a slow cache, not a prerequisite. Offline is a designed state (`offline-first.md`). |
| **Battery** | Background work, GPS, and radio wakes are the three drains. Every background task needs a reason and a stop. |
| **Memory** | A hard ceiling, enforced by killing your process. Images are the dominant cost (`mobile-performance.md`). |
| **App-store distribution** | Release latency, review policy risk, and no ability to change the binary quickly. OTA is a mitigation with its own risk (`expo.md`). |
| **Platform fragmentation** | OS versions, screen sizes, densities, foldables, notches, and dynamic type. Test the low end, not the flagship. |
| **Process death** | The OS kills backgrounded apps without warning. State must be restorable from persisted data. |
| **Permission model** | Every capability is revocable at any time, per-feature, with a store privacy declaration. |

Four of these produce code that looks wrong to a web engineer and is correct here:

```dart
// 1. Touch-first: a 44pt minimum target, not a 16px text link.
IconButton(onPressed: capture, icon: const Icon(Icons.photo_camera));

// 2. Battery: coarse, foreground-only, bounded — not continuous precise tracking.
final pos = await Geolocator.getCurrentPosition(
  desiredAccuracy: LocationAccuracy.low,
);

// 3. Process death: the screen rebuilds from the route, not from a previous
//    screen's in-memory props.
Widget build(BuildContext context) => OrderDetail(
  orderId: ModalRoute.of(context)!.settings.arguments as String,
);

// 4. Permission: the capability is requested at the moment of use, with a
//    designed fallback for every outcome.
if (await Permission.camera.request().isDenied) return const CameraDeniedState();
```

Each line is a consequence of a row above, not a style choice.

## 5. What this skill does not own

| Not here | Where it lives |
|---|---|
| Dart: null safety, the type system, futures, streams, isolates, collections | `skills/dart-engineering/references/` — `core.md`, `null-safety.md`, `async-programming.md`, `streams-and-isolates.md` |
| TypeScript / JavaScript: the event loop, closures, promises, modules | `skills/typescript-engineering/references/`, `skills/javascript-engineering/references/` |
| React mechanics: hooks, reconciliation, effects | `skills/frontend/references/react.md` |
| Visual design intent: hierarchy, colour, type, spacing, layout | `skills/design/references/` |
| Motion technique: easing, springs, gesture physics, reduced motion | `skills/animations/` |
| API design and the backend contract | `skills/backend/references/api-design.md` |
| Test strategy, the pyramid, browser/device automation | `skills/testing/` |
| Scene rendering, shaders, WebGL budgets | `skills/3d-development/` |

Do not answer a Dart question in a Flutter review. If you are explaining sound null safety while reviewing a widget tree, you are in the wrong document — cross-reference `skills/dart-engineering/references/null-safety.md`.

## 6. When to load this skill

Load it, in full or by reference, whenever:

1. You are choosing or changing the mobile stack.
2. You are writing or reviewing a screen, navigator, list, or component in React Native, Expo, or Flutter.
3. You are adding a device capability — camera, location, notifications, biometrics, storage, background work.
4. The app must work without connectivity.
5. Something is slow, janky, crashing under memory pressure, or draining battery.
6. You are integrating a native module or writing a platform channel.
7. You are preparing a store submission or an OTA release.

Do not load the whole set for a copy change in one screen. §8 routes the question to one file.

## 7. How this skill maps to the RULEBOOK

| Document | Relationship |
|---|---|
| `RULEBOOK/CORE.md` | §4.2 makes the framework choice Level 3. §6.2 — never invent an API or version behaviour; React Native, Expo, and Flutter all renamed public surfaces across recent majors. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.11 performance awareness — the frame budget and the memory ceiling are where mobile performance matters. §3 — the anti-overengineering rules apply to screens: a state library, an abstraction, and a native module all need a stated reason. |
| `RULEBOOK/CODE-QUALITY.md` | §2 structure, §3 types, §5 bloat, §6 dependencies. Every native dependency is code the user downloads and a permanent upgrade obligation. |
| `RULEBOOK/SECURITY.md` | §3.1 the client is never the boundary; §7 secrets; §8 crypto and transport; §11 never log secrets or personal data. A mobile client is the easiest client to bypass. |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 visual proof — mobile screens are interface work and require real device evidence. §5 technical evidence for non-visual work. |

## 8. Relationships to other skills

| Skill | The boundary |
|---|---|
| `skills/frontend/` | **Shared principles, different constraints.** React, state discipline, component composition, and performance thinking carry over unchanged. What does not carry over: the DOM, CSS, the browser, server rendering, SEO, and the assumption of a keyboard. Where a rule is shared, `skills/frontend/` states it once and this skill cites it rather than restating it. |
| `skills/dart-engineering/` | Owns Dart and Flutter's language behaviour. `flutter.md` owns the widget layer. The boundary is deliberately porous — a Flutter defect is often a Dart defect in a widget's clothes. |
| `skills/design/references/responsive-design.md` | Owns the intent behind a responsive layout on a small screen. This skill implements it with Flutter or React Native layout primitives. |
| `skills/backend/` | Owns the API. This skill owns consuming it: timeouts, retries, caching, and the offline queue. |
| `skills/testing/` | This skill names what must be tested (offline paths, permission matrix, process death). That skill owns the pyramid and the automation. |
| `skills/3d-development/references/performance.md` | The GPU and frame-budget methodology. Cross-reference it for any scene or heavy animation rendered in a mobile app. |

## 9. Reference routing

| The question in front of you | Read |
|---|---|
| Which stack should this app use? | `core.md` §3, then `technology-selection.md` §1 |
| Why does the React Native app re-render on every keystroke? | `react-native.md` §7 |
| Why is my `ScrollView` slow with 500 items? | `react-native.md` §6 |
| Why does `setState` rebuild the whole tree? | `flutter.md` §4 |
| How do I keep the user signed in across process death? | `navigation.md` §6, `offline-first.md` §3 |
| A deep link opened the wrong screen | `navigation.md` §5 |
| Two offline edits conflict | `offline-first.md` §5 |
| The app crashes with an image-heavy list | `mobile-performance.md` §4 |
| The app janks on scroll on a cheap Android phone | `mobile-performance.md` §3, §5 |
| The location permission was rejected at review | `native-capabilities.md` §3 |
| Where do I store the refresh token? | `native-capabilities.md` §5 |
| Can I ship this change without a store review? | `expo.md` §6 |
| The iOS and Android builds disagree about behaviour | `native-capabilities.md` §8 |

## 10. The five rules that hold across every file here

1. **One owner per value, one mechanism to change it.** `skills/frontend/references/state-management.md` §1, applied verbatim.
2. **Never block the main isolate.** Anything over a frame budget is backgrounded. This is the quality matrix's Mobile row.
3. **Offline is a designed state.** Usable without connectivity; the network is a slow cache.
4. **Measure on a real low-end device with a release build.** Simulator numbers are fiction (`mobile-performance.md` §8).
5. **Every capability is a permission, a review risk, and a privacy obligation.** Ask in context; handle denial (`native-capabilities.md` §7).

## 11. Review checklist

- [ ] The framework decision is recorded, Level 3 where required, with a reason that survives scrutiny.
- [ ] No desktop layout was compressed into a phone; touch targets and reach zones are respected.
- [ ] No long work runs on the main isolate.
- [ ] Every subscription, listener, timer, and controller is cancelled.
- [ ] State has one owner per value; nothing derived is stored.
- [ ] Lists are virtualised with stable keys and memoised rows.
- [ ] The app is usable offline; writes are queued, idempotent, and revertible.
- [ ] Navigation is typed and handles deep links and process death.
- [ ] Every screen has a designed empty, loading, and error state.
- [ ] No secret, token, or internal identifier is in the bundle.
- [ ] Permissions are requested in context and denial is designed for.
- [ ] Performance was measured on a real low-end device, and the numbers are in the handoff.

## 12. Failure modes

- **Choosing a framework by familiarity or by conference talk**, then defending it after the fact.
- **A second stack added to a repository without a Level 3 approval**, on the grounds that "it is a small side project."
- **Answering a Dart or TypeScript question from a widget or component file**, instead of routing to `skills/dart-engineering/`.
- **Treating the simulator as the target device.** It lies about CPU, GPU, memory, thermal behaviour, and radios.
- **Adding offline support late**, as a bug fix, instead of designing it at Stage 5.
- **A `WebView` wrapper shipped as a native app** and called cross-platform.
- **Testing on a flagship phone** and shipping to a market full of low-end Android devices.
- **Loading every reference in this skill for a single-screen change.** Load the one file §8 routes to.