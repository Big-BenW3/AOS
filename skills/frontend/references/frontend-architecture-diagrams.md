# Frontend Architecture Diagrams

Diagrams for the shapes `component-architecture.md`, `react.md`, `nextjs.md`, `state-management.md`, and `performance.md` describe in prose. Each diagram is a claim about where a responsibility lives or where a cost lands; check it against the code.

## 1. How to read these diagrams

**They are checkable claims.** Every box here is a component, a boundary, or a cost you can find in the source. If the diagram says state belongs at the lowest common owner and in your tree it lives two levels above the only component that reads it, the diagram just found a defect.

**The level of abstraction.** Component structure, data flow, the server/client boundary, state placement, the render cycle, and the performance path. The diagrams show ownership and coupling. They do not show routes, design tokens, or animation timing — those belong to `nextjs.md`, `skills/design/`, and `skills/animations/`.

**What is deliberately omitted.** No framework-specific folder names beyond the illustrative ones, no CSS architecture, no accessibility tree. Omission is not a claim that these do not matter; it is a claim that the question the diagram answers does not need them.

**When the diagram and the code disagree.** The diagram is the claim, so it is wrong — but only after the code has been read. Fix the diagram, then record why the code diverges: a boundary that is crossed for one caller is a boundary someone drew wrong, and a boundary crossed for many callers is a boundary that was never real. Both are findings worth one line in the report, not silent edits to the picture.

**Conventions.**

| Mark | Meaning |
|---|---|
| Subgraph | A belonging boundary — who may import whom |
| Solid arrow | Data flowing down, or a synchronous call |
| Dashed arrow | An event flowing up, or a defect path |
| `{ }` diamond | A decision gate with one correct answer |
| The wall between subgraphs | A boundary that is enforced, not conventional |

## 2. The component hierarchy and its coupling boundary

```mermaid
graph TB
    subgraph "ui — primitives, no business knowledge"
        U1["Button"]
        U2["Input"]
        U3["Dialog"]
        U4["CardSurface"]
    end
    subgraph "layout — structural chrome"
        L1["AppShell"]
        L2["Sidebar"]
        L3["Navigation"]
    end
    subgraph "features — domain behaviour, one folder per domain"
        F1["authentication"]
        F2["dashboard"]
        F3["payments"]
    end
    L1 --> U1
    L1 --> U3
    L3 --> U1
    F3 --> U4
    F3 --> U2
    F2 --> L1
    F1 --> U1
    RULE["Coupling rule: features may compose primitives.<br/>Primitives never know features exist."] -.-> U1
    BAD["variant = purchase-cta on a Button:<br/>a feature component wearing a primitive's name"] -.-> U1
```

**What this represents.** The three-tier ownership rule, and the direction coupling is allowed to run.

**Significant elements.** `ui/` contains primitives with no business knowledge: a `Button` that takes a label and an `onClick`, never a `variant` that names a domain concept. `layout/` is structural chrome that persists across navigation. `features/` owns domain behaviour, and its folder boundaries mirror the product's domains so a change to one domain touches one folder. Every arrow points downward; none points up.

**Why the design makes sense.** A primitive that knows a feature must change whenever the feature changes, which is the definition of coupling in the wrong direction. The tell is the prop list: when a component needs a prop to distinguish its callers, the abstraction has already failed — the thing being parameterised is the component's identity. Four components that read as four things beat one component that reads as nine flags.

**Variants.** Colocation beats nearest-fit: a component with exactly one caller belongs in that feature, and is promoted to `ui/` only when a second real caller appears. Extraction for comprehension is always available; generalisation requires a second case. Shared primitives are legitimate when they own only genuinely shared visual behaviour — the surface, the padding, the focus ring — and not a domain concept.

## 3. React data flow

```mermaid
graph TB
    subgraph "Parent — the lowest common owner"
        S["useState: one named owner, one update mechanism"]
        D["Derived: fullName = f(firstName, lastName)"]
    end
    S -->|"props down, read-only"| C1["Child A"]
    S -->|"props down"| C2["Child B"]
    C1 -->|"events up: onSelect"| S
    C2 -->|"events up"| S
    D -.->|"computed during render, never stored"| C1
    X["A module-scoped mutable object<br/>the child reaching upward"] -.->|"breaks"| C1
    L["Lifting state two levels too high<br/>for a possible future caller"] -.->|"breaks"| S
```

**What this represents.** One-way data flow, and where the single owner of each value sits.

