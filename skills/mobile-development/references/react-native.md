# React Native

This reference owns React Native's architecture, its rendering cost model, list virtualisation, and the JS/native boundary. It does not own React itself — hooks, effects, reconciliation, and component composition are `skills/frontend/references/react.md`, and the state contract is `skills/frontend/references/state-management.md`. Both apply here unchanged.

## 1. The architecture

React Native renders to platform views. It does not render HTML. There is no DOM, no CSS cascade, no `window`, and no layout thrash — and there is not a single renderer either.

### 1.1 The old bridge (legacy)

The original architecture sent every JS→native call asynchronously through a serialised message queue:

```text
JS thread                       Native thread
  setNativeProps(...)
    └─ JSON.stringify ─► bridge ─► JSON.parse ─► UIView update
```

Three consequences that are still visible in legacy code:

- **Every call is serialised.** Passing an object allocates JSON. Passing it in a loop is the commonest performance defect in RN.
- **Everything is async.** A read from a native module resolves on a later tick, so `const x = NativeModule.read();` never works.
- **Batch coalescing.** The bridge batches messages, which makes ordering of interdependent native calls surprising.

If a project is on the old architecture, the fix is not micro-optimising the bridge; it is enabling the new architecture (`RCT_NEW_ARCH_ENABLED=1` on iOS, `newArchEnabled=true` in Android `gradle.properties`, or `"newArchEnabled": true` in an Expo app config — **version-dependent: verify against the installed RN/Expo SDK before setting these**).

### 1.2 The new architecture

| Component | What it does | Why it matters |
|---|---|---|
| **JSI** (JavaScript Interface) | A C++ layer that lets JS hold references to native objects and call them directly | Removes JSON serialisation and async hops for primitive types |
| **Fabric** | A new renderer written in C++ that owns shadow-tree layout and mounts views | View operations no longer round-trip the bridge; layout can be measured synchronously |
| **TurboModules** | Native modules lazily initialised and called through JSI | App startup no longer initialises every native module |
| **Codegen** | Generates typed native interfaces from a JS spec | The JS/native contract is typed, so drift is a build error rather than a crash |
| **Bridgeless mode** | The new architecture without the legacy bridge present | Removes the legacy path entirely |

**The practical rule:** with the new architecture enabled, prefer direct JSI calls through TurboModules and keep the number of bridge crossings low. Without it, every object crossing the boundary costs a `JSON.stringify` and a `JSON.parse`.

## 2. What is shared with React web, and what is not

| Shared (cite `skills/frontend/references/react.md`) | Not shared |
|---|---|
| Components, hooks, `useState`/`useReducer`/`useContext`/`useMemo` | The DOM, `div`/`span`/`button` |
| Effects and cleanup semantics | CSS: no cascade, no selectors, no media queries |
| State discipline (`state-management.md`) | `className`, `id`, `:hover`, `pointer-events` in the CSS sense |
| Reconciliation and memoisation rules | Browser APIs: no `fetch` guarantee (use `XMLHttpRequest`-level polyfills or `react-native-url-polyfill`), no `localStorage`, no `ServiceWorker` |
| The mental model of render as a function of state | Layout: flexbox only, `flexDirection` defaults to `column` |

**Five specific traps for a web React engineer:**

1. **`View` is `display: flex; flex-direction: column` by default.** A web instinct of stacking children horizontally is wrong.
2. **Style does not cascade.** Only `<Text>` inherits from a parent `<Text>`. A `<View>` never passes its style down.
3. **No CSS units.** Numbers are density-independent pixels. No `rem`, no `em` in the CSS sense, no `vh`.
4. **Text must be inside `<Text>`.** A bare string child of `<View>` throws.
5. **`overflow` and `zIndex` behave per-platform**, and `position: absolute` is relative to the parent, which has no `position: relative` concept.

