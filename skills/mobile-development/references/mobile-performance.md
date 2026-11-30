# Mobile Performance

Mobile performance is not desktop performance with smaller numbers. It is a fixed frame budget, a hard memory ceiling, a thermal limit, and a battery the user is actively watching. This reference covers startup, frame rate, memory, image cost, list windowing, the JS/native boundary, battery, and the measurement obligation.

For any GPU-bound work â€” a 3D scene, a heavy shader, a canvas animation â€” cross-reference `skills/3d-development/references/performance.md`: the frame-budget methodology, LOD, and disposal rules there apply unchanged on a phone.

## 1. Startup time

Three numbers, and they are not the same.

| | What it is | Who feels it |
|---|---|---|
| **Cold start** | Process created, runtime initialised, native modules loaded, first frame rendered | Every first launch after a reboot or a kill |
| **Warm start** | Process alive, activity recreated | Returning from the recents list |
| **Resume** | The app is already in the foreground | Switching back from another app |

**Cold start is the number that matters.** Everything before the first user-visible frame is main-thread work that the user experiences as a white screen:

- Runtime initialisation (Hermes or JSC) and the JS bundle load and evaluation.
- TurboModule initialisation, or â€” under the legacy architecture â€” every native module in the app.
- Synchronous storage reads, font loading, synchronous image decoding, and analytics initialisation.
- The first navigation stack resolving and the first screen's data fetch.

Rules:

- **Lazy-load native modules** (TurboModules do this by design; under the old architecture, audit what initialises at import time).
- **Defer everything that is not on the first screen.** Analytics initialisation, a config fetch, and a prefetch of a remote image belong *after* the first frame.
- **Never block on a synchronous storage read in the render path.** Read once at startup into memory, or read async and render a designed placeholder.
- **Shrink the bundle.** Tree-shaking, Hermes bytecode, and removing an unused dependency all reduce the evaluation cost before the first frame.
- **Measure time-to-interactive, not time-to-first-paint.** A frame that renders but does not respond is not a usable app.

## 2. Frame rate and dropped frames

The budget is 16.6 ms per frame at 60 Hz and 8.3 ms at 120 Hz. One dropped frame is a visible stutter; a dropped frame on every scroll is an abandoned app.

Work that must fit inside the budget:

- **JS thread:** component rendering, state updates, `requestAnimationFrame` callbacks, touch handling.
- **Native/UI thread:** layout, drawing commands, view updates.
- **GPU:** rasterisation, texture uploads, shader compilation.

Common causes, in the order they usually appear:

1. **Long JS work on the render path** â€” a sort over thousands of items, `JSON.parse` of a large payload, a regex-heavy transform.
2. **Animations driven from JS** instead of the native driver. A `setInterval` or a `Animated` value without `useNativeDriver` updates through the bridge and drops frames.
3. **Layout thrash** â€” reading layout (`onLayout`, `measure`) inside a render body and then writing layout.
4. **Overdraw** â€” nested translucent backgrounds and shadows; each layer is a full-screen composite.
5. **Synchronous image decode** on the main thread.

```tsx
// Bad: a JS-driven animation and a synchronous transform per frame.
useEffect(() => {
  const id = setInterval(() => setFrame((f) => f + 1), 16);
  return () => clearInterval(id);
}, []);

// Good: the animation runs on the native driver; React only renders the result.
const progress = useSharedValue(0);
const animatedStyle = useAnimatedStyle(() => ({
  transform: [{ translateY: progress.value * 100 }],
}));
```

## 3. Memory and memory warnings

A mobile process has a hard ceiling. Past it, the OS kills the app â€” the user sees a crash, not a warning. There is no graceful degradation.

- **Respond to the memory warning.** iOS, Android, and React Native all expose one; the correct response is to release caches (images, decoded bitmaps, in-memory data), not to free memory you are actively using.
- **Bound every cache you own.** An image cache without a size limit is an OOM waiting for a long session.
- **Release on background.** What the user cannot see is the first thing to drop.

```tsx
// React Native: respond to the OS signal by clearing what is re-fetchable.
useEffect(() => {
  const sub = AppState.addEventListener('memoryWarning', () => {
    imageCache.clear();          // re-fetchable, so it is the right thing to drop
  });
  return () => sub.remove();
}, []);
```

## 4. Image memory â€” the single biggest cause of OOM

A decoded image is not compressed. A 4000Ã—3000 photograph as a 32-bit ARGB bitmap is **46 MB**. Three of them in a list is an app kill.

The rules:

- **Request the size you will render, not the size you were given.** Server-side resizing or a CDN transform is the right answer; decoding a full-resolution photo to display it in a 90Ã—90 avatar is wasteful by a factor of a thousand.
- **Set a decode size on the client where the source allows it** â€” `resizeMode` controls *layout*, not decoding. It does not reduce memory by itself.
- **`resizeMode` values are layout instructions.** `cover` and `contain` change the visible bounds; `center` renders at native size and clips; `stretch` distorts. None of them reduces the decoded bitmap.
- **Bound the cache and reuse it.** The platform image loaders (Fresco on Android, SDWebImage on iOS) already manage an in-memory bitmap cache; bypassing them with a custom decoder forfeits that.
- **Prefetch deliberately.** Prefetching a feed's worth of full-size images is a fast way to exhaust memory.