**Significant elements.** Data flows down through props; events flow up through callbacks. There is no two-way binding and no way to reach a parent's state from a child. The owner is the lowest common ancestor — lift only when multiple components genuinely need the same source of truth, and no further. Derived values are computed during render, not stored: if you can write `x = f(y, z)` with `y` and `z` already in scope, `x` is not state.

**Why the design makes sense.** Props are read-only because a component that writes to its props has introduced a second, hidden source of truth. State at the lowest common owner means a change to one feature cannot force a re-render of an unrelated subtree. Derived-not-stored removes an entire class of synchronisation defect: two values that must agree, kept in agreement by convention rather than by construction.

**Variants.** Hoist to a common ancestor only when two components both write it. Prefer `useReducer` when the transitions are related and complex and the illegal transitions are worth making unrepresentable — never for a single boolean. A ref is for values that must survive renders without causing them, not for state a render should have read.

**The re-render consequence.** A component re-renders when its own state changes, when its parent re-renders and it did not bail out, when its context value changes, or when a hook it uses forces one. React bails out only when the element is referentially identical, so passing a new object literal or inline arrow to a `memo`'d child defeats the memoisation above it. Fix identity at the level that owns it, and do not chase re-renders you have not measured: a re-render that produces a handful of elements is cheaper than the `useCallback` it takes to prevent.

## 4. The Next.js server/client boundary

```mermaid
graph TB
    subgraph "Server Component — the default for every file in app/"
        SP["await, read the database, use secrets,<br/>render DOM, no bundle cost"]
    end
    SP -->|"plain data only:<br/>strings, numbers, booleans, plain objects,<br/>arrays, Date, Map, Set, typed arrays"| CC
    subgraph "Client Component — behind a use client directive"
        CC["useState, useEffect, event handlers, refs,<br/>browser APIs, client context providers"]
    end
    BAD["Functions, class instances with methods,<br/>Prisma models with getters"] -.->|"fails at the boundary"| CC
    WALL["The directive is a wall, not a marker:<br/>everything imported below it joins the client graph"] -.-> CC
    LEAF["The correct shape: a server component that fetches,<br/>passing data to a small client component<br/>that owns the interaction"] -.-> CC
```

**What this represents.** What may cross the `"use client"` boundary and what may not.

**Significant elements.** A Server Component may `await`, read the database, use secrets, and render DOM; it may not use `useState`, `useEffect`, event handlers, refs, or browser APIs. A Client Component may do all of that; it may not `await` a server resource, touch the database directly, or read a secret. Only plain data crosses — the boundary serialises, and a getter-backed model object fails there.

**Why the design makes sense.** The directive marks a bundle boundary, and everything below it inherits it. Putting `"use client"` at the top of a page drags the table, the formatters, and the sidebar into the client graph, and the fix is a one-line move to the file that actually needs it. Keeping the boundary at the leaf means the page and its list of 300 products never enter the client bundle.

**Variants.** Never add the directive to a layout or to the root layout to make a hook work in a child — move the interactive part into its own module. Do not fetch in `useEffect` because `fetch` is familiar: a client fetch starts after hydration, ships the data-fetching and error state machines, requires a request waterfall, and cannot use a server secret. Server-rendered data is not client state; it arrives as props.

## 5. The state taxonomy

```mermaid
graph TD
    T1["Local UI state<br/>modal open, active tab, hover"] --> W1["useState in the owning component"]
    T2["Shared app state<br/>active workspace, theme, preferences"] --> W2["One declared store, or context when<br/>the set is small and stable"]
    T3["Server state<br/>profiles, orders, notifications"] --> W3["A data-fetching or server-state mechanism<br/>never a hand-built mirror"]
    T4["URL state<br/>search query, filters, sort, selected id"] --> W4["The URL, read as the single source<br/>never mirrored into component state"]
    T5["Form state<br/>values, validation, touched, submission"] --> W5["Local state for simple forms; a form library<br/>when it removes real complexity"]
    T3 -->|"a useState plus useEffect mirror"| BAD["No caching, no dedup, no cancellation,<br/>and a race where the slower response wins"]
    T2 -->|"one context holding everything"| BAD2["Every consumer re-renders on any change,<br/>regardless of depth"]
    T4 -->|"kept only in component state"| BAD3["Not shareable, not bookmarkable,<br/>and the back button loses it"]
```

**What this represents.** Five kinds of state, and the one place each belongs.

**Significant elements.** The five fail differently and therefore have five homes. Local UI state dies with the component. Shared app state is client-owned and needs one declared owner. Server state is owned by the backend and a hand-built mirror of it is the single most costly category error. URL state must be readable from the URL as the single source, not copied into state. Form state is local unless real cross-field or async validation justifies a library.

