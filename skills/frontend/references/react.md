# React

React is a rendering library with one idea at its centre: **a component is a function of props and state, not a lifecycle object.** Everything in this document follows from that sentence. Reconciliation, hooks, effects, context, and the concurrent primitives exist to answer one question — given this description of the interface, what is the smallest set of DOM operations that makes the screen match it?

Read this alongside `state-management.md`, which owns *what* state is and where it belongs. This document owns *what React does* when state changes.

Reference: https://react.dev/learn · https://react.dev/reference/react · https://react.dev/learn/you-might-not-need-an-effect

## 1. The component model

A component is a pure function: `(props, state) => UI`. It receives inputs, it returns a description of what should be on screen, and it does not mutate the inputs.

Three consequences that are load-bearing:

1. **Props are read-only.** A component that writes to its props has introduced a second, hidden source of truth. See `state-management.md` §4 (avoid copying props into state).
2. **Render must be pure.** No mutations of module-level values, no `Date.now()`, no `Math.random()`, no `fetch()` during render. A render that is not pure cannot be replayed, which breaks every concurrent feature and every strict-mode double-invoke.
3. **Identity is the component's job, not React's.** When a component returns different element types for the same position, React unmounts the old subtree and mounts a new one. That is not a bug; it is the rule.

```tsx
// Bad: two render impurities and a hidden input mutation
let renderCount = 0;

function Cart({ items, onTotal }) {
  renderCount += 1;                                   // shared mutable state
  const total = items.reduce((n, i) => n + i.qty, 0);  // fine
  onTotal(total);                                     // side effect during render
  return <div>{total}</div>;
}
```

The fix is not "stop calling `onTotal`" — it is to recognise that a render whose result is needed elsewhere belongs in the parent that owns the value, or in an effect that reports it after commit. In this case `total` is derived and belongs to whoever owns `items` (`state-management.md` §2.1).

## 2. Rendering and reconciliation

React keeps a tree of elements and a tree of fibres. On a state change it re-renders the affected components, produces a new element tree, diffs it against the previous one, and applies the minimum DOM operations. Three rules govern the diff:

| Situation | Result |
|---|---|
| Same type, same position | React updates props in place; component state and DOM node survive |
| Different type, same position | Unmount the old subtree, mount a new one; all state is lost |
| Same type at a different position (by key) | Move; state survives |

**Never rely on position.** Where a list of the same component type can reorder, the element must carry a `key` that is stable across reorder. This is the single most common rendering defect in real React code, and it produces exactly the symptom that makes it hard to diagnose: state appears on the wrong row.

```tsx
// Bad: index keys. Delete row 0 and every row below inherits the wrong state.
{rows.map((row, i) => <EditableRow key={i} row={row} />)}

// Good: identity keys. The row's state follows the row.
{rows.map((row) => <EditableRow key={row.id} row={row} />)}
```

Index keys are correct only when the list is static, never reordered, never filtered, and never appended to at the front — which is to say, almost never. Prefer a domain id. If the items genuinely have no id, generate one when the data enters the component (`useState(() => items.map(withTempId))`) rather than deriving it from position.

## 3. One-way data flow

Data flows down through props; events flow up through callbacks. There is no two-way binding, and there is no way to reach a parent's state from a child.

This is why the shared-state conversation in `state-management.md` ends in the same place every time: the question is not "how does the child write to the parent" but "where does this value live so that its one owner can pass it down and collect events up." Lift state to the closest common ancestor, and no further (`state-management.md` §4.1 rule 8).

```tsx
// Bad: the child reaches upward through a module-scoped mutable object.
let activeTab = "overview";
function TabButton({ id }) {
  return <button onClick={() => { activeTab = id; }}>{id}</button>;
}

// Good: the parent owns the value, the child reports the intent.
function Tabs({ initial = "overview" }) {
  const [active, setActive] = useState(initial);
  return (
    <div role="tablist">
      {["overview", "billing"].map((id) => (
        <TabButton key={id} id={id} active={active === id} onSelect={setActive} />
      ))}
    </div>
  );
}
```

## 4. When React re-renders

A component re-renders when one of four things happens:

1. Its own state changes (`useState`, `useReducer` setter called with a new value).
2. Its parent re-renders and it did not bail out.
3. Its context value changes (every consumer, regardless of depth).
4. A hook it uses forces a re-render (store subscriptions, `useSyncExternalStore`).

