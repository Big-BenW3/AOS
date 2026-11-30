# Mobile Navigation

Navigation is the spine of a mobile app: it decides what the user can reach, how they get back, and what survives the OS killing the process. This reference covers the patterns, the platform conventions, deep linking, state as URL state, restoration after process death, and the back-stack data problem.

It assumes `references/react-native.md` and `references/flutter.md` for the framework mechanics, and `skills/frontend/references/state-management.md` for the state contract â€” Â§3.2 (URL state) and Â§4 (React-specific standards) apply to mobile navigation verbatim.

## 1. The four patterns and when each is right

| Pattern | What it is | Right when | Wrong when |
|---|---|---|---|
| **Stack** | Push and pop cards; one screen at a time; depth is linear | Drill-down: list â†’ detail â†’ sub-detail | Flat, parallel destinations of equal weight |
| **Tabs** | A fixed set of top-level destinations, each with its own stack | 3â€“5 peer sections the user switches between freely | 8+ destinations; destinations that are steps in a flow |
| **Drawer** | A slide-over menu of top-level destinations | More destinations than tabs fit, or rarely-used sections | The primary navigation â€” it hides the structure behind a gesture |
| **Modal** | A screen presented over the current one, dismissed by an explicit action | A self-contained, cancellable task: compose, pick, confirm | A step in a linear flow (that is a push, and it should have a back affordance) |

Rules that hold across all four:

- **Tabs and stack compose.** The conventional shape is a stack at the root, a tab navigator below it, and each tab carrying its own stack. iOS and Android both do this.
- **A modal is dismissed, a push is backed out of.** If the user should be able to abandon the task without data loss, it is a modal.
- **Never exceed five top-level destinations.** Past that, the user cannot hold the structure in their head; reorganise the information architecture instead of adding a drawer.
- **One primary action per screen.** The primary action is the one that goes forward.

```tsx
// React Navigation: a stack, a nested tab navigator, and a modal.
<Stack.Navigator>
  <Stack.Screen name="(tabs)" component={TabsNavigator} />
  <Stack.Screen name="order/[id]" component={OrderScreen} />
  <Stack.Screen
    name="compose"
    component={ComposeScreen}
    options={{ presentation: 'modal', gestureEnabled: false }}
  />
</Stack.Navigator>
```

```dart
// Flutter with Navigator 2.0 / a declarative router: the same shape.
MaterialApp.router(
  routerConfig: appRouter,   // a GoRouter with a ShellRoute for the tabs
);
```

## 2. Platform conventions are not preferences

The back gesture and the back button are the two most-used controls on their platforms, and they are **hardware/OS-level, not yours**.

| Platform | Behaviour |
|---|---|
| **iOS** | Edge-swipe-back gesture pops the stack. Intercept it only with a stated reason, and provide the visual affordance for it. A modal is dismissed by a grabber, a swipe down, or an explicit Cancel. |
| **Android** | The system back button pops the stack; the OS may also show a predictive back animation (version-dependent across Android 13/14/15). A back press at the root of a task sends the app to the background â€” it does not close it. |
| **Both** | `BackHandler` / `PopScope` / `WillPopScope` exist for a reason: discarding unsaved work. Ask "Discard draft?" â€” do not silently swallow the gesture. |

```tsx
// React Native: confirm before discarding a draft on back.
import { usePreventRemove } from '@react-navigation/native';

function ComposeScreen({ navigation }) {
  usePreventRemove(navigation, ({ data }) => {
    Alert.alert('Discard draft?', 'Your changes will be lost.', [
      { text: 'Keep editing', style: 'cancel' },
      { text: 'Discard', style: 'destructive', onPress: () => navigation.dispatch(data.action) },
    ]);
  });
}
```

Never rely on a custom on-screen back button alone. The user has a gesture and a hardware button and will use them.

## 3. Navigation state is URL state

