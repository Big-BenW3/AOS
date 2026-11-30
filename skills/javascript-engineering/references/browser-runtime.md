# Browser Runtime

The DOM, events, observers, fetch, storage, `postMessage`, and the security model. This is the layer under every framework; when a component "leaks memory" or "double-fires," the cause is usually here.

MDN DOM Reference: https://developer.mozilla.org/en-US/docs/Web/API/Document_Object_Model
MDN Fetch: https://developer.mozilla.org/en-US/docs/Web/API/Fetch_API

## The DOM APIs worth knowing

- **Query:** `querySelector`/`querySelectorAll` (CSS selectors, returns `null`/`NodeList`), `closest`/`matches` for traversal-relative queries, `getElementById` when the id is the contract.
- **Construct:** `document.createElement`, `textContent`, `setAttribute`, `element.append`/`replaceChildren`. You build nodes; you never assemble HTML strings.
- **Classes and attributes:** `classList` (`add`/`remove`/`toggle`/`contains`) — never `className` string surgery.
- **Values:** `input.value`, `input.checked`/`indeterminate`, `form.elements`, `new FormData(form)`, `form.requestSubmit()`.
- **Geometry:** `getBoundingClientRect`, `element.scrollTop`/`scrollHeight`, `scrollIntoView()`, `window.scrollTo({ behavior: "smooth" })`.
- **Timing DOM changes:** `requestAnimationFrame` before visual updates, `queueMicrotask` before the next task (`promises-and-event-loop.md`).
- **Fullscreen, clipboard, visibility:** `document.documentElement.requestFullscreen()`, `navigator.clipboard`, `document.visibilityState` + the `visibilitychange` event. All permission- or user-gesture-gated in ways that vary by browser — verify per target, never from memory.

## Event delegation

Attach one listener on a stable ancestor; read the event's `target` to find the actual element:

```js
list.addEventListener("click", (event) => {
  const item = event.target.closest("[data-row-id]");   // null if the click was elsewhere
  if (!item) return;
  openRow(item.dataset.rowId);
});
```

Rules:

- Delegate over **bubbling** events (`click`, `input`, `keydown`). Several events do not bubble (`focus`, `blur` — use `focusin`/`focusout`, or `capture: true`).
- Thousands of individual listeners is a memory and startup cost; one delegated listener is neither. It is also the reason dynamic content (added later) keeps working without re-binding.
- Always clean up: `removeEventListener` with the same function identity, or an `AbortController` signal passed to `addEventListener`:

```js
const controller = new AbortController();
element.addEventListener("click", handleClick, { signal: controller.signal });
element.addEventListener("input", handleInput, { signal: controller.signal });
controller.abort();                          // removes every listener at once
```

The `signal` option on `addEventListener` is supported in current browsers — check the floor for the project's supported versions.

## Observers

| API | Watches | Use for |
|---|---|---|
| `ResizeObserver` | element's box size | responsive components, virtualised sizing, chart resize |
| `IntersectionObserver` | element vs viewport/root | lazy loading, infinite scroll sentinels, visibility analytics |
| `MutationObserver` | DOM mutations | reacting to third-party DOM changes (last resort — prefer framework state) |

```js
const observer = new ResizeObserver((entries) => {
  for (const entry of entries) {
    const { width } = entry.contentRect;
    entry.target.style.setProperty("--width", `${width}px`);
  }
});
observer.observe(element);
// Necessary, or the observer retains the element for the lifetime of the page:
observer.disconnect();
```

Rules:

- Every `observe` pairs with `disconnect`/`unobserve`. Observers retain their targets — this is the standard browser memory leak.
- Observer callbacks are microtask-scheduled; batch DOM reads and writes inside them, and avoid layout thrash (read all, then write all).
- `IntersectionObserver` options (`root`, `rootMargin`, `threshold`) control when entries fire; a wrong `threshold` (default `0`) is why "lazy load never triggers" in the wild.

## `fetch` and cancellation

