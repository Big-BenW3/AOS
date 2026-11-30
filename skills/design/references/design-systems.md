# Design Systems and Tokens

A design system is the set of decisions that must not be re-made per component. This document defines the token layer, the scope discipline, and when a system should grow.

## 1. The governing rule

> **A coherent design system is a requirement. A massive component library built before the interface requirements are understood is a defect.**

Systems earn their keep by removing repetition. Built speculatively, they add indirection, a vocabulary to learn, and a second place to look for a decision that was already made. See `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3.

## 2. Design tokens

A token is a named decision. Where a value appears in more than one place, or would have to change in more than one place, it is a token.

Establish tokens for:

| Category | What it names |
|---|---|
| **Colour** | Surfaces, text, borders, semantic states, brand |
| **Typography** | Families, sizes, line heights, letter spacing |
| **Font weights** | The small set actually in use |
| **Spacing** | A consistent scale, not ad-hoc values |
| **Radius** | Corner treatment per scale |
| **Shadows** | Elevation as a discrete set |
| **Borders** | Widths and colours |
| **Breakpoints** | The responsive boundaries that actually exist |
| **Elevation** | Depth as a ranked, named set |
| **Motion durations** | Fast, normal, slow — the few values actually used |
| **Z-index layers** | A named stacking order, not integers scattered across files |

### 2.1 Use a consistent token system instead of scattering arbitrary values

The problem tokens solve is not that `#3B82F6` is ugly. It is that `#3B82F6`, `#3b83f6`, `rgb(59 130 246)`, and `--blue-400` are four representations of one decision, and a brand change has to find all four.

```css
/* Bad: a decision, repeated in the only place it is visible */
.button--primary { background: #2563eb; }
.alert--info    { border-color: #2563eb; }
.link           { color: #2563eb; }

/* Good: one decision, one name, many uses */
:root { --color-action-primary: #2563eb; }
.button--primary { background: var(--color-action-primary); }
.alert--info    { border-color: var(--color-action-primary); }
.link           { color: var(--color-action-primary); }
```

The value of the name is not brevity — it is that `--color-action-primary` carries intent, so a future change knows what it is changing. `#2563eb` could be a button, a link, a border, or an accident.

### 2.2 Do not create excessively granular tokens

The opposite failure is real. A token exists when a value is a *decision*; it does not exist when a value is a *measurement*.

```css
/* Bad: measurement masquerading as decision */
--space-4: 4px;  --space-6: 6px;  --space-7: 7px;  --space-8: 8px;
--space-9: 9px;  --space-10: 10px; --space-11: 11px; --space-12: 12px;
--radius-3: 3px; --radius-4: 4px; --radius-5: 5px; --radius-6: 6px;

/* Good: a scale with meaning */
--space-1: 4px;  --space-2: 8px;  --space-3: 12px;
--space-4: 16px; --space-5: 24px; --space-6: 32px; --space-8: 48px;
--radius-sm: 4px; --radius-md: 8px; --radius-lg: 12px; --radius-full: 9999px;
```

If a token has exactly one consumer and no prospect of a second, it is indirection. The test: **would a designer, looking at the two values side by side, consider them the same decision?** `--space-8` and `--space-9` are not two decisions. They are one decision and a rounding error.

## 3. Scope: do not build a massive component library early

A product should have a coherent design system. It should not have 60 generic components before the second screen exists.

**Start with** a clear set of design tokens and a small set of reusable primitives — button, input, surface, dialog, the basics the existing screens actually need.

**Expand when genuine repeated design decisions emerge.** The second real occurrence of a pattern is the signal. Until then, a component that lives next to its only consumer is correct, and it can be promoted later without ceremony.

Premature component libraries fail in a specific way: the primitives are parameterised for variation nobody has requested, so the application's actual components wrap them and override them, and the library becomes a second thing to understand rather than a first thing to use.

## 4. Component layer

Shared component hierarchy, folder structure, and the discipline of what belongs in `ui/` versus in a feature are covered in `skills/frontend/references/component-architecture.md`. The two layers are distinct:

| Layer | Owns | Changes when |
|---|---|---|
| **Tokens** | Values — colour, type, space, radius, shadow, motion | The visual language changes |
| **Primitives** | Behaviour and structure — `Button`, `Input`, `CardSurface` | The interaction pattern changes |
| **Features** | Domain behaviour — `ProductCard`, `InvoiceTable` | The product changes |

Tokens should be consumable by primitives without primitives knowing about features. Feature components may compose primitives. Primitives never reach upward.

## 5. The system in practice

- **One source per decision.** A value exists as a token or as a local literal, never as a mix.
- **Name for intent.** `--color-text-muted` communicates; `--color-gray-500` does not.
- **Scale with gaps.** A spacing scale with visible differences between steps enforces consistency; a near-continuous scale permits drift.
- **Semantic over literal.** Prefer `--color-surface-raised` over `--color-white` — a dark theme is then a token change, not a component audit.
- **Document as you go.** The token list and the primitive set are the documentation. Keep them where a contributor will look.
- **Grow on evidence.** Each addition should be traceable to a real, repeated decision.

## 6. Review checklist

- [ ] Every repeated value has a token.
- [ ] No value exists in two spellings.
- [ ] No token has exactly one consumer and no second prospect.
- [ ] The spacing and radius scales have meaningful gaps.
- [ ] Semantic tokens exist for theme-critical values.
- [ ] The component set matches the requirements that exist today.
- [ ] No component exists for a second customer that has not appeared.
- [ ] Primitives contain no domain knowledge.

## 7. Failure modes

- **The same value in two spellings** — `#2563eb`, `#3b83f6`, `rgb(59 130 246)` for one decision.
- **Tokens that are measurements, not decisions** — `--space-8` and `--space-9` as two tokens.
- **A near-continuous scale** — it permits drift rather than enforcing consistency.
- **Literal rather than semantic tokens** — `--color-white` forces a component audit for dark mode.
- **A component library built before the interface exists** — primitives parameterised for variation nobody requested, then wrapped and overridden by the real components.
- **Primitives that became business-specific** — the library is now a second thing to understand rather than a first thing to use.
- **A token with one consumer and no second prospect** — indirection with no payoff.

## 8. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §3 — the anti-overengineering authority for system scope |
| `skills/design/references/visual-hierarchy.md` | What the type and colour tokens must achieve |
| `skills/design/references/spacing-and-layout.md` | The spacing scale in use |
| `skills/design/references/color-and-typography.md` | The colour and type scales themselves |
| `skills/frontend/references/component-architecture.md` | The component layer, folder structure, documentation |
| `skills/design/references/motion-design.md` | Motion duration tokens |