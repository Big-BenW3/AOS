# Mobile Architecture Diagrams

Diagrams for the shapes `react-native.md`, `navigation.md`, `offline-first.md`, and `native-capabilities.md` describe in prose. The state contract underneath them is `skills/frontend/references/state-management.md`, unchanged; only the vocabulary differs.

## 1. How to read these diagrams

**They are checkable claims.** A diagram here asserts a boundary, a lifecycle, or a state you can exercise on a device. Test the ones that matter on a real low-end device in a release build: a debug build has the dev server and a desktop CPU, and neither is where the app will run.

**The level of abstraction.** One React Native application, its threads, its local store, its navigation state, and the OS boundaries it crosses. The diagrams show lifecycle, authority, and failure behaviour. They do not show package layout, platform build configuration, or the store submission process.

**What is deliberately omitted.** No platform-specific native module internals, no Flutter equivalents except where the mapping matters, no animation detail. Omission is not a claim that these do not exist; it is a claim that the diagram's question does not need them.

**Conventions.**

| Mark | Meaning |
|---|---|
| Subgraph | A thread or an OS boundary — not a visual grouping |
| Dashed arrow | Asynchronous, eventual, or a failure path — never assume completion |
| `stateDiagram-v2` | A lifecycle the OS drives, not the app |
| A state reached by the OS | One the app must survive without warning |

## 2. The React Native tree and the JS-to-native boundary

```mermaid
graph TB
    subgraph "JavaScript thread"
        APP["App component tree"] --> REC["React reconciler<br/>props and state in, elements out"]
        REC --> RNR["React Native reconciler<br/>maps elements to host components"]
        RNR --> SN["Shadow nodes<br/>flexbox layout computed in C++"]
    end
    subgraph "Native side"
        SN --> MV["Mounted platform views<br/>UIView and android.view"]
        JSI["JSI: a C++ layer holding references<br/>to native objects"] --> TM["TurboModules<br/>lazy, typed by Codegen"]
        TM --> NM["Native modules<br/>camera, location, secure store"]
    end
    LIFE["The lifecycle is web React's: mount, update, unmount,<br/>the same hooks and the same cleanup semantics"] -.-> APP
    LEG["The legacy bridge: every call JSON-serialised,<br/>every read async, batching that reorders"] -.->|"the old architecture"| JSI
```

**What this represents.** What renders where, and where control crosses between the two runtimes.

**Significant elements.** The component tree renders to platform views, not to HTML — there is no DOM, no CSS cascade, no `window`, and no layout thrash. Layout is computed in C++ in the shadow tree and mounted as platform views. The JS-to-native boundary is the cost centre, and its shape depends on which architecture is enabled. Lifecycle and hooks are unchanged from web React, so `react.md` applies.

**Why the boundary is drawn as a boundary.** Every crossing has a cost, and the old architecture's cost is visible in the diagram: serialisation on the way out, a later tick on the way back, and batching that makes the ordering of interdependent native calls surprising. Without the new architecture, passing an object in a loop is the commonest performance defect available.

**Variants.** The new architecture replaces the boundary with JSI, Fabric, TurboModules, and Codegen: direct calls, synchronous layout measurement, lazy module initialisation, and a typed contract where drift is a build error rather than a crash. Bridgeless mode removes the legacy path entirely. Enabling these flags is version-dependent — verify against the installed RN or Expo SDK before setting them.

## 3. Old bridge versus new architecture

```mermaid
graph LR
    subgraph "Old architecture"
        O1["JS: setNativeProps"] -->|"JSON.stringify"| O2["Bridge queue"]
        O2 -->|"JSON.parse"| O3["Native: a UIView update"]
        O4["Every call is serialised"] --- O2
        O5["Every read resolves on a later tick"] --- O2
        O6["Batching coalesces and reorders"] --- O2
    end
    subgraph "New architecture"
        N1["JS holds a reference to a native object"] -->|"a direct call, no serialisation"| N2["Native object"]
        N3["Fabric measures layout synchronously"] --- N2
        N4["TurboModules initialise on demand"] --- N2
        N5["Codegen makes the contract typed,<br/>so drift is a build error"] --- N2
    end
```

**What this represents.** The two boundary shapes, side by side, so a performance defect can be attributed to the right one.

**Significant elements.** The left column lists three consequences that are still visible in legacy code: allocation per call, asynchrony per read, and batch coalescing that reorders. The right column lists four replacements. The practical rule that follows: with the new architecture enabled, prefer direct JSI calls through TurboModules and keep the number of bridge crossings low.

**Why the comparison matters for a diagram.** The fix for old-architecture slowness is not micro-optimising the bridge; it is enabling the new architecture. Keeping both in view prevents the wrong optimisation — batching calls to reduce crossings is correct under both, and is the only correct answer under the old one.