`skills/frontend/references/state-management.md` Â§3.2 says it: state that should be shareable, bookmarkable, and survive navigation belongs in the URL, with the component reading it from there as the single source of truth. **On mobile, the route is the URL.** Deep links are the proof, and process death is the enforcement.

```tsx
// Bad: route params mirrored into component state.
function OrderScreen({ route }) {
  const [orderId, setOrderId] = useState(route.params.id);  // a second source of truth
  const [tab, setTab] = useState('details');                // not shareable, not restorable
}

// Good: the route is the single source of truth for what is on screen.
function OrderScreen({ route, navigation }) {
  const { id } = route.params;                  // read, never copy
  navigation.setParams({ tab: 'details' });    // the tab lives in the route
  return <OrderDetail orderId={id} />;
}
```

The consequence: **anything a user would expect to survive a paste of a link, or a cold start from a notification, must be reachable from a URL.** Filter state, selected tab, and the identifier of the open resource are route state. A text field the user is typing is not.

## 4. Deep linking and universal/app links

Two mechanisms, with different trust levels.

| Mechanism | Example | Verification |
|---|---|---|
| **Custom URL scheme** | `fieldnotes://order/123` | None. Any app on the device can register it, and any website can link it. |
| **Universal Links (iOS) / App Links (Android)** | `https://app.example.com/order/123` | Verified â€” iOS via `apple-app-site-association`, Android via `assetlinks.json` with `android:autoVerify="true"`. Opens the app if installed, the website otherwise. |

```
# Hosted at https://app.example.com/.well-known/apple-app-site-association
{
  "applinks": {
    "details": [{ "appIDs": ["TEAMID.com.example.fieldnotes"], "paths": ["/order/*", "/job/*"] }]
  }
}
```

Rules:

- **Deep-link parameters are untrusted input.** Validate them, and never let a URL path decide an authorization outcome (`RULEBOOK/SECURITY.md` Â§3.1, Â§4).
- **Every deep link must resolve to a screen, not to a crash.** If the resource does not exist or is not authorized, route to a designed not-found state â€” `+not-found.tsx` in `expo-router`.
- **Configure the mapping once, declaratively.** React Navigation's `linking` config (`prefixes`, `config`) or `go_router`'s route tree; do not parse strings by hand in a component.
- **The web and app deep links must agree.** The same path that opens the app should open the same content on the web.

```tsx
// React Navigation: one declarative mapping, used by both the link and the route.
const linking = {
  prefixes: ['https://app.example.com', 'fieldnotes://'],
  config: {
    screens: {
      tabs: { screens: { index: 'jobs', profile: 'profile' } },
      'order/[id]': 'order/:id',
      compose: 'compose',
    },
  },
};
```

## 5. State preservation and process death

The OS kills backgrounded apps without warning. When it does, the process is gone but the task is preserved â€” so the app must be able to rebuild the exact screen the user left. This is not an edge case; it is the normal lifecycle on a memory-constrained device.

- **Navigation state must be persisted** and restored on a cold start â€” `initialState` / `onStateChange` in React Navigation, `restorationScopeId` and `RouteInformationParser` in Flutter.
- **Screen data must be re-fetchable from the route.** If a screen can only render with data passed from the previous screen in memory, it cannot survive process death.
- **Form state must be persisted locally.** An in-progress draft lives in local storage, not in widget state, precisely because it must survive a kill.
- **Never restore into a state that no longer exists.** If the underlying record was deleted server-side, the restored route must land on a designed state, not a crash or a blank screen.

```tsx
// React Navigation: persist the navigation state to storage, restore on boot.
const persisted = await storage.getItem('navState');
const initialState = persisted ? JSON.parse(persisted) : undefined;

<NavigationContainer
  initialState={initialState}
  onStateChange={(state) => storage.setItem('navState', JSON.stringify(state))}
  linking={linking}
>
```

**Test it:** background the app, kill it from the OS, reopen, and confirm you are on the same screen with the same data. A test that skips this is not testing the app.