React bails out of a child re-render only when the element is referentially identical (`React.memo`, or the same element object). Otherwise parent render ⇒ child render. This is the fact engineers most often get wrong: **passing a new object literal or inline arrow to a child defeats every memoisation above it.**

```tsx
const Row = memo(function Row({ item, onSave }) {
  return <button onClick={() => onSave(item.id)}>Save</button>;
});

function List({ items, onSave }) {
  return items.map((item) => (
    // Bad: new function identity on every List render → Row never bails out.
    <Row key={item.id} item={item} onSave={(id) => onSave(id)} />
  ));
}
```

Fix it at the level that owns the identity — stabilise the handler in `List` (`useCallback`) or stop recreating the callback at the child (`onSave={onSave}` and call `props.onSave(item.id)`).

**Do not chase re-renders you have not measured.** A re-render that produces a handful of elements is cheaper than the `useCallback` it takes to prevent. Reach for the profiler (`performance.md` §7) and count the commits before adding memoisation.

## 5. `memo`, `useMemo`, and `useCallback`

All three do one thing: preserve referential identity across renders. They are not caching. They are not "making React faster." Each has a real cost and a narrow payoff.

| Hook | Preserves | Use when | Do not use when |
|---|---|---|---|
| `memo` | Component element identity | The component is expensive to render **and** its props are stable | Props change every render anyway (the comparison then costs more than it saves) |
| `useMemo` | A computed value's identity | The computation is measurably expensive, or the value is a dependency of another hook | The computation is a string concat, a filter over 10 items, or an object literal |
| `useCallback` | A function's identity | The function is a dependency of an effect, a memo, or a `memo`'d child's props | The function is only used inside the same component's own JSX |

```tsx
// Wasteful: memoising a two-line computation. The hook call costs more than the work.
const label = useMemo(() => `${first} ${last}`.trim(), [first, last]);

// Wasteful: useCallback on a handler used only in this component's own button.
const handleClick = useCallback(() => setOpen(true), []);

// Earned: the computation is over 10k items and the result feeds a chart's dependency array.
const series = useMemo(() => bucketByDay(telemetry), [telemetry]);
```

Rule: **`useMemo`/`useCallback` require a stated reason** — a measured render cost, or a dependency contract that breaks without it. Write the reason in a comment if it is not obvious. Absent a reason, write the plain expression (CODE-QUALITY §5, ENGINEERING-PHILOSOPHY §2.11).

## 6. Effects, and the reasoning that governs them

An effect runs **after** the render is committed to the screen. It is a bridge to something outside React: a subscription, a non-React widget, a manual DOM measurement, an imperative browser API, a logging call. It is not a lifecycle method, and it is not a place to keep values in sync.