```tsx
// Bad: web instincts — horizontal by default, style cascading into a View child,
// and a bare string inside a View.
<View style={{ flexDirection: 'row', fontSize: 16 }}>
  Hello
  <View style={{ color: 'red' }} />
</View>

// Good: explicit, and the text is inside a Text.
<View style={styles.row}>
  <Text style={styles.greeting}>Hello</Text>
  <Text style={styles.alert}>Check this</Text>
</View>

const styles = StyleSheet.create({
  row: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  greeting: { fontSize: 16 },
  alert: { fontSize: 16, color: 'red' },
});
```

## 3. State discipline

The four ownership questions in `skills/frontend/references/state-management.md` §1 apply verbatim: **who owns it, why does it change, how does it change, what does it affect.** The vocabulary differs; the discipline does not.

| Kind of state | Where it lives in React Native |
|---|---|
| Local UI state | `useState` in the owning component |
| Shared app state | One declared store, or context when the set is small and stable |
| Server state | A data layer / server-state library — never a hand-rolled mirror |
| URL state | The route (`navigation.md` §4) |
| Form state | Local state, or a form library when it removes real complexity |

```tsx
// Bad: server state hand-rolled into app state, with a synchronisation effect.
function OrdersScreen() {
  const [orders, setOrders] = useState<Order[] | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    setLoading(true);
    fetchOrders()
      .then((o) => { if (live) { setOrders(o); setError(null); } })
      .catch((e) => { if (live) setError(String(e)); })
      .finally(() => { if (live) setLoading(false); });
    return () => { live = false; };
  }, []);
  // no caching, no dedup, no revalidation, no cancellation on unmount by default
}

// Good: the repository owns it, the component subscribes to a derived stream.
function OrdersScreen() {
  const { orders, isStale, refresh } = useOrders();  // server state, cache-aware

  return (
    <FlatList
      data={orders}
      renderItem={renderRow}
      keyExtractor={keyExtractor}
      ListEmptyComponent={<OrdersEmptyState onRetry={refresh} />}
      refreshing={isStale}
      onRefresh={refresh}
    />
  );
}
```

**Never** store a value that can be derived from another, and never write an effect that keeps two pieces of state in agreement. `state-management.md` §2.1 is the canonical example and it is exactly as wrong here.

## 4. `StyleSheet` versus inline styles

```tsx
// Inline: a new object every render.
<Pressable style={{ padding: 12, backgroundColor: isActive ? '#06c' : '#333' }}>
```

- **`StyleSheet.create` validates** styles in development and gives one readable place per component.
- **It is not a performance optimisation.** Since React Native 0.56 it returns the style objects themselves rather than registered numeric identifiers; the old deduplication argument is historical.
- **The real cost of an inline style is identity.** If it is passed to a `React.memo` child, the new object breaks the memo on every render.

```tsx
const styles = StyleSheet.create({
  base: { padding: 12, backgroundColor: '#333' },
  active: { backgroundColor: '#06c' },
});

const Row = React.memo(function Row({ id, title, active }: RowProps) {
  return (
    <Pressable style={[styles.base, active && styles.active]}>   {/* stable identity */}
      <Text>{title}</Text>
    </Pressable>
  );
});
```

Version-dependent note: verify the behaviour against the installed RN version before claiming an optimisation from `StyleSheet.create` (`RULEBOOK/CORE.md` §6, non-negotiable 2).

## 5. The `ScrollView` trap

`<ScrollView>` renders **every child immediately**, whether or not it is on screen. It is correct for a small, bounded set of content — a settings page, a short form. It is wrong for a feed, a directory, or anything whose length depends on data.

```tsx
// Bad: 500 rows mounted on the first render; scroll is janky and memory grows.
<ScrollView>
  {orders.map((o) => <OrderRow key={o.id} order={o} />)}
</ScrollView>
```

```tsx
// Good: virtualised. Only the visible window plus a small buffer is mounted.
<FlatList
  data={orders}
  renderItem={renderRow}
  keyExtractor={(o) => o.id}
  initialNumToRender={10}
  windowSize={5}
  maxToRenderPerBatch={10}
  removeClippedSubviews
  getItemLayout={(_, index) => ({ length: ROW_HEIGHT, offset: ROW_HEIGHT * index, index })}
/>
```