```js
const controller = new AbortController();
setTimeout(() => controller.abort(), 10_000);                    // timeout, not a hang

const res = await fetch("/api/orders", {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify(command),
  signal: controller.signal,
});
if (!res.ok) throw new ApiError(res.status, await res.text());
const order = await res.json();                 // any: validate before trust (see below)
```

Rules:

- `fetch` resolves on any HTTP response; it rejects only on network failure, CORS failure, or abort. Check `res.ok` (or the status) explicitly — a 500 resolves like a 200 in the type system of the promise.
- Response bodies are streams. `res.json()`/`res.text()` consume them once; read the body once and hold the value.
- `AbortSignal.timeout(ms)` composes a timeout signal without an explicit controller — verify the runtime floor; otherwise the `setTimeout` + `abort` pattern above.
- `res.json()` returns `any`-shaped data. Validate it (Zod, Valibot, or hand-written guards) before it becomes a typed object anywhere. `as`/annotation alone is the boundary lie — `skills/typescript-engineering/references/type-safety.md`.
- Error responses: never surface raw bodies or stack traces to users (SECURITY §11); log fully server-side, return a correlation id.

## Storage: `localStorage` vs `IndexedDB` vs cookies

| | Capacity | Per-origin | Async | Accessible to JS | Sent with requests |
|---|---|---|---|---|---|
| `localStorage`/`sessionStorage` | ~5MB strings | Yes | Synchronous | Yes — any script on the origin | No |
| `IndexedDB` | Large, structured data | Yes | Yes | Yes | No |
| Cookies | ~4KB | Yes (path/domain scoped) | Sync read | `HttpOnly` cookies: **no** | Yes, automatically |

Rules:

- `localStorage` is synchronous (loop-blocking), string-only (`JSON.stringify` on write and `JSON.parse` on read — with validation on the read, because anything can write there), and readable by every script on the origin. An XSS anywhere in your origin reads everything in it. Cache derived UI state in it if you must; never authentication tokens with a careless `HttpOnly` alternative.
- Session cookies (`HttpOnly`, `Secure`, `SameSite=Lax`/`Strict`) remain the default for session credentials — they are not readable from script, which is exactly the property you want against XSS.
- `IndexedDB` for anything structured or large. Use a thin maintained wrapper rather than the raw event-based API — the event-based API is callback-native and hostile (the promise wrappers are the correct interop boundary).
- Storage is per-origin across all tabs: writes in one tab are invisible to others until a `storage` event. Use the `storage` event (or BroadcastChannel) to keep tabs coherent, never polling.
- Private/incognito modes can throw on `localStorage` access (not just return null) — wrap access in `try`/`catch` at the point of use, not at startup.

## The security model

The browser security boundary is the **origin**. Everything with the same origin shares cookies, storage, and DOM. Consequently:

- **XSS is the whole game.** Any dynamic content reaching the DOM as HTML is an injection point: `innerHTML`, `outerHTML`, `insertAdjacentHTML`, `document.write`, `srcdoc`, and any library function that builds HTML strings (template-to-insert patterns). Use `textContent`, `createElement`, or a framework that escapes by default. No exceptions for "internal" data — the database is a boundary too (SECURITY §5).
- Attribute injection is real too: never build `onclick="..."` or `href="javascript:..."` from data. `element.setAttribute("data-x", value)` and `addEventListener` are safe; `element.setAttribute("onclick", value)` is not.
- `javascript:` and `data:` URLs in `href`/`src` are script execution vectors. Validate protocol in URL attributes: parse with `new URL(value)` and allowlist (`https:`) before assigning.
- **CSP** (the `Content-Security-Policy` HTTP header) is the second wall: a policy that disallows inline script and restricts `script-src` turns a single injection into a report instead of an incident. Application code stays CSP-compatible: no inline handlers, no `eval`, no inline styles if the policy forbids them.
- `postMessage`: always verify `event.origin` against an allowlist and treat `event.data` as untrusted — it is a message from any window you posted to:

```js
window.addEventListener("message", (event) => {
  if (event.origin !== "https://trusted.example") return;    // no exceptions
  if (event.source !== iframe.contentWindow) return;         // optional, if the source is known
  handle(event.data);                                        // data is still untrusted input
});
```

