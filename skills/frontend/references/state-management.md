# State Management Discipline

State is the most expensive thing in a frontend. Every state variable is a promise that two things must be kept in agreement, and every extra one is a place where a bug can live. This document defines when state is justified, what kind it should be, and where it belongs.

This is a mandatory standard for `skills/frontend`, `skills/mobile-development` (React Native and Flutter), and any component that holds values across renders.

## 1. The governing rule

> **Do not use a state-management mechanism simply because a framework provides one. Every state variable must have a clear responsibility.**

Ask of every `useState`, `signal`, `BehaviorSubject`, or store field:

- **Who owns it?** One named owner. If two components both write it, it is not local state — it is shared state that has no declared home.
- **Why does it change?** A user action, a server response, or a timer. If nothing ever changes it, it is a constant.
- **How does it change?** One mechanism, ideally one function. If the change rule is scattered, the invariant is not real.
- **What does it affect?** Something observable. State that never reaches the interface or a side effect is dead weight.

A variable that fails any of these four questions should not be state.

## 2. Do not create state for

State represents information that genuinely must persist between renders or interactions. It does **not** represent:

| Do not store | Because | Store instead |
|---|---|---|
| Static values | Nothing changes them | A constant |
| Values derived from props or other state | They are computed | A derived expression |
| Values that can be derived from existing state | Duplicate source of truth | Compute during render |
| Values only needed temporarily inside a function | They die with the call | A local variable |
| Duplicate representations of the same data | Two copies drift apart | One canonical form |
| Values that are never updated | Not state | A constant |
| Values that never affect behaviour | Dead code | Nothing |

### 2.1 Derived state — the bad pattern

This is the most common state defect in real code. The component stores a value that can be computed, then synchronises it with an effect, so that two pieces of state must agree on every render.

```tsx
function UserProfile() {
  const [firstName, setFirstName] = useState("Ben");
  const [lastName, setLastName] = useState("Okafor");
  const [fullName, setFullName] = useState("Ben Okafor");

  const [isValid, setIsValid] = useState(true);

  useEffect(() => {
    setFullName(`${firstName} ${lastName}`);
    setIsValid(
      firstName.length > 0 && lastName.length > 0
    );
  }, [firstName, lastName]);

  return <h1>{fullName}</h1>;
}
```

What is wrong here:

- **`fullName` is derived.** It has exactly one correct value given `firstName` and `lastName`. Storing it creates a second source of truth.
- **`isValid` is derived.** Same problem.
- **The effect runs after render.** So there is one frame where the displayed name is stale — a visible flicker on any fast-following keystroke.
- **Two synchronisation points.** Every change to `firstName` must be matched by a change to two other values. The invariant is maintained by convention, not by construction.
- **`setState` inside `useEffect`** with a dependency array is the classic "you might not need an effect" case. It re-renders the component to produce a value that could have been computed during the original render.

### 2.2 The correct version

```tsx
function UserProfile() {
  const [firstName, setFirstName] = useState("Ben");
  const [lastName, setLastName] = useState("Okafor");

  const fullName = `${firstName} ${lastName}`.trim();

  const isValid =
    firstName.trim().length > 0 &&
    lastName.trim().length > 0;

  return <h1>{fullName}</h1>;
}
```

Two pieces of state, one source of truth each, no effect, no synchronisation, no stale frame. `fullName` and `isValid` are recomputed on every render and are always correct by construction. The `.trim()` matters: the original version derived an invalid name with trailing whitespace and then declared it valid.

**The test:** if you can write `x = f(y, z)` where `y` and `z` are already in scope, `x` is not state.

### 2.3 Never-updated state

```tsx
// Bad: a variable that is never updated is a constant pretending to be state
const [selectedTab, setSelectedTab] = useState("overview");
```