Every prop there has a reason: `initialNumToRender` limits the first batch, `windowSize` widens the mounted window past the viewport (in screen-heights), `maxToRenderPerBatch` bounds each incremental batch, `removeClippedSubviews` detaches off-screen views on Android, and `getItemLayout` removes the need to measure before scrolling to an index.

`@shopify/flash-list` is the better default for large lists with roughly uniform rows: it recycles views rather than mounting and unmounting them, and it requires `estimatedItemSize` (an estimate is enough).

## 6. Re-render causes and memoisation

A React Native re-render costs the same JS work as a web re-render, then adds native view updates. Reduce the number of renders before optimising each one.

| Cause | Fix |
|---|---|
| Parent re-renders, child receives new object/array/function props | `React.memo` on the child; stabilise the prop with `useCallback`/`useMemo`, or hoist the constant out of the component |
| A list's `renderItem` is redefined each render | Define it at module scope or wrap in `useCallback` |
| A list's `extraData` is missing, so rows do not update | Pass the values the row actually reads |
| Context holds a frequently-changing value | Split the context, or use a store with selectors — context re-renders every consumer |
| `Dimensions` snapshots | Use the `useWindowDimensions()` hook; a captured `Dimensions.get('window')` never updates |

```tsx
const renderRow = useCallback(
  ({ item }: { item: Order }) => <OrderRow order={item} />,
  [],
);

const keyExtractor = useCallback((o: Order) => o.id, []);
```

`React.memo` is not free and it is not a default. Apply it to a list row or an expensive subtree with stable props, and record why (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.11).

## 7. Native modules and the JS/native boundary

```ts
// Legacy interop (old architecture): async, serialised, untyped.
const { SecureStore } = NativeModules;
const value: string | null = await SecureStore.getItem('token');

// New architecture: TurboModule through Codegen, typed, and initialised on demand.
import { TurboModuleRegistry } from 'react-native';
import type { TurboModule } from 'react-native/Libraries/TurboModule/RCTExport';

export interface Spec extends TurboModule {
  getItem(key: string): Promise<string | null>;
  setItem(key: string, value: string): Promise<void>;
}

export default TurboModuleRegistry.get<Spec>('SecureStore');
```

Rules for the boundary:

- **Batch.** One call with an array beats ten calls with an object.
- **Never pass large payloads.** Images, documents, and long strings belong on disk with only the path crossing.
- **Never call a native module in a render body.** Side effects go in effects and event handlers (`state-management.md` §4.1).
- **Never block on the JS thread waiting for native.** It deadlocks the renderer under the new architecture.
- **Platform differences are code, not comments.** Use `Platform.select`, not `if (Platform.OS === 'ios')` scattered through components.

## 8. The measurement obligation

Profile on a **real low-end device with a release build**. A debug build has the dev server, the dev menu, and an unminified bundle; a simulator has a desktop CPU and no thermal limit. Cross-reference `mobile-performance.md` §8.

## 9. Failure modes

- **Shipping a `ScrollView` that holds an unbounded list**, then blaming the device.
- **A `key` that is the array index**, so rows recycle state when the list reorders.
- **`renderItem` redefined inline**, defeating memoisation on every parent render.
- **`extraData` omitted**, so a row does not update when the value it reads changes.
- **Storing server data in `useState` with a synchronisation effect**, and no cache or invalidation rule.
- **A new style object passed to a `React.memo` child every render.**
- **Native calls in a loop**, each paying a bridge crossing.
- **`Platform.OS === 'ios'` checks scattered through the component tree** instead of one `Platform.select` module.
- **Assuming a `Dimensions` snapshot will update** after rotation.
- **Relying on hover, right-click, or keyboard shortcuts** as the only affordance.
- **Naming an API from a previous major version** — RN renamed and removed public surfaces across 0.7x and 1.0.