- `window.open`, iframes, and shared workers all cross the origin boundary; their data crosses too.
- Never put secrets in client code, client storage, or URL parameters (query strings land in logs and referrers).

## `postMessage` and cross-context transfer

`postMessage` serialises with the structured clone algorithm — so functions are lost, class instances become plain objects, and `Date`/`Map`/`Set` survive. For large buffers, **transfer** `ArrayBuffer`s instead of copying (`port.postMessage(buf, [buf])`) — the sender loses access; that is the point.

- `window.postMessage` (between windows/iframes): verify origin, as above.
- `MessageChannel`/`MessagePort`: same structured clone, direct port-to-port, and usable as the loop-yielding primitive on the main thread (`promises-and-event-loop.md`).
- `BroadcastChannel`: same-origin broadcast across tabs, structured clone, no origin verification needed (same-origin channel names are not security boundaries — anyone on your origin can open them).
- `Worker.postMessage`: same mechanism; large `ArrayBuffer` transfers are the way to move data without a copy.

## Forms and validation

```js
const form = document.querySelector("form");
form.addEventListener("submit", async (event) => {
  event.preventDefault();                       // the form never posts natively
  const data = new FormData(form);              // reads every named control
  const payload = Object.fromEntries(data);     // strings only — convert and validate

  const email = String(payload.email ?? "").trim();
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
    showFieldError("email", "Enter a valid email address");
    return;
  }

  form.requestSubmit();                         // programmatic submit after validation
});
```

Rules:

- Constraint validation is native (`input.required`, `pattern`, `type="email"`, `checkValidity()`, `reportValidity()`). Use it for fast, first-pass feedback; re-validate server-side, always — client validation is UX, never a control (SECURITY §3).
- `FormData` yields strings; files arrive as `File` objects. Never trust either shape without conversion and validation.
- Associate errors with fields (`aria-describedby`, `aria-invalid`) so assistive technology announces them.
- `submit` fires on Enter key; `click` on a button does not. Use `submit` and `preventDefault`, not a button handler, unless the action is genuinely not form submission.

## Focus and keyboard

- Focus is part of the state model: after removing content, move focus deliberately (`el.focus()`), or the keyboard user is stranded at a dead node.
- `tabindex` exists for exactly two cases: making non-interactive content focusable (`0`) and removing it from the tab order (`-1` while keeping script focusability). Never a positive value (ordering hijack).
- Keyboard events: `keydown`/`keyup` fire for all keys and are composable; `beforeinput`/`input` are the value-change events; `key` is the semantic key name (`"Enter"`, `"ArrowLeft"`), never `keyCode` (deprecated — recognise it in old code, do not write it).
- Traps (modals): focus stays inside while open (`Tab` cycles within, `Escape` closes, focus returns to the opener). This is the accessibility contract, and frameworks have established patterns for it — reuse the project's.

## Timing DOM updates

- `requestAnimationFrame` before visual changes, `queueMicrotask` before the next task (`promises-and-event-loop.md`). Measure with the frame lifecycle tools, not by feel.
- `document.hidden`/`visibilitychange` pause expensive loops when the tab is not visible; a `rAF` loop stops on its own (the browser stops firing `rAF` for hidden tabs), a `setInterval` does not.
- Scroll-linked effects use `IntersectionObserver` or `ScrollTimeline`/CSS scroll-driven animations where supported (check the floor) — never a raw `scroll` handler that reads layout on every event.

## Failure modes

- `innerHTML += html` in a loop — re-parses the whole subtree, destroys existing listeners, and is an injection vector.
- Observers or listeners registered without teardown; the component's closure retains the element, the element retains the observer, the tab never lets go.
- `localStorage` read at startup without `try`/`catch` (throwing in private mode) or without validating the parse.
- Treating a `fetch` resolution as a successful response without checking `res.ok`.
- `postMessage` handlers that trust `event.data` without checking `event.origin`.
- Layout reads and writes interleaved in a loop — forced synchronous reflow per iteration.
- Assuming `structuredClone`, `AbortSignal.timeout`, `signal` on `addEventListener`, or `Object.groupBy` exist on the project's runtime floor without checking.