The governing reasoning (https://react.dev/learn/you-might-not-need-an-effect): **if a value can be computed from props and state, compute it during render.** If a change is caused by a user action, put it in the event handler. Only what remains is an effect.

| The need | The correct place |
|---|---|
| Derive a value | During render (`state-management.md` §2.2) |
| Respond to a click, submit, or keypress | The event handler |
| Reset state when a prop changes | A `key`, or derive from the prop |
| Fetch on mount | The framework's data layer, not an effect (`nextjs.md` §3) |
| Subscribe to an external store | `useSyncExternalStore`, or an effect with cleanup |
| Talk to a non-React widget | An effect with cleanup |
| Measure the DOM after paint | A layout effect, with cleanup |

```tsx
// Bad: an effect computing what render could compute.
// On every keystroke there is one frame where the displayed count is stale.
function CommentBox() {
  const [text, setText] = useState("");
  const [count, setCount] = useState(0);
  useEffect(() => setCount(text.length), [text]);
  return <p>{count} characters</p>;
}

// Good: derived during render, always correct, no extra commit.
function CommentBox() {
  const [text, setText] = useState("");
  const count = text.length;
  return <p>{count} characters</p>;
}
```

### 6.1 The dependency contract

The dependency array is a declaration, not a tuning knob. If a value read inside the effect is omitted, the effect closes over a stale value. Adding a lint exception to silence the warning does not fix the stale value; it hides it. The exhaustive-deps rule is correct in the overwhelming majority of cases — treat its output as a defect report.

Three ways to make the contract honest:

- **Move the value out.** If it is a function, define it inside the effect or the component that uses it, not above the tree.
- **Use the functional setter.** `setCount(c => c + 1)` removes `count` from the dependencies entirely.
- **Split the effect.** An effect doing three unrelated things has three dependency arrays and a lifecycle nobody can read. Split it into three effects with one purpose each.

```tsx
// Bad: suppression, and the stale-closure bug it hides.
useEffect(() => {
  const id = setInterval(() => setCount(count + 1), 1000);
  return () => clearInterval(id);
  // eslint-disable-next-line react-hooks/exhaustive-deps
}, []);

// Good: no dependency to go stale.
useEffect(() => {
  const id = setInterval(() => setCount((c) => c + 1), 1000);
  return () => clearInterval(id);
}, []);
```

### 6.2 Cleanup

Every effect that creates something must destroy it: subscription, timer, observer, listener, in-flight request. The cleanup runs before the next effect and on unmount. An effect without a cleanup where one is required is a leak with the shape of a growing listener list.

```tsx
useEffect(() => {
  const controller = new AbortController();
  fetch(`/api/orders/${id}`, { signal: controller.signal })
    .then((r) => r.json())
    .then(setOrder)
    .catch((err) => { if (err.name !== "AbortError") setError(err); });
  return () => controller.abort();        // cancels on unmount and on id change
}, [id]);
```

Note the `AbortError` guard: aborting is expected, and reporting it as a failure produces a visible error flash during normal navigation.

### 6.3 `useLayoutEffect` vs `useEffect`

`useLayoutEffect` fires synchronously after DOM mutation but before the browser paints. Use it only to read layout and prevent a visible flash — measuring an element, moving focus, synchronising a scroll position. It blocks paint, so anything slow in it delays the first frame. It also warns during server rendering; in a component that may render on the server, guard it or use `useEffect`.

## 7. Refs and the DOM

A ref is an escape hatch to a DOM node or a value that must survive renders without causing them. It is not state: mutating `ref.current` does not re-render, and reading it during render makes the component impure.

Legitimate uses: focus management, text selection, measuring elements, integrating a non-React library, holding an interval/timeout id, storing the "latest" value a stable callback needs.

In React 19, **function components can receive `ref` as a regular prop** and a **ref callback may return a cleanup function**. Both are version-dependent — verify against the installed React before using them.

```tsx
// Bad: a ref holding something that belongs in state.
const countRef = useRef(0);
countRef.current += 1;            // render mutates a ref → impure render

// Good: focus management, the textbook legitimate ref use.
function SearchInput({ autoFocus }) {
  const inputRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (autoFocus) inputRef.current?.focus();
  }, [autoFocus]);
  return <input ref={inputRef} type="search" aria-label="Search" />;
}
```

Do not use a ref to defeat the data-flow model. A child reaching into a parent's ref to change its behaviour is one-way data flow with extra steps — see §3.

## 8. Custom hooks

A custom hook is a function whose name starts with `use` and which may call hooks. Its purpose is **to name a piece of stateful logic so it can be reused and read.** Two rules, both absolute:

1. **Call hooks unconditionally, at the top level.** Never inside a condition, a loop, an early return, or a nested function. React relies on call order to associate state with a hook.
2. **One hook, one concern.** A `useUserAndCartAndTheme` hook is three hooks with a bad name.

Extract a hook when a piece of stateful logic has a second real caller, or when the host component's body is dominated by someone else's logic (`component-architecture.md` §2 — extraction for comprehension is always available).

```tsx
// Good: one concern, one name, and the dependency array states what it synchronises.
function useMediaQuery(query: string) {
  const [matches, setMatches] = useState(() =>
    typeof window === "undefined" ? false : window.matchMedia(query).matches
  );
  useEffect(() => {
    const mql = window.matchMedia(query);
    const onChange = () => setMatches(mql.matches);
    onChange();
    mql.addEventListener("change", onChange);
    return () => mql.removeEventListener("change", onChange);
  }, [query]);
  return matches;
}
```

Note the `typeof window` guard: the hook is called during a server render, where `window` does not exist.

## 9. Context and its re-render cost

Context is dependency injection with a React-shaped API. It solves prop-drilling, and that is all it solves.

The cost is exact and often forgotten: **when a context's value changes, every consumer re-renders — regardless of how deep it is, regardless of whether it uses the changed part.** A context holding `{ user, theme, locale, notifications }` re-renders every consumer on any notification.

Rules:

- **Split contexts by change frequency.** Theme and locale change rarely; unread counts change constantly. They are different contexts.
- **Keep the value stable.** A provider that inlines an object literal (`value={{ user, signOut }}`) creates a new object every render, so every consumer re-renders every time the provider's parent renders. Wrap it in `useMemo` when the parts are stable.
- **Do not use context as a global store.** For high-frequency or broadly consumed state, a store with selector subscriptions (`useSyncExternalStore`) re-renders only the components whose selected slice changed. See `state-management.md` §3 and `state-management.md` §4.1 rule 3.
- **React 19 allows rendering `<Context>` directly** in place of `<Context.Provider>`. Version-dependent; verify.

```tsx
// Bad: one context for everything, an unstable value, and no selector.
const AppContext = createContext(null);
function AppProvider({ children }) {
  const [user, setUser] = useState(null);
  const [notifications, setNotifications] = useState([]);
  return (
    <AppContext.Provider value={{ user, setUser, notifications, setNotifications }}>
      {children}
    </AppContext.Provider>
  );
}
// Every component reading `user` re-renders on every notification.

// Good: split by change frequency, value memoised.
const UserContext = createContext<User | null>(null);
const NotificationContext = createContext<Notification[]>([]);

function AppProvider({ children }) {
  const [user, setUser] = useState<User | null>(null);
  const [notifications, setNotifications] = useState<Notification[]>([]);
  const userValue = useMemo(() => ({ user, setUser }), [user]);
  const notificationValue = useMemo(() => ({ notifications, setNotifications }), [notifications]);
  return (
    <UserContext.Provider value={userValue}>
      <NotificationContext.Provider value={notificationValue}>
        {children}
      </NotificationContext.Provider>
    </UserContext.Provider>
  );
}
```

## 10. Error boundaries

An error boundary catches errors thrown during render, in lifecycle methods, and in constructors of the subtree below it. It does **not** catch errors in event handlers, in asynchronous code, or in server-rendered markup.

The rule: **every route and every independently-failing widget has a boundary above it.** Without one, a single render error unmounts the whole tree and the user sees a blank page.

- A boundary must be a class component (or a library implementing the same contract). It implements `static getDerivedStateFromError` to render a fallback and `componentDidCatch` to report.
- The fallback is a **designed state** with a recovery action, not `Something went wrong`. See `skills/design/references/interaction-design.md` §6.
- Place the boundary as low as it can go while still covering the widget. A boundary around the entire app is a boundary that turns every defect into a full-page outage.
- Reset the boundary on navigation, or a user who clicks "retry" after fixing their input stays on the error screen. A `key` derived from the location is the simplest reset.

React 19 exposes no hook equivalent for error boundaries; the class contract remains the mechanism (version-dependent — verify before assuming a hook exists).

## 11. Concurrent features

React can render without committing. That is what the concurrent primitives are for: marking a state update as non-urgent so the browser keeps responding to input.

| Primitive | What it does |
|---|---|
| `startTransition` / `useTransition` | Marks a state update as non-urgent. The current UI stays interactive while the new tree renders in the background. `isPending` reports whether the transition is still in flight. |
| `useDeferredValue` | Lets a value lag behind its source. Defer the *derived* value, not the urgent one. |
| `<Suspense>` | Renders a fallback while a lazy subtree or a promise resolves. |
| `use` | Reads a promise or context during render; suspends until the promise settles. React 19-era; pairs with Suspense and a cache. |

The pattern they solve: **typing in a filter box over a 5,000-row table.** The input must update on every keystroke; the list may lag. Put the input in its own urgent update, defer the list's query.

```tsx
function ProductTable({ products }: { products: Product[] }) {
  const [query, setQuery] = useState("");
  const deferredQuery = useDeferredValue(query);           // input stays urgent
  const rows = useMemo(
    () => products.filter((p) => p.name.toLowerCase().includes(deferredQuery.toLowerCase())),
    [products, deferredQuery]
  );
  const isStale = query !== deferredQuery;
  return (
    <>
      <input value={query} onChange={(e) => setQuery(e.target.value)} aria-label="Filter products" />
      <div style={{ opacity: isStale ? 0.6 : 1 }} aria-busy={isStale}>
        <table>{rows.map((r) => <tr key={r.id}><td>{r.name}</td></tr>)}</table>
      </div>
    </>
  );
}
```

Three rules for concurrent features:

- **Never put an urgent update in a transition.** Navigation, typing, and explicit button presses are urgent. A transition around a filter is correct; a transition around a "delete this" confirmation is a bug.
- **Transitions do not make slow code fast.** They keep the UI responsive while slow work happens. The slow work still happens.
- **Read `isPending` and show it.** A transition with no visible pending state looks like a dropped click.

## 12. React 19-era primitives — version-dependent

React 19 changed several public surfaces. Treat every item here as requiring verification against the installed version (`RULEBOOK/CORE.md` §6, non-negotiable 2):

| Feature | Status |
|---|---|
| `ref` as a prop on function components | Stable in React 19; removes the `forwardRef` wrapper |
| Ref callback cleanup functions | Stable in React 19; returned from the ref callback |
| `<Context>` without `.Provider` | Stable in React 19 |
| `useOptimistic` | React 19; optimistic UI that reverts on the server's answer |
| `useActionState` | React 19; pairs with `<form action>` and a Server Action |
| `useFormStatus` | React 19; reads the status of the enclosing form |
| `use` | React 19; reads a promise or context during render, requires Suspense |
| React Compiler | Separate, opt-in tool. It does not make manual memoisation *necessary*; it removes the need for some of it. Do not add memoisation "for the compiler" in a codebase that does not run it. |
| `useEffectEvent` | Accepting a value from React Compiler | Do not use from memory |

## 13. Strict Mode

`<StrictMode>` double-invokes render functions, effects, and state updaters in development. This is deliberate: it surfaces impure renders and missing cleanup.

Consequences to build for rather than debug around:

- **An impure render fails loudly.** Module-level mutation, `Math.random()`, `Date.now()`.
- **An effect with missing cleanup runs twice**, which is exactly the double-subscription, double-fetch bug production would show.
- **A state updater that is not pure produces a wrong accumulated value.** Use the functional form.

Never "fix" a Strict Mode warning by removing Strict Mode. Remove the impurity.

## 14. Review checklist

- [ ] The component reads as a function of props and state, with no lifecycle reasoning required to understand it.
- [ ] No render impurity: no mutation of module state, no clock, no randomness, no fetch during render.
- [ ] Every list with a stable identity carries a domain `key`, never an index.
- [ ] No `useEffect` computes a value render could compute.
- [ ] No `useEffect` does what an event handler should do.
- [ ] Every effect's dependency array is honest, with no suppression comments.
- [ ] Every effect that subscribes, times, fetches, or observes has a cleanup.
- [ ] Every `memo` / `useMemo` / `useCallback` has a stated reason.
- [ ] Context is split by change frequency, and provider values are stable.
- [ ] A boundary covers every route and every independently-failing widget, with a designed fallback and a reset path.
- [ ] Concurrent features wrap only non-urgent updates, and their pending state is visible.
- [ ] The version-dependent APIs used were verified against the installed React.

## 15. Related documents

| Document | Relationship |
|---|---|
| `skills/frontend/references/state-management.md` | What state is and where it belongs; §4's React rules and §5's Server/Client split |
| `skills/frontend/references/component-architecture.md` | Component boundaries, reuse, and the extraction test |
| `skills/frontend/references/nextjs.md` | The App Router context these components render inside |
| `skills/frontend/references/typescript.md` | Typing props, hooks, and generics |
| `skills/javascript-engineering/references/` | Closures, the event loop, and the runtime these hooks bridge to |
| `skills/animations/SKILL.md` | Motion inside a React lifecycle |
| `RULEBOOK/CODE-QUALITY.md` | §4.1 functions and control flow; §5.1 bloat, applies to hooks as to any function |

## 16. Failure modes

- **Index keys** on a list that can reorder, filter, or prepend — state attaches to the wrong row and the bug looks like a data problem.
- **Derived state in an effect**, producing one stale frame per update and two sources of truth to keep in agreement.
- **`useMemo` on a string concat.** The hook costs more than the expression, and the next reader believes the computation was expensive.
- **An inline arrow or object literal in props**, defeating every `memo` above it while the memoisation stays in place as documentation.
- **An effect with an eslint-disable** instead of a corrected dependency array — the stale closure is still there, only invisible.
- **A `useEffect` fetch on mount** in a Next.js app, where the same data was available on the server (`nextjs.md` §3).
- **`useLayoutEffect` doing network or heavy work**, blocking first paint for a measurement that could have waited.
- **`ref.current` read during render**, making the component impure and un-renderable on the server.
- **One giant context** re-rendering the whole tree on every unread-count tick.
- **No error boundary below the route**, so one component defect blanks the application.
- **A transition wrapping an urgent update** — a delete, a navigation, a keystroke — so the UI appears to ignore the user for hundreds of milliseconds.
- **Naming a React 19 API** that the installed version does not export, from a previous project's memory.