If `setSelectedTab` is never called, `selectedTab` is a constant. Write `const selectedTab = "overview"`. If it *will* be updated later but is not yet, that is speculative generality — see `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3.

If it genuinely will never change but is semantically a setting rather than a literal, promote it to a constant or a prop. Either way, remove the setter or the linter and the next reader will assume an update path exists.

## 3. Selecting the correct kind of state

State is not one thing. Using the wrong kind is the root of most frontend architecture problems — usually a global store holding server data, or a URL-less filter that breaks the back button.

| Kind | What it is | Examples | Where it belongs |
|---|---|---|---|
| **Local UI state** | Component-level interaction detail | Modal open, dropdown selection, active tab, expanded accordion, hover | `useState`/`signal` in the owning component |
| **Shared app state** | Client-owned state that distant components both need | Active workspace, cart, user preferences, theme | A single declared store, or context if the set is small and stable |
| **Server state** | Data owned by the backend | Profiles, orders, notifications, transaction history | A data-fetching / server-state mechanism — never a hand-built mirror |
| **URL state** | State that should be shareable, bookmarkable, and survive navigation | Search query, filters, sort, pagination, selected resource ID | The URL, synchronised deliberately |
| **Form state** | Values, validation results, touched fields, submission status | Any form | Local state for simple forms; a form library when it removes real complexity |

### 3.1 Server state is not app state

The single most costly category error. Manually reproducing a server-state system with several independent variables produces a stale, uncacheable, un-invalidatable copy of data the server already owns:

```tsx
// Bad: a hand-rolled server-state system
const [user, setUser] = useState<User | null>(null);
const [loading, setLoading] = useState(false);
const [error, setError] = useState<string | null>(null);
const [fetchedAt, setFetchedAt] = useState<number | null>(null);

useEffect(() => {
  setLoading(true);
  fetch(`/api/users/${id}`)
    .then((r) => r.json())
    .then((u) => { setUser(u); setFetchedAt(Date.now()); })
    .catch((e) => setError(String(e)))
    .finally(() => setLoading(false));
}, [id]);
```

This has no caching, no deduplication, no revalidation, no request cancellation, and a race condition: if `id` changes twice quickly, the slower response can arrive last and win. Every one of these is something a server-state mechanism already solves, correctly, with cancellation and cache keys.

Use the framework's data fetching, or a dedicated server-state library. Reserve hand-rolled state for state that is genuinely client-owned.

### 3.2 URL state is state too

Filters and searches that live only in component state are not shareable, not bookmarkable, and break the back button. If a user would reasonably expect to paste a URL to a colleague and see the same view, the state belongs in the URL — with the component reading it from there as the single source of truth, not mirroring it.

### 3.3 Form state

Simple forms need one state object (or a few values) plus a submit flag. Introduce a form library when the form has real cross-field validation, dynamic field sets, or async validation that a library genuinely handles better. A single-name-and-email form does not need one.

## 4. React-specific standards

Understanding `useState`, `useReducer`, `useContext`, custom hooks, state lifting, controlled and uncontrolled components, derived values, state preservation and reset, server state, and rendering behaviour.

### 4.1 The rules

1. **Use `useState` for genuinely changing local state.** One value, one owner.
2. **Use `useReducer` when multiple related transitions benefit from centralized transition logic** — not as a default.
3. **Use Context for appropriate shared dependencies or state, not as a default global state manager.** Context is dependency injection with a React-shaped API. It re-renders every consumer on every value change, which makes it a poor fit for high-frequency updates.
4. **Consider a dedicated state-management library only when actual complexity warrants it.** See §3.1 and `skills/product-engineering/references/technology-selection.md`.
5. **Do not use effects to calculate values that can be derived during rendering.** See §2.1.
6. **Do not use effects as a substitute for event handlers.** A `useEffect` that responds to a user action should be the handler for that action.
7. **Avoid copying props into state** unless there is a deliberate need for an independent editable snapshot. A prop copied into state is a second source of truth by construction.
8. **Keep state as close as practical to the components that own it.** Hoist only to a common ancestor.
9. **Lift state only when multiple components genuinely need the same source of truth.** Lifting "for later" is speculative.
10. **Keep mutually dependent states consistent.** If two values must agree, either derive one from the other or store a single object that cannot disagree.

### 4.2 When `useReducer` is the right choice

Consider a reducer when the transitions are **related and complex** — when the interesting logic is *how* state moves, not *what* the state is.

A multi-step checkout has several transitions:

- Shipping information submitted
- Payment method selected
- Payment processing
- Payment successful
- Payment failed

A reducer makes these transitions explicit, testable in isolation, and enforceable: an illegal transition (`PAYMENT_SUCCESSFUL` before `PAYMENT_PROCESSING`) becomes an impossible state rather than a bug to reproduce. The transition table *is* the business rule, written once.

**Do not replace a simple boolean with a reducer.** `const [open, setOpen] = useState(false)` does not become better with a reducer; it becomes longer. The threshold is: can you enumerate the legal transitions and their guards, and is that enumeration genuinely complex?

```tsx
type CheckoutState =
  | { step: "shipping" }
  | { step: "payment"; method?: PaymentMethod }
  | { step: "processing"; method: PaymentMethod }
  | { step: "done"; orderId: string }
  | { step: "failed"; reason: string };