**Why the taxonomy matters.** Using the wrong kind is the root of most frontend architecture problems — usually a global store holding server data, or a URL-less filter that breaks the back button. Four questions apply to every state variable: who owns it, why does it change, how does it change, what does it affect. A variable that fails any of them is not state.

**Variants.** On React Native the taxonomy is unchanged and the route *is* the URL (`skills/mobile-development/references/navigation.md` §3). Split context by change frequency: theme and locale change rarely, unread counts change constantly, and they are different contexts.

## 6. The render-and-commit cycle, and the effect gates

```mermaid
graph LR
    subgraph "The cycle"
        R["Render<br/>pure: props and state in, elements out"] --> REC["Reconcile<br/>diff against the previous element tree"]
        REC --> COM["Commit<br/>the minimum set of DOM operations"]
        COM --> E["Effects<br/>after paint: subscriptions, non-React<br/>widgets, measurement, logging"]
        E --> R
    end
    Q["A value needs to change"] --> G1{"Can render compute it<br/>from props and state?"}
    G1 -->|"yes"| R
    G1 -->|"no"| G2{"Did a user action cause it?"}
    G2 -->|"yes"| HND["The event handler"]
    G2 -->|"no"| G3{"External: a subscription, a non-React widget,<br/>or a DOM measurement?"}
    G3 -->|"yes"| E
    G3 -->|"no"| NOTH["Nothing — re-examine the requirement"]
    CLEAN["Every effect that subscribes, times, fetches,<br/>or observes has a cleanup"] -.-> E
```

**What this represents.** What React does on every state change, and the three gates that decide whether an effect is warranted at all.

**Significant elements.** `Render` is a pure function: no mutation of module-level values, no clock, no randomness, no fetch. `Reconcile` applies the minimum DOM operations, and identity is the component's job — a `key` that is stable across reorder is what keeps state attached to the right row. `Commit` is when the DOM is mutated. `Effects` run after paint and are a bridge to something outside React, not a lifecycle method and not a place to keep values in sync.

**Why the gates are ordered this way.** An effect that computes what render could compute produces one stale frame per update and a re-render to produce a value render already had. An effect that does what an event handler should do fires at the wrong time and cannot be cancelled. Only what genuinely reaches outside React survives both gates — and the dependency array is then a declaration, not a tuning knob: omitting a value closes over a stale one, and a lint exception hides it rather than fixing it.

**Variants.** `useLayoutEffect` fires before paint, so it blocks the first frame; use it only to read layout and prevent a visible flash, and guard it in a component that may render on the server. Concurrent primitives — `startTransition`, `useDeferredValue`, `Suspense` — let a non-urgent update lag behind an urgent one; never wrap a keystroke, a navigation, or a delete confirmation in a transition. Strict Mode's double-invoke is deliberate: remove the impurity, not Strict Mode.

## 7. The performance path

```mermaid
graph LR
    M["Measure<br/>field data at p75, real content, logged-in state"] --> B["State a budget<br/>a number per route, enforced in the build"]
    B --> F["Name the cause"]
    F --> F1["LCP: server response, render-blocking<br/>resources, image weight, font swap"]
    F --> F2["INP: long tasks, expensive renders,<br/>hydration cost, third-party scripts"]
    F --> F3["CLS: images without dimensions,<br/>injected banners, late font swaps"]
    F1 --> C["Change exactly one thing"]
    F2 --> C
    F3 --> C
    C --> RE["Re-measure and attribute it,<br/>or revert it"]
    RE --> M
    C -.->|"where the cost lands:<br/>layout, then paint, then composite"| COST["Composite-only properties<br/>are the cheapest to move"]
    RE -.->|"no measurement"| FAIL["An unmeasured optimisation<br/>is a guess with a comment"]
```

**What this represents.** The loop every performance change runs through, and the three metrics that need different fixes.

**Significant elements.** `Measure` precedes everything, at p75, with real content — a `localhost` build with an empty state optimises for a page that does not exist. `B` makes the budget a gate rather than a wiki page: a build that regresses the bundle fails. The three metrics fail for different reasons and are fixed in different places. `C` is singular because two changes in one commit are neither attributable nor separately revertible.

**Why the loop closes.** An optimisation that cannot be attributed cannot be defended, and one that was never measured cannot be reverted. The tools answer different questions: Lighthouse finds the resource, the Performance panel finds the frame, the React Profiler finds the component. Using one to answer another's question is how "remove the `useMemo`" becomes the fix for a 4 MB hero image.

