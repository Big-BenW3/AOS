# Frontend Accessibility

Accessibility is not a feature added at the end. It is the set of decisions that determine whether the interface has an accessible name, a keyboard path, and a semantic role — or a div with a click handler. This document covers what to build, why the native element is almost always the right answer, and how to verify it.

Reference: https://www.w3.org/WAI/ARIA/apg/ · https://web.dev/articles/accessibility

## 1. Semantics first

> **Use the element that exists. A native element carries its role, keyboard behaviour, and accessible name for free.**

Every hand-rolled control starts at a deficit. `<div onClick={...}>` has no role, no focusability, no name, no keyboard activation, and no states. Rebuilding those by hand is more code, more bugs, and less reliable than the native element, which browsers and screen readers have implemented correctly for two decades.

```tsx
// Bad: a div pretending to be a button. Not focusable, no name, no Enter/Space,
// no disabled state, and invisible to every assistive technology.
<div className="btn" onClick={submit}>Submit</div>

// Good: the native element, with the platform's behaviour
<button type="submit" onClick={submit}>Submit</button>
```

The decision table:

| Requirement | Use |
|---|---|
| Clickable action | `<button>` |
| Navigation | `<a href>` with `next/link` |
| Text input | `<input>`, `<textarea>`, `<select>` |
| Expandable disclosure | `<details>`/`<summary>` or a `<button aria-expanded>` |
| Dialog | `<dialog>` with `showModal()` or a focus-managed overlay |
| Tabs | `<button role="tab">` inside `role="tablist"` — or the APG pattern |

**A `<button>` is for actions; an `<a>` is for navigation.** Swapping them breaks the back button, breaks "open in new tab," and breaks the screen-reader announcement. `onClick` on a `<div>` breaks all of it and announces nothing.

## 2. The accessibility tree

The browser builds two trees from the DOM: the **render tree** and the **accessibility tree**. The second is what assistive technology consumes, and it is computed from elements, ARIA attributes, and computed styles — not from what the page looks like.

| DOM | Accessibility tree |
|---|---|
| `<button>Save</button>` | role `button`, name "Save", focusable, activatable by Enter and Space |
| `<img src="chart.png">` | role `img`, **no name** — announced as "image, unlabeled" |
| `<div role="status">Saved</div>` | role `status`, a polite live region |
| `<div aria-hidden="true">` | **removed** from the tree — and so is everything inside it |

Read the tree, not the pixels. DevTools' Accessibility pane shows the computed role, name, and properties for the selected node. Use it whenever you are unsure whether a change is accessible; it is the same source the screen reader uses.

Two consequences that matter daily:

- **`display: none` and `visibility: hidden` remove content from the tree** — correctly, for content that should be hidden. Do not use them to hide content that is still relevant.
- **`aria-hidden="true"` is a trap on focusable content.** If a focused element is inside an `aria-hidden` subtree, a screen-reader user focuses something that no longer exists. Never put `aria-hidden` on a subtree containing focused elements.

## 3. Keyboard operability and focus order

Everything reachable by mouse must be reachable by keyboard, in an order that matches the visual order.

- **Native interactive elements are focusable; divs are not.** `<div>` needs `tabindex="0"` to receive focus at all, and hand-rolled key handlers to be activated.
- **`tabindex` is a tool with two edges.** A value of `0` puts an element in the natural order. A **positive** value (`tabindex="1"`) overrides the document order, creates a second tab path, and is always wrong. Use `-1` only for programmatic focus (a dialog container, a skip-link target).
- **Focus order follows the DOM order.** Do not fix visual order with `tabindex`; fix the DOM.
- **Every interactive element must show a visible focus style.** `outline: none` with no replacement is a defect — see §4.2.
- **Skip links and landmarks** (§12) let a keyboard user bypass repeated chrome.