**Variants.** Batch: one call with an array beats ten calls with an object. Never pass large payloads — images, documents, and long strings belong on disk with only the path crossing. Never call a native module in a render body, and never block on the JS thread waiting for native: it deadlocks the renderer under the new architecture.

## 4. The offline-first sync sequence

```mermaid
sequenceDiagram
    participant U as User
    participant UI as Screen
    participant LOC as Local store (SQLite)
    participant OBS as Outbox
    participant SIG as Connectivity signal
    participant API as Server

    U->>UI: tap complete
    UI->>LOC: write the row, dirty = 1
    UI->>OBS: insert the entry with a client-generated id
    UI-->>U: the change is visible immediately, optimistic
    SIG->>OBS: a connectivity change, a foreground event, or a successful response triggers a drain
    OBS->>API: read pending, oldest first, serialised per entity
    OBS->>API: patch with baseVersion and the idempotency key
    alt accepted
        API-->>OBS: 200, entry removed, dirty cleared
    else rejected as stale
        API-->>OBS: 409 with the current version
        OBS->>U: a conflict prompt — keep mine, keep theirs, compare
        U-->>OBS: the choice, with the rejected value preserved
    else retryable failure
        API-->>OBS: backoff with jitter, attempts incremented, a visible state
    end
    Note over OBS,API: a kill mid-drain loses at most one entry;<br/>a retry with the same key does not double-apply
```

**What this represents.** A write made with the radio off, and everything that happens when connectivity returns.

**Significant elements.** The local write is the source of truth for rendering; the outbox is the queue of unacknowledged writes; the client-generated id is the idempotency key, so the server can recognise a duplicate send. The drain is triggered by a real signal — a connectivity change, a foreground event, a successful response — not by a fixed-interval poll that costs battery for no correctness benefit. Ordering is serialised per entity, because two edits to the same record must apply in order or the last read is not the last write.

**Why the design makes sense.** A phone is in a lift, a basement, a train, and a foreign country far more often than it is on fast Wi-Fi, and the OS will kill the process while a request is in flight. Writes held in memory and sent on demand are lost by exactly that. The outbox is a durable row, so the intent survives.

**The conflict-resolution decision is a UX decision.** When the server rejects a stale write, the options are merge, overwrite, or discard. All three are legitimate. Silently applying the server version and dropping the user's edit is the fourth option and it is not. Never auto-resolve a conflict the user cannot see, keep the rejected value rather than dropping it, and make the conflict inspectable with a field-level diff rather than "a conflict occurred."

**Variants.** Last-write-wins is warranted for single-user, single-device, non-conflicting edits and is dangerous with client clocks. Server-authoritative plus a version is the right default for multi-device or multi-user. Version vectors and CRDTs are for genuinely concurrent editing — do not add a CRDT to the app that does not need one. Optimistic UI is correct only if you can undo it, and the restore is the previous value, not a default.

## 5. Navigation state and restoration on process death

```mermaid
stateDiagram-v2
    [*] --> running: the app is foregrounded
    running --> backgrounded: the user leaves
    backgrounded --> killed: the OS reclaims memory, without warning
    killed --> restoring: cold launch, the task is preserved
    restoring --> running: navigation state rehydrated from storage, the route re-derives its data
    restoring --> designedNotFound: the record was deleted server-side
    designedNotFound --> [*]
    running --> [*]
```

**What this represents.** The lifecycle the OS drives, and the two outcomes of a cold start after a kill.

**Significant elements.** The OS kills backgrounded apps without warning, but the task is preserved — so the app must rebuild the exact screen the user left. That requires three things that must be true together: navigation state is persisted and restored on boot, screen data is re-fetchable from the route, and form state lives in local storage rather than in widget state. The `designedNotFound` state is not optional: never restore into a state that no longer exists.

**Why the design makes sense.** This is not an edge case; it is the normal lifecycle on a memory-constrained device. A screen that can only render with data passed from the previous screen in memory cannot survive process death, and the fix is architectural — make the route the single source of truth for what is on screen — rather than a cache.

**Variants.** Put view-defining state in the route so a back navigation restores it: filters, sort, pagination, and the selected tab. Keep the previous screen's scroll position, and do not refetch unconditionally on focus — a broad `useFocusEffect` destroys the restored state and drains the battery. A pop should feel instant; a visible spinner on back is a regression.

## 6. The state taxonomy, applied to mobile