**The three numbers, and where each budget is lost.**

| Metric | What it measures | Good | Where the budget goes |
|---|---|---|---|
| **LCP** | When the largest visible element finishes | ≤ 2.5 s | Server response, render-blocking resources, image weight, font swap, client-side rendering |
| **INP** | Input to the next painted frame | ≤ 200 ms | Long tasks on the main thread, expensive renders, hydration cost, third-party scripts |
| **CLS** | Unexpected layout movement | ≤ 0.1 | Images without dimensions, injected banners, late font swaps, content above lazy placeholders |

LCP is about when content appears, INP about when a click responds, CLS about whether the page moved under the cursor. Report them as percentiles, not averages: the average user is not who you are optimising for.

**Variants.** Prefer the cheapest fix that addresses the measured cause: reserve space with `aspect-ratio` before reaching for a placeholder, drop below-the-fold code out of the initial bundle before optimising what remains, and remove motion before tuning it — removing motion is the cheapest optimisation available. Layout and paint costs are browser work; composite costs are cheap, which is why `transform` and `opacity` animate well and `top` and `margin` do not.

## 8. Error boundaries and blast radius

```mermaid
graph TB
    ROOT["Root layout"] --> B1["Error boundary above the route"]
    ROOT --> B2["Error boundary below the route, around one widget"]
    B1 --> S1["Route content"]
    B2 --> S2["An independently-failing widget:<br/>a chart, a feed, a third-party embed"]
    B1 -.->|"a boundary around the whole app turns<br/>every defect into a full-page outage"| BAD["One boundary for everything"]
    B2 -.->|"place it as low as it goes<br/>while still covering the widget"| OK["The correct shape"]
    B1 -.->|"reset on navigation, or a user who clicks<br/>retry stays on the error screen"| RESET["A key derived from the location"]
```

**What this represents.** Where a render error is caught, and therefore how far the damage spreads.

**Significant elements.** An error boundary catches errors thrown during render, in lifecycle methods, and in constructors of the subtree below it. It does **not** catch errors in event handlers, in asynchronous code, or in server-rendered markup — those need their own handling. Every route and every independently-failing widget has one above it, with a designed fallback that has a recovery action, not `Something went wrong`.

**Why the placement matters.** Without a boundary below the route, one component defect unmounts the whole tree and the user sees a blank page. With a boundary only above the whole app, every defect is a full-page outage and the fallback tells the user nothing about what actually failed. The reset path is the part that gets forgotten: a boundary that does not reset on navigation traps the user on the error screen after they have fixed their input.

**Variants.** The boundary remains a class component (or a library implementing the same contract); there is no hook equivalent in React 19 — verify against the installed version before assuming otherwise. In a Next.js App Router app, `error.tsx` is the file-based form of this boundary for the segment, and it is a Client Component by necessity.

## 10. Failure modes

- **Reading the component hierarchy as a folder mandate.** It is a responsibility split; the folder follows the project.
- **Mistaking "derived, not stored" for "compute it inline every render."** Memoise when the computation is expensive, not when it is convenient.
- **Treating the `"use client"` wall as a style choice.** Everything below the boundary ships to the browser.
- **Using the state taxonomy as a checklist rather than a diagnosis.** The three defect paths matter more than the five boxes.
- **Reading the render cycle as a reason to add an effect.** The three gates exist to prevent that.
- **Expecting the measurement loop to name the cause.** It does not; the loop does.

## 11. Related documents

| Document | Relationship |
|---|---|
| `skills/frontend/references/component-architecture.md` | §7 the three tiers and §5 the extraction test, in §2 |
| `skills/frontend/references/react.md` | §3 one-way data flow, §6 the effect gates, §13 Strict Mode |
| `skills/frontend/references/nextjs.md` | §2 the server/client wall and the propagation cost, in §4 |
| `skills/frontend/references/state-management.md` | §3 the five kinds of state and where each belongs, in §5 |
| `skills/frontend/references/performance.md` | §1 measure first, §2 the vitals, §8 long tasks, in §7 |
| `skills/mobile-development/references/navigation.md` | §3 the route is the URL on mobile — the same state taxonomy |
| `skills/3d-development/references/react-three-fiber.md` | §9 the client boundary when the tree renders to WebGL |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §6 | Stage 5 — the design must be something you can argue with |
| `RULEBOOK/COMMUNICATION.md` §5 | The rule that governs every diagram in this file |