## 6. The back-stack data problem

The classic mobile navigation defect: the user filters a list, opens an item, goes back, and the list is unfiltered â€” because the list rebuilt from a fresh fetch and the route no longer carries the filter.

```tsx
// Bad: the filter lives in component state, so the back stack cannot restore it.
navigate('jobs');                       // list, filter lost
```

```tsx
// Good: the filter is part of the route, so going back restores it exactly.
navigate('/jobs?status=open&sort=due');  // shareable, restorable, back-safe
```

Rules that follow:

- **Put view-defining state in the route.** Filters, sort, pagination, and the selected tab.
- **Keep the previous screen's scroll position** (React Navigation does this for a stack; a custom list must manage it).
- **Do not refetch on every focus.** `useFocusEffect` that refetches unconditionally destroys the restored state and drains battery. Use it for the invalidated case, with a stated reason.
- **A pop should feel instant.** Prefetch or keep the data for the previous screen; a visible spinner on back is a regression.

## 7. Route params and typed routes

Params crossing the navigation boundary are an input surface, and string interpolation of an object is a defect.

```tsx
// Bad: params concatenated, untyped, and unvalidated.
router.push(`/orders/${order.id}?status=${order.status}`);

// Good: a typed route with params the caller cannot get wrong.
router.push({ pathname: '/orders/[id]', params: { id: order.id } });
```

```tsx
// React Navigation v7-style typed routes (verify the version's API shape).
type RootStackParamList = {
  jobs: undefined;
  'order/[id]': { id: string; tab?: 'details' | 'history' };
  compose: { replyTo?: string };
};

declare global {
  namespace ReactNavigation {
    interface RootParamList extends RootStackParamList {}
  }
}

function OrderScreen({ route }: { route: RouteProp<RootStackParamList, 'order/[id]'> }) {
  const { id, tab = 'details' } = route.params;   // typed, with a default
```

- **Params are `string` or `number` at the boundary.** Parse and validate; do not cast (`RULEBOOK/CODE-QUALITY.md` Â§3).
- **`expo-router` and React Navigation typed routes are version-dependent.** Verify the flag and the generated-type surface against the installed version (`RULEBOOK/CORE.md` Â§6.2).
- **Flutter: prefer typed route generation** (a sealed route class or a generated router) over `onGenerateRoute` with a `Map<String, dynamic>` and a cast.

## 8. The re-render trap

Navigation events are frequent, and every navigation state change re-renders the navigator's consumers.

- **Do not put a frequently-changing value in a navigation context** consumed by every screen. Use a dedicated store with selectors (`state-management.md` Â§3, Â§4.1).
- **Screen components should be cheap to rebuild.** A navigation-triggered rebuild of an expensive list is the commonest cause of a janky screen transition.
- **Avoid a screen-level `useEffect` that reacts to navigation** (`useFocusEffect` with a broad effect) to do work an event handler should do (`state-management.md` Â§4.1 rule 6).
- **Keep the animated transition off the JS thread.** Native stack transitions (React Navigation's `nativeStack`) do not run the animation through the JS bridge; a JS-stack transition drops frames on a mid-range device.

## 9. Failure modes

- **A custom back button with no support for the platform gesture or hardware button.**
- **The back gesture swallowed** with no "discard changes?" confirmation.
- **View-defining state in component state**, so a back navigation resets the filter.
- **A screen that cannot render without in-memory data from the previous screen** and therefore cannot survive process death.
- **No persistence of navigation state**, so a killed app restarts at the root.
- **Route params interpolated as strings**, unvalidated and untyped.
- **A deep link that can reach a screen without the authorization the screen assumes.**
- **`useFocusEffect` refetching on every focus**, destroying restored state and draining the battery.
- **A navigator context holding a high-frequency value**, re-rendering every screen.
- **A JS-stack transition on a mid-range Android device**, dropping frames on every push.
- **Eight destinations in a tab bar.**