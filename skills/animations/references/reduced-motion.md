# Reduced Motion

`prefers-reduced-motion` is a user preference, set at the operating-system level, that asks the interface to reduce or remove non-essential motion. It is a health and accessibility requirement — large motion triggers vestibular symptoms in people with vestibular disorders — and it is a stated requirement in `skills/animations/SKILL.md` §3.6, not an enhancement.

The correct treatment is **removing the movement, not making it faster.** A slide becomes a cross-fade; a transform becomes an opacity change; an infinite loop stops. Speeding a 400ms slide up to 100ms does not help someone whose symptoms are triggered by the movement itself.

## 1. The query

```css
@media (prefers-reduced-motion: reduce) {
  /* the treatment */
}
```

In JavaScript:

```js
const query = window.matchMedia("(prefers-reduced-motion: reduce)");
query.matches;                       // true when the preference is set
query.addEventListener("change", (e) => { /* the preference changed */ });
```

- **The values are `reduce` and `no-preference`.** `reduce` is what you handle; `no-preference` is the default and means no opinion.
- **The preference can change while the page is open** (the user toggles the OS setting). `matchMedia`'s `change` event is how you notice; a value read once at module load goes stale.
- **Read the query at the moment of the animation**, not only at mount. An animation that starts after the preference changed must respect the new value.
- **It is not available in server-side rendering.** `window` does not exist; read it in an effect, never during the first render (`references/framer-motion.md` §8 on `useReducedMotion`, which handles this).

The sibling preference `prefers-reduced-transparency` exists and is handled in CSS the same way, for cases where translucency is the barrier.

## 2. What the query means, and what it does not

**It means:** the user has asked for less motion. That is all you know. It does not tell you *which* motion is problematic, how severe it is, or whether the user wants no motion or merely less of it.

**What it excludes / includes in practice:**

| Affected (large or vestibular-triggering motion) | Not affected by the query (usually still fine) |
|---|---|
| Parallax, scale, translate, rotate on large surfaces | Opacity fades and cross-fades |
| Zoom and dramatic scale changes | Colour changes |
| Scroll-jacking, smooth scrolling, `scroll-behavior: smooth` | Instant state changes |
| Autoplaying video with large movement | Small opacity transitions |
| Infinite loops, drifting, bobbing, floating | Focus rings and colour feedback |
| 3D camera movement, turntable rotation | Layout changes applied instantly |

**The dividing line is whether the motion moves the user's visual field.** A cross-fade changes what is on screen without moving where it is. That is why opacity is the primary reduced-motion substitute and is safe.

**Two things the query does not do:**

1. **It does not disable CSS animations for you.** `@keyframes` play regardless. The treatment is yours to write.
2. **It does not make a slow animation acceptable.** Speed is not the axis. A 60ms slide is still a slide.

## 3. The treatment in CSS

Remove the movement. Replace it with something that does not move.

```css
.modal-backdrop {
  animation: fade-in 200ms ease-out both;
}
.modal-panel {
  animation: slide-up 240ms cubic-bezier(0.32, 0.72, 0, 1) both;
}

@media (prefers-reduced-motion: reduce) {
  .modal-backdrop { animation: fade-in 200ms ease-out both; }   /* kept: no movement */
  .modal-panel { animation: fade-in 120ms ease-out both; }       /* slide → cross-fade */
}

/* Inline style, in the stylesheet, so the resting state is declared: */
@media (prefers-reduced-motion: reduce) {
  * { scroll-behavior: auto !important; }
}
```

The pattern, in three steps:

1. **Keep anything that fades or changes colour.** Opacity is the substitute, not the casualty.
2. **Remove anything that translates, scales, or rotates.** Replace it with the fade that was always there, or with an instant state change.
3. **Declare the resting state in CSS**, so removing the animation leaves a correctly-styled element rather than a mid-animation one.

```css
/* Bad: the entrance's end state exists only inside the keyframes */
.card { animation: enter 240ms ease-out; }

/* Good: the resting state is declared; the animation is a bonus */
.card { opacity: 1; transform: none; }
.card[data-loading="true"] { opacity: 0; transform: translateY(12px); }
```

Pairs with the `fill-mode` trap in `references/css-keyframes.md` §7: `animation: none` on an element whose end state is only in the keyframes reverts that element.

### Transitions