```tsx
// Bad: a 4000px photograph decoded into memory for a thumbnail.
<Image source={{ uri: photo.originalUrl }} style={styles.thumb} resizeMode="cover" />

// Good: the server hands back the size the view needs.
<Image
  source={{ uri: `${photo.cdnBase}/w_200,h_200,c_fill/${photo.id}.jpg` }}
  style={styles.thumb}
  resizeMode="cover"
/>
```

## 5. List virtualisation and windowing

`FlatList` mounts a window, not the list. Tuning that window is the highest-leverage list work available (`react-native.md` Â§5).

| Prop | Effect |
|---|---|
| `initialNumToRender` | Rows rendered on the first pass. Too high hurts startup; too low shows blanks on fast scroll. |
| `windowSize` | The number of screen-heights kept mounted beyond the viewport. Default is 10Ã— viewport, which is far more than most lists need â€” **set it to 3â€“5.** |
| `maxToRenderPerBatch` | Rows added per batch during a scroll. Lower reduces per-frame work. |
| `removeClippedSubviews` | Android: detaches off-screen views from the view hierarchy (the internal `shouldRidOfMutateClippedSubviews` path). |
| `getItemLayout` | Skips measuring before scrolling to an index; removes the scroll jump on `scrollToIndex`. |
| `maintainVisibleContentPosition` | Keeps content anchored when items are prepended â€” essential for a chat. |

```tsx
<FlatList
  data={jobs}
  renderItem={renderRow}
  keyExtractor={keyExtractor}
  initialNumToRender={8}
  windowSize={3}
  maxToRenderPerBatch={4}
  removeClippedSubviews
  getItemLayout={(_, i) => ({ length: ROW_HEIGHT, offset: ROW_HEIGHT * i, index: i })}
  maintainVisibleContentPosition
/>
```

`@shopify/flash-list` recycles views instead of mounting and unmounting them and is the better default for long, uniform lists. It requires `estimatedItemSize` â€” an estimate is sufficient.

## 6. The JS/native boundary

Every call across the legacy bridge serialises (`react-native.md` Â§1.1). Under the new architecture, JSI removes the serialisation for primitive types and TurboModules are lazily initialised, but the boundary is still a boundary.

- **Batch calls.** One array beats ten objects.
- **Never cross the boundary per row.** A native call inside `renderItem` is a call per visible row per scroll.
- **Keep payloads small.** A file path, not a file.
- **Measure the serialisation.** A slow screen is often a large object being copied, not a slow algorithm.

## 7. Battery and background work

Three things drain a battery: sustained CPU/GPU work, the GPS radio, and the network radio.

- **Every background task needs a stated reason and a stop condition** (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` Â§3).
- **Coalesce network.** A request per screen, batched with the connectivity signal, beats a poll per interval (`offline-first.md` Â§7).
- **Location is the most expensive sensor on the device.** Use coarse rather than fine, foreground rather than background, and significant-change rather than continuous where the requirement allows (`native-capabilities.md` Â§3).
- **Pause rendering when the app is not visible.** A render loop that keeps running while backgrounded is a defect, not a feature.
- **Sustained load thermally throttles** the CPU and GPU. A benchmark that measures a two-second spike proves nothing about a five-minute scroll.

## 8. The measurement obligation

> **Profile on a real low-end device with a release build. Never a simulator.**

A simulator or emulator runs on a desktop CPU with a desktop GPU, unlimited memory, no thermal limit, and no real radio. It will not reveal:

- a main-thread stall on a slow single-core CPU,
- a GPU fill-rate limit on a low-tier mobile GPU,
- an OOM at a 256 MB process ceiling,
- a thermal drop after ten minutes of use,
- a cellular latency profile or a captive portal.

The minimum set of measurements for any performance claim:

| Metric | Tool | Recorded as |
|---|---|---|
| Cold start to first frame / to interactive | Platform trace, `adb shell am start -W`, Xcode Metrics | A number, the device, the build type |
| Frame time distribution under a real interaction | The platform profiler's frame timeline, `Perfetto`, `systrace` | p50 and p99, not an average |
| Memory high-water mark | The platform profiler's memory graph | Peak MB, the device, the OS version |
| Battery / sustained load | Battery historian, platform energy instruments | mAh over a defined task |
| Image decode cost | Memory graph during a scroll | MB allocated by the image pipeline |

**Record what you measured, on what device, in what build.** An unmeasured optimisation is a guess with a comment (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` Â§2.11; `RULEBOOK/DELIVERY-STANDARDS.md` Â§5).

## 9. Failure modes

- **Performance measured on a simulator** and shipped to low-end Android devices.
- **A profiler attached to a debug build**, where the dev server and unminified JS dominate.
- **A `windowSize` left at its large default**, mounting five screens' worth of rows.
- **A list inside a `ScrollView`**, mounting everything.
- **Full-resolution images decoded for thumbnails.**
- **`resizeMode` used as a memory optimisation.**
- **A JS-driven animation** instead of a native-driven one.
- **A native call inside `renderItem`.**
- **A sync retry loop with no backoff**, draining the radio and the battery.
- **A render loop that never pauses** while the app is backgrounded.
- **A benchmark that measures two seconds** and is used to justify a claim about five minutes.
- **A measured number reported without the device and the build type**, so nobody can reproduce it.