```tsx
// Bad: focus jumps out of the list, and the custom control needs three listeners.
{
  rows.map((row, i) => (
    <div key={i} tabIndex={i + 1} onClick={() => select(row)}>{row.name}</div>
  ))
}

// Good: native buttons, DOM order, keyboard activation for free.
{
  rows.map((row) => (
    <button key={row.id} onClick={() => select(row)}>{row.name}</button>
  ))
}
```

Keyboard expectations per control:

| Control | Required keys |
|---|---|
| Button, link | `Enter`; `Space` for buttons |
| Tabs | `←`/`→` between tabs, `Home`/`End`; roving `tabindex` |
| Dialog | `Esc` closes; `Tab` cycles inside (§4) |
| Menu | `↑`/`↓`, `Esc`, type-ahead |
| Disclosure | `Enter`/`Space` toggles `aria-expanded` |
| Combobox | `↑`/`↓`, `Enter`, `Esc`, and text input |

If a custom control needs a key you have not implemented, the native element would have provided it. That is the moment to use the native element.

## 4. Focus management

### 4.1 Dialogs and overlays

A modal dialog must, on open: move focus into it, trap focus inside it, restore focus to the trigger on close, and close on `Esc` and on outside click where the pattern allows.

```tsx
"use client";
import { useEffect, useRef } from "react";

export function Modal({ title, onClose, children }: ModalProps) {
  const ref = useRef<HTMLDivElement>(null);
  const restoreTo = useRef<Element | null>(null);

  useEffect(() => {
    restoreTo.current = document.activeElement;          // remember where we came from
    ref.current?.querySelector<HTMLElement>("[data-autofocus]")?.focus()
      ?? ref.current?.focus();
    return () => {
      (restoreTo.current as HTMLElement | null)?.focus(); // put focus back on close
    };
  }, []);

  const onKeyDown = (event: React.KeyboardEvent) => {
    if (event.key !== "Tab" || !ref.current) return;
    const focusable = ref.current.querySelectorAll<HTMLElement>(
      'a[href], button:not([disabled]), input:not([disabled]), select, textarea, [tabindex]:not([tabindex="-1"])'
    );
    const first = focusable[0];
    const last = focusable[focusable.length - 1];
    if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
    if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus(); }
  };

  return (
    <div className="overlay" onKeyDown={onKeyDown}>
      <div role="dialog" aria-modal="true" aria-label={title} ref={ref} tabIndex={-1}>
        <h2>{title}</h2>
        <button data-autofocus onClick={onClose}>Close</button>
        {children}
      </div>
    </div>
  );
}
```

Prefer the native `<dialog>` element with `showModal()` — it gives the top-layer behaviour, focus trapping, and `Esc` for free, with less code than the above. The above pattern exists for when a library or a design constraint forbids it.

**`aria-modal="true"` is a promise, not an implementation.** It declares that content outside is inert; if background content remains scrollable or focusable, you have lied to the screen reader.

### 4.2 Visible focus

Never remove the focus indicator. Replace it with something visible.

```css
/* Bad: focus is invisible, keyboard users are blind */
.button { outline: none; }

/* Good: a ring that adapts to the surface */
.button:focus-visible {
  outline: 2px solid var(--color-focus-ring);
  outline-offset: 2px;
}
```

`:focus-visible` shows the ring for keyboard and programmatic focus and hides it for mouse clicks — so you no longer have a design reason to remove it. `:focus` shows it always, which is also correct, just noisier.

### 4.3 Route changes

On a client-side navigation the screen reader stays silent: the DOM changed, nothing was announced. Move focus to the new view's heading or container on every route change, and give it a `tabindex="-1"` so it can receive programmatic focus.

```tsx
"use client";
import { usePathname } from "next/navigation";
import { useEffect, useRef } from "react";

export function RouteAnnouncer({ title }: { title: string }) {
  const ref = useRef<HTMLHeadingElement>(null);
  const pathname = usePathname();

  useEffect(() => {
    ref.current?.focus();        // the heading receives focus on navigation
  }, [pathname]);

  return <h1 ref={ref} tabIndex={-1}>{title}</h1>;
}
```