type CheckoutEvent =
  | { type: "shipping_submitted" }
  | { type: "method_selected"; method: PaymentMethod }
  | { type: "payment_started" }
  | { type: "payment_succeeded"; orderId: string }
  | { type: "payment_failed"; reason: string };
```

The discriminated union makes illegal states unrepresentable — `payment_started` with no method is a type error, not a runtime bug.

### 4.3 Controlled and uncontrolled

Prefer controlled components when the value participates in validation or derivation. Prefer uncontrolled (with a ref or a default) for large forms where per-keystroke re-rendering is the actual cost — that is a measured performance decision, not a convenience one.

## 5. Next.js: server and client responsibilities

A Next.js application is not a React application with a router bolted on. Treating it that way is the commonest source of unnecessary client bundles and unnecessary effects.

**By default, use Server Components** for work that can be performed on the server, including suitable data access and rendering.

**Introduce Client Components when interactivity, browser APIs, event handlers, or client-side state are genuinely required.**

Rules:

- **Keep client boundaries narrow.** Do not add `"use client"` to a whole application because one small component needs interactivity — that directive marks a boundary that everything below it inherits.
- **Do not fetch everything in `useEffect` simply because `fetch` is familiar.** Evaluate the framework's server-side data fetching, caching, streaming, and navigation capabilities first. Server-rendered data is not client state and does not need client state.
- **Server state fetched on the server is not app state.** It arrives as props.
- **Client components that hold state should be leaf-level.** The common shape: a server component that fetches, passing data to a small client component that owns the interaction.

## 6. React Native, Flutter, and other platforms

These requirements apply unchanged to React Native and to Flutter. The vocabulary differs; the discipline does not.

| Platform | Local | Shared | Server state |
|---|---|---|---|
| React / React Native | `useState` / `useReducer` | Context or a store | The platform's data-fetching layer or a server-state library |
| Flutter | `StatefulWidget` + `setState` ( narrowly ), `ValueNotifier` / `ChangeNotifier` / `StateNotifier` | An inherited widget or a declared provider | The platform's async data layer |

Platform-specific detail lives in `skills/mobile-development/references/react-native.md` and `skills/mobile-development/references/flutter.md`. Cross-reference `skills/dart-engineering/references/streams-and-isolates.md` for Flutter's stream-based state.

## 7. State review checklist

Answer for every state variable in the change:

- [ ] One named owner exists.
- [ ] Something actually changes it (or it is a constant and has been made one).
- [ ] The update mechanism is single and clear.
- [ ] It affects something observable.
- [ ] It is **not** derivable from props or other state (no duplicated source of truth).
- [ ] It is **not** a mirror of server data.
- [ ] It is **not** state that belongs in the URL.
- [ ] If it must remain consistent with another value, either one is derived or they are one object.
- [ ] No `useEffect` exists to compute a value that render could compute.
- [ ] No `useEffect` exists to do what an event handler should do.
- [ ] The value lives as close to its consumer as possible.
- [ ] The provider does not exist "in case something else needs it."

## 8. Failure modes

- **Derived value stored in state and synchronised with an effect** — the commonest state defect. Two sources of truth, one stale frame, and a re-render to produce a value render could have computed.
- **State that is never updated** — a constant pretending to be dynamic, with a setter the next reader assumes works.
- **Props copied into state** — a second source of truth by construction.
- **A hand-rolled server-state system** — no caching, no deduplication, no cancellation, and a race where the slower response wins.
- **Filters that live only in component state** — not shareable, not bookmarkable, and the back button loses them.
- **Context used as a global store** — every consumer re-renders on every value change.
- **`"use client"` on a whole subtree** for one interactive leaf.
- **An effect doing what an event handler should do**, or computing what render could compute.
- **A reducer for a single boolean** — the right structure at the wrong scale.
- **A provider added "in case something else needs it."**

## 9. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.5 explicitness, §2.9 consistency, §3 anti-overengineering |
| `RULEBOOK/CODE-QUALITY.md` | §4.1 functions and control flow; §5 bloated code |
| `skills/frontend/references/component-architecture.md` | Where state and components meet |
| `skills/frontend/references/react.md`, `nextjs.md` | Framework mechanics |
| `skills/dart-engineering/references/streams-and-isolates.md` | Flutter's stream-based equivalent |
| `skills/product-engineering/references/technology-selection.md` | When a state library is justified |