```css
.panel { transition: transform 220ms cubic-bezier(0.32, 0.72, 0, 1), opacity 160ms ease-out; }

@media (prefers-reduced-motion: reduce) {
  .panel { transition: opacity 120ms ease-out; }   /* transform dropped, opacity kept */
}
```

### Infinite animations

```css
@media (prefers-reduced-motion: reduce) {
  .spinner { animation: none; }                     /* a static indicator, not a stopped one */
  .pulse   { animation: none; }
  .drift   { animation: none; }
}
```

**An infinite animation left running under the preference is the most common reduced-motion defect in interface code.** It is also the most persistent: it runs for the life of the page.

## 4. The treatment in JavaScript

```ts
const prefersReducedMotion = () =>
  window.matchMedia("(prefers-reduced-motion: reduce)").matches;

function reveal(el: HTMLElement) {
  if (prefersReducedMotion()) {
    el.style.opacity = "1";          // the end state, applied instantly
    return;
  }
  el.animate([{ opacity: 0 }, { opacity: 1 }],
    { duration: 180, easing: "ease-out" });
}
```

Two rules:

- **The end state must still be reached.** Removing the motion is not skipping the state change. Set opacity directly, apply the class instantly, move the element.
- **Read the query at the moment of the animation**, not at module load (see §1).

WAAPI does not honour the preference for you — there is no global switch that suppresses `element.animate()`.

## 5. What still works

Under the preference, these remain correct and should not be removed:

- **Opacity fades and cross-fades.**
- **Colour changes** — background, text, border, focus rings.
- **Instant state changes.** The panel opens immediately. The tab switches immediately.
- **Small, local motion that does not move the visual field** — a checkmark stroke, a small icon pivot. Apply judgement, and prefer to remove when unsure.
- **Progress and status indicators rendered without movement** — a static bar, a text percentage.
- **Essential motion.** Motion that conveys information the user cannot otherwise get — a drag's live position, a scroll position indicator, a physics simulation whose state is the content. Do not remove the information; restructure it to not move the field, if you can.

## 6. The exceptions

These are judgement calls, and they must be stated in the handoff when used:

- **Essential, user-controlled motion.** A drag that follows the finger is the user's own input, not a decorative animation. The user is causing the movement and can stop it.
- **Motion that is the content.** A physics demo, a 3D interaction whose state *is* the information (`skills/3d-development/references/animation.md` §8). Removing it destroys the feature; the obligation is a non-motion equivalent, not a deletion.
- **A single, sub-100ms confirmation.** A 90ms press feedback is below the threshold of conscious perception and is not a vestibular trigger. This one is genuinely safe — but it is the exception, not the rule.

Each of these should be a deliberate, written decision, not an assumption.

## 7. Testing

- **Set the preference and check the page.** On macOS: System Settings → Accessibility → Display → Reduce motion. On Windows: Settings → Accessibility → Visual effects → Animation effects. Chrome DevTools's "Emulate CSS media feature" renders tab can emulate `prefers-reduced-motion` without changing the OS.
- **Test that the *state* still changes.** A reduced-motion path that skips the state change is a broken page, not an accessible one.
- **Test the resting state.** Remove every animation and confirm the page is styled correctly — that is exactly what reduced-motion users see.
- **Test a change of preference while the page is open** if the application has long-lived animations.
- **Test the fallback where the query is unavailable** (older browsers): the page should be the un-animated version, which is always safe.

## Failure modes

- **Speeding the animation up instead of removing the movement.** A 100ms slide still moves the visual field.
- **`transition-duration: 0` everywhere** under the query, which produces instant jumps rather than considered substitutes and loses the cross-fade that was available.
- **An infinite animation left running**, because the entrance was handled and the loop was not.
- **`scroll-behavior: smooth` left on**, so every anchor jump animates.
- **The preference read once at module load**, so a change while the page is open is ignored.
- **A `matchMedia` read during SSR**, throwing on `window`.
- **The end state skipped.** The panel never opens; the fade never completes.
- **The resting state existing only inside keyframes**, so `animation: none` reverts the element.
- **Opacity removed as well as the transform**, so the element appears with no transition at all and the user loses the continuity they were allowed to keep.
- **WAAPI animations assumed to honour the query automatically.**
- **A reduced-motion branch that only covers the entrance**, and not the exit, the loop, or the camera move.
- **No test with the preference actually set**, so the branch was never executed.