```mermaid
graph TD
    T1["Local UI state<br/>the open modal, the selected chip"] --> W1["useState in the owning component"]
    T2["Shared app state<br/>active workspace, theme, preferences"] --> W2["One declared store, or context when<br/>the set is small and stable"]
    T3["Server state<br/>jobs, orders, notifications"] --> W3["A cache-aware repository or a<br/>server-state library — never a mirror"]
    T4["URL state<br/>filters, sort, pagination, selected id"] --> W4["The route, which on mobile is the URL"]
    T5["Form state<br/>the draft being typed"] --> W5["Local, persisted, because it must<br/>survive a process kill"]
    BAD["View-defining state in component state"] -.->|"so a back navigation resets the filter"| T4
    BAD2["A screen that cannot render without in-memory<br/>data passed from the previous screen"] -.->|"so it cannot survive process death"| T4
    BAD3["Server state hand-rolled into useState<br/>with a synchronisation effect"] -.->|"no caching, no dedup, no cancellation"| T3
```

**What this represents.** The five kinds of state from `state-management.md` §3, with their mobile homes.

**Significant elements.** The four ownership questions apply verbatim — who owns it, why does it change, how does it change, what does it affect — and a variable that fails any of them is not state. On mobile the interesting difference is `T4` and `T5`: the route *is* the URL, and a draft must be persisted rather than held in a widget, because the OS will kill the process.

**Why the taxonomy matters here.** The three `BAD` annotations are the three recurring mobile defects. They are all the same defect — state in the wrong kind — and they all look like different bugs from the outside: a reset filter, a blank screen after a kill, a list that silently never refreshes.

**Variants.** React Native's specific traps are separate from state placement and worth listing: `View` is `display: flex; flex-direction: column` by default, style does not cascade, there are no CSS units, text must be inside `<Text>`, and `overflow` and `zIndex` behave per platform. React Native and Flutter share the state discipline with different vocabulary.

## 7. The permission request flow

```mermaid
stateDiagram-v2
    [*] --> explained: a screen states why the capability is needed
    explained --> prompted: asked in context, at the moment of use
    prompted --> granted
    prompted --> denied: ask again later, in the same context
    prompted --> blocked: never_ask_again, or iOS Do Not Allow
    granted --> fallbackIfNeeded: the feature runs
    denied --> fallback: the feature degrades to something usable
    blocked --> settings: openSettings is the only remaining path
    fallback --> revoked: the user revokes it in Settings
    granted --> revoked
    revoked --> blocked
    fallback --> [*]
    settings --> [*]
```

**What this represents.** The five outcomes a permission can have, and the designed state each one leads to.

**Significant elements.** The flow is not "ask, then use." It is justify in the UI first, ask in context at the moment of use, handle every outcome, provide a designed fallback, and provide a route back. `denied` is not `blocked`: one can be asked again in the same context, the other cannot, and `openSettings` becomes the only remaining path. `revoked` exists because a grant is not permanent — the user can revoke it in Settings after the app has been running.

**Why the flow is a state machine.** A permission prompt with no context is a denial. A wall of prompts on cold launch, before the user has reached any feature, is the failure this diagram prevents — never prompt on cold start, never prompt for a second permission until the first has been answered. A denied state designed as an error leaves a user who declines stuck.

**Variants.** iOS prompts once and then routes to Settings; Android prompts twice and then reports `never_ask_again`. Biometrics are an authentication convenience, not an authorization boundary: the server re-authorises anything sensitive, and never set `disableDeviceFallback` without a stated reason and a recovery path. Background location is a Level 3 privacy trade-off requiring the Owner's approval and a retention and deletion policy. Deep links are an input surface: validate every parameter and never let a URL decide an authorization outcome.

## 9. Failure modes

- **Assuming the React Native tree is a web React tree.** The JS/native boundary is where the cost is.
- **Reading the old-vs-new architecture diagram as a choice you have made.** Your project's version decides it.
- **Skipping conflict resolution in the sync sequence** because the happy path has none. It is a UX decision that must be made explicitly.
- **Treating the permission state machine as exhaustive.** Restricted and revoked are distinct from denied.
- **Restoring navigation state into a record that no longer exists.** The diagram shows the trap; landing on a designed state is the requirement.
- **Compressing the desktop layout** and calling the result a mobile design.

## 10. Related documents

| Document | Relationship |
|---|---|
| `skills/frontend/references/state-management.md` | The state contract; §3.2 URL state and §4 React rules apply verbatim |
| `skills/mobile-development/references/react-native.md` | §1 the two architectures, §5 the ScrollView trap, §7 the boundary rules |
| `skills/mobile-development/references/navigation.md` | §1 the four patterns, §3 route as URL, §5 process death, §6 back-stack data |
| `skills/mobile-development/references/offline-first.md` | §5 the outbox, §3 sync strategies, §4 conflict UX, §6 optimistic rollback |
| `skills/mobile-development/references/native-capabilities.md` | §1 the permission model, §5 biometrics, §6 secure storage, §10 platform differences |
| `skills/frontend/references/react.md` | The component model, hooks, and effects — shared unchanged |
| `RULEBOOK/SECURITY.md` | §4 deep-link params and untrusted input; §14 transport and cleartext |
| `RULEBOOK/COMMUNICATION.md` §5 | The rule that governs every diagram in this file |