Focus on the heading, not on `<body>` — that gives the user a place to continue reading from the top of the new view.

## 5. ARIA, and the first rule

> **Do not use ARIA if a native element works.** ARIA is a repair layer, not a design system.

The five rules that govern every ARIA attribute you write (https://www.w3.org/WAI/ARIA/apg/practices/):

1. **Prefer the native element.**
2. **Do not change native semantics.** `<button role="heading">` is not a heading; it is a button with a lying role.
3. **Every ARIA control must be keyboard-operable.** A `role="button"` div with no `tabindex` and no key handler is decoration.
4. **Do not put `role="presentation"`/`aria-hidden="true"` on focusable elements** (§2).
5. **Every interactive element must have an accessible name** (§6).

The most common ARIA misuse in real code:

| Misuse | Why it fails |
|---|---|
| `aria-label` on a `<span>` | A span has no interactive role to name |
| `role="button"` on a div with `onClick` | No keyboard, no name — use `<button>` |
| `aria-hidden` on a focused element | Focus into nothing (§2) |
| `aria-expanded` on a button that never collapses | Announces state that does not exist |
| `aria-live="assertive"` on a region that fires constantly | Interrupts the user on every keystroke |
| `role="alert"` on a `<div>` that is always present | The region announces itself once and is then stale |

Radix UI (`https://www.radix-ui.com/primitives/docs/overview/why`) and the WAI-ARIA Authoring Practices are the two places to take the ARIA patterns from. Hand-rolled ARIA on a div is where accessible-name bugs are born.

## 6. Accessible names and descriptions

An accessible name is what the screen reader announces. Compute it in this order:

| Source | Example |
|---|---|
| Native labelling | `<label for="email">Email</label>` |
| `aria-labelledby` | Points at the element that holds the visible label |
| `aria-label` | A string, used when no visible label exists |
| `title` | The last resort — not announced by every screen reader |

```tsx
// No name — announced as "button"
<button onClick={close}><XIcon /></button>

// Named by the visible text — always prefer this
<button onClick={close}>Close</button>

// Icon-only button with a name and no visible label
<button onClick={close} aria-label="Close dialog"><XIcon /></button>
```

Rules:

- **A visible label is better than an invisible one.** `aria-label` and the visible text should agree; when they disagree, voice-control users say the visible word and nothing happens.
- **`aria-labelledby`** is the correct choice when the label already exists in the DOM — it keeps one source of truth.
- **`aria-describedby`** attaches supplementary help text (format hints, error explanations) without polluting the name.
- **Never label a form control with a placeholder.** A placeholder is a hint, disappears on input, and is not a label (§8).
- **Every icon-only control needs a name.** `aria-label`, or `aria-labelledby` pointing at adjacent text.

## 7. Live regions

A live region announces a change without moving focus. Use it for status that appears after an action — "Saved", "3 results", "Payment failed".

| Attribute | Behaviour |
|---|---|
| `aria-live="polite"` | Announces when the user is idle — the default for status |
| `aria-live="assertive"` | Interrupts immediately — only for genuine emergencies |
| `role="status"` | Implicit `aria-live="polite"` — the usual choice |
| `role="alert"` | Implicit `aria-live="assertive"` |
| `role="log"` | For sequential, order-meaningful additions |
| `aria-atomic="true"` | Announces the whole region on change |

**The live region must exist in the DOM before the change.** A region injected with its content announces nothing, because the assistive technology has to be observing it first.

```tsx
// Good: the region is present and empty from the start, then filled
function SaveButton() {
  const [status, setStatus] = useState("");
  return (
    <>
      <button onClick={async () => {
        await save();
        setStatus("Invoice saved.");
      }}>Save</button>
      <p role="status" aria-live="polite">{status}</p>
    </>
  );
}
```

Loading progress (`aria-busy`, a `role="status"` "Loading invoices…") belongs here, not in a `role="alert"`.

## 8. Forms

Forms concentrate accessibility defects: labels, error descriptions, `aria-invalid`, and focus on failure.

```tsx
export function EmailField({ id, error }: { id: string; error?: string }) {
  return (
    <div>
      <label htmlFor={id}>Email address</label>
      <input
        id={id}
        type="email"
        autoComplete="email"
        required
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? `${id}-error` : `${id}-hint`}
      />
      <p id={`${id}-hint`}>We send the receipt here.</p>
      {error && (
        <p id={`${id}-error`} role="alert">
          {error}
        </p>
      )}
    </div>
  );
}
```

| Requirement | Rule |
|---|---|
| **Label association** | `<label for>` matching the input's `id`, or nesting. A placeholder is not a label |
| **`aria-invalid`** | `true` on the field that failed. Absent when valid — `aria-invalid="false"` is noise |
| **Error description** | `aria-describedby` pointing at the message; the message names the problem and the remedy |
| **Error summary** | A `role="alert"` region listing failures, with a link to each field |
| **Focus on failure** | Move focus to the first invalid field, or to the error summary. Never leave focus where it was with an unexplained failed submit |
| **Autocomplete** | `autoComplete` on identity, address, and payment fields so assistive technology can fill them |
| **Required** | The `required` attribute, plus an indication in the label — colour alone is not an indication (§9) |
| **Grouping** | `<fieldset>`/`<legend>` for radio and checkbox groups; a `role="group"` with a label for a custom one |

**Never clear a form on a correctable validation error** — that deletes the user's work and is listed as a defect in `interaction-design.md` §5.

## 9. Colour contrast and non-colour signalling

WCAG 2.2 contrast minimums:

| Content | Ratio |
|---|---|
| Body text, most UI | **4.5:1** against its background |
| Large text (≥ 24 px, or ≥ 18.66 px bold) | **3:1** |
| UI components and graphical objects (icons, focus rings, input borders) | **3:1** |
| Disabled controls | Exempt — but if a disabled control is the only path, the design is wrong (`interaction-design.md` §3) |

Verify the ratio at every combination that actually exists: text on every surface it can land on, borders against both adjacent surfaces, and the dark-mode variants. A token pair that passes on white fails on the raised surface 30 % of the time.

**Colour must never be the only differentiator.** A status dot that is red for failed and green for paid is invisible to a colour-blind user and to a monochrome printout. Pair colour with a shape, a label, a pattern, or an icon:

```tsx
// Bad: colour alone carries the state
<span className={status === "paid" ? "dot dot--green" : "dot dot--red"} />

// Good: colour plus an icon plus text — three redundant channels
<span className="badge">
  {status === "paid" ? <CheckIcon /> : <AlertIcon />}
  {status === "paid" ? "Paid" : "Failed"}
</span>
```

Colour-blindness affects roughly 1 in 12 men. Protanopia and deuteranopia collapse red/green, which is exactly the pair status indicators reach for. Full token-level guidance, including dark mode as a token set rather than an inversion, is in `skills/design/references/color-and-typography.md`.

## 10. Images, media, and `alt`

| Case | `alt` |
|---|---|
| Informative image | A description of the **information**, not the pixels: `alt="Q3 revenue up 12% quarter over quarter"` |
| Decorative image | `alt=""` — removes it from the tree |
| Image as a link/button | The **destination or action**, not the picture: `alt="Download the Q3 report"` |
| Complex image (chart, diagram) | Short alt plus a long description, adjacent text or `aria-describedby` |
| Image containing text | The text itself |
| Background CSS image | Must be decorative; anything informative belongs in the DOM |

```tsx
// Bad: repeats the filename, describes nothing
<Image src="/chart.png" alt="chart" />

// Good: the claim the chart makes, in text, so the data is available either way
<Image src="/chart.png" alt="" />
<p id="chart-desc">Revenue rose from $1.2M in Q2 to $1.35M in Q3, a 12% increase.</p>
```

Do not put text in an image to control its appearance. It cannot be selected, resized, translated, or read.

Video needs captions and a transcript; audio needs a transcript. `next/image` and `next/font` mechanics are in `nextjs.md` §7.

## 11. Reduced motion

Respected motion is an accessibility requirement first and a performance path second.

```css
@media (prefers-reduced-motion: reduce) {
  .panel,
  .sheet,
  .toast {
    transition-duration: 1ms;      /* not 0ms: transitions still fire and resolve */
    animation-duration: 1ms;
    animation-iteration-count: 1;
  }
}
```

```tsx
// Or, in React: remove the motion rather than shorten it
const reduce = useReducedMotion();
<motion.div animate={reduce ? {} : { y: 8 }} />
```

Rules:

- **`transition-duration: 0` breaks `transitionend` handlers.** Use `1ms` so the event still fires.
- **Opacity crossfades are usually acceptable** under reduced motion; movement is not.
- **Auto-playing motion** (carousels, looping video, infinite spinners) is the thing reduced-motion users most need removed.
- **Essential motion** — a loading indicator, a "saved" confirmation — can be replaced by an instant state change, not deleted.

Depth on the preference, including what to keep and how to test it, is in `skills/animations/references/reduced-motion.md`.

## 12. Landmarks, headings, skip links, and tables

**Heading structure.** One `<h1>` per view; do not skip levels (`h2` → `h4` is a defect). Screen-reader users navigate by heading list, so the structure is the table of contents. Use CSS for size, not for level.

```tsx
// Bad: levels chosen for appearance
<h1>Dashboard</h1><h4>Recent orders</h4>

// Good: structure by document outline; the visual scale is a token
<h1>Dashboard</h1><h2>Recent orders</h2>
```

**Landmarks.** `<header>`, `<nav>`, `<main>`, `<aside>`, `<footer>` — one `<main>` per document. They are the regions a screen reader jumps between. A `<div className="sidebar">` offers none of them.

**Skip links.** The first focusable element on every page, visually hidden until focused:

```tsx
<a href="#main" className="skip-link">Skip to main content</a>
...
<main id="main">{children}</main>
```

```css
.skip-link {
  position: absolute;
  left: -9999px;
}
.skip-link:focus {
  left: 1rem;
  top: 1rem;
  z-index: 100;
}
```

**Tables.** Real data tables use `<table>`, `<thead>`, `<th scope="col">`, `<th scope="row">`, and a `<caption>`. A grid of divs is not a table, has no row/column semantics, and gives the user no way to ask which column a value belongs to. Complex tables may carry `aria-describedby` for an explanation.

**Do not use a table for layout.** Ever.

## 13. Testing

Automated tooling catches roughly a third of accessibility defects — the mechanical ones (missing names, contrast, ARIA misuse). The rest require a keyboard and a screen reader.

### 13.1 Automated

```bash
npx @axe-core/cli https://localhost:3000 --tags wcag2a,wcag2aa,wcag21a,wcag21aa
```

```ts
// In a Playwright suite — one pass per route
import { test, expect } from "@playwright/test";
import AxeBuilder from "@axe-core/playwright";

test("invoice page has no axe violations", async ({ page }) => {
  await page.goto("/invoices");
  const results = await new AxeBuilder({ page })
    .withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"])
    .analyze();
  expect(results.violations).toEqual([]);
});
```

Run it at every viewport profile, including the mobile one — responsive behaviour changes the DOM, and a hidden-then-shown control is a new set of rules.

### 13.2 Manual — the keyboard pass

The pass that finds what automation cannot:

1. **Unplug the mouse.** `Tab` through the entire flow. Record every element you cannot reach, and every place focus disappears.
2. **Watch the focus indicator.** If you lose it visually at any point, that is the §4.2 defect.
3. **Operate every control with keyboard only.** Enter/Space on buttons, arrows on tabs and menus, Esc on dialogs.
4. **Trigger every disclosure and check focus returns.**
5. **Submit a form with errors and check focus lands somewhere useful.**
6. **Run a screen reader** (VoiceOver on macOS/iOS, NVDA or Narrator on Windows) through one full flow. If you cannot, state that in the handoff — an untested screen-reader path is a stated gap, not a silent assumption (`RULEBOOK/DELIVERY-STANDARDS.md` §11).
7. **Zoom to 200 %** and check that nothing is lost or overlapped.
8. **Enable reduced motion** and confirm the flow still completes.

**What automation cannot verify:** whether the accessible name is *useful*, whether focus order is *sensible*, whether the heading structure is *correct*, whether a screen reader can complete the task. These are the defects that matter most, and they need a person.

Capture the evidence at the profiles `skills/testing/references/playwright.md` defines, including the keyboard and focus states — a screenshot of a default state proves nothing about the keyboard path.

## 14. Review checklist

- [ ] Every interactive element is a native element, or has a role, a name, keyboard activation, and states.
- [ ] No `role` overriding a native semantic; no `aria-hidden` on a subtree containing focus.
- [ ] Whole flow is operable by keyboard with a visible focus indicator at every step.
- [ ] Dialogs move focus in, trap it, restore it, and close on `Esc`.
- [ ] Route changes move focus to the new view's heading.
- [ ] Every interactive element has an accessible name computed from a visible label where one exists.
- [ ] Live regions exist before their content changes; none are `assertive` without cause.
- [ ] Every field is label-associated; every error sets `aria-invalid` and is described; focus lands on failure.
- [ ] Contrast verified at 4.5:1 / 3:1 across all real surface combinations, in both themes.
- [ ] Colour is never the only channel carrying state.
- [ ] Every image has a correct `alt`; every meaningful icon has a name.
- [ ] `prefers-reduced-motion` honoured with `1ms` durations and removed motion, not shortened motion.
- [ ] Skip link, one `<main>`, one `<h1>`, no skipped heading levels, real tables for data.
- [ ] axe clean at every profile **and** a manual keyboard pass completed (or the gap stated in the handoff).

## 15. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §3.1 — a control hidden by CSS or ARIA is never an authorization decision |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 — the evidence this interface must produce, §11 stated gaps |
| `skills/frontend/references/react.md` | §9–§11 refs, context, error boundaries; §6 effects used for focus management |
| `skills/frontend/references/nextjs.md` | §5 route navigation, §7 `next/image` alt and `next/font` |
| `skills/frontend/references/state-management.md` | §3.2 URL state — the accessible way to preserve a view |
| `skills/design/references/color-and-typography.md` | Contrast ratios as tokens, colour as a redundant channel |
| `skills/design/references/interaction-design.md` | §3 affordances, §6 feedback — the intent these mechanics serve |
| `skills/animations/references/reduced-motion.md` | The preference in depth |
| `skills/testing/references/playwright.md` | Where the axe pass and the keyboard evidence are captured |

## 16. Failure modes

- A `<div onClick>` control: no role, no name, no keyboard path, invisible to assistive technology.
- `outline: none` with no `:focus-visible` replacement, so keyboard users cannot see where they are.
- A modal dialog that does not trap focus, so `Tab` moves into the inert background behind it.
- `aria-modal="true"` on a dialog whose background is still scrollable and focusable.
- A `role="alert"` region injected with its content, announcing nothing because it did not exist beforehand.
- A form that fails validation with no focus movement, so a screen-reader user is told nothing and sees nothing.
- Status conveyed by a colour swatch alone — invisible to a colour-blind user and to a monochrome printout.
- An icon-only button with `alt="icon"` or no name at all.
- A data table built from divs, so no row or column relationship is announced.
- Heading levels chosen for visual size, producing an outline that makes no sense.
- An image of text used to control appearance, which cannot be selected, resized, translated, or read.
- A `tabindex="1"` on the fifth row of a list, creating a second tab order that contradicts the DOM.
- `aria-hidden` on a subtree that still contains the focused element.
- Reduced motion implemented as `transition-duration: 0`, breaking `transitionend` and leaving stale state.
- Declaring the page accessible because axe returned zero violations, with no keyboard pass and no screen reader.