---
name: design
description: Use when building or reviewing any user-facing interface — visual hierarchy, colour and typography, spacing and layout, responsive behaviour, interaction design, and motion intent. Also use when producing the two mandated mockup directions for a substantial new application, when an interface is confusing rather than broken, or when establishing or extending a design system.
---

# Design

## 1. Skill identity and objective

This skill decides what an interface must be: its intent, hierarchy, tokens, and behaviour. It does not write the markup — `skills/frontend/` implements what is decided here. Design is the specification of intent, not the decoration applied afterwards, and not a layer an engineer may quietly substitute for their own.

The governing rule:

> **Intuitiveness is an engineering requirement, not a design preference.**

An interface a first-time user cannot operate without instruction has a defect, and that defect is a build item. It is verified with the same seriousness as a failing test (`references/interaction-design.md`, which is mandatory reading before building any new flow).

The second standing rule applies to substantial new applications:

> **Two mockups of meaningfully different composition, and a recorded human decision, before substantial production UI is built.**

## 2. Activation conditions

Load this skill when the work involves any of:

- A new screen, flow, or component and no design specification exists.
- A value that will repeat — a colour, a size, a duration, a spacing value (`references/design-systems.md`).
- A layout that "looks wrong" where the reason is not yet a technical defect (`references/visual-hierarchy.md`).
- A user reporting confusion rather than breakage (`references/interaction-design.md`).
- Adding a component to a shared library.
- A substantial new application surface, a new primary flow, or a redesign — which triggers the two-mockup workflow in §7.
- Reviewing interface work against `RULEBOOK/DELIVERY-STANDARDS.md` §4 evidence.

Do not load the whole set for a one-line copy change in a component that already has a design pattern — match the pattern (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9). An existing product with an established brand follows the existing system: match its tokens, spacing, and type, and record the deviations you propose rather than restarting branding.

## 3. Engineering principles

1. **Design is communication, not decoration.** Every element either carries meaning or costs attention (`references/design-philosophy.md` §2).
2. **The user's needs over the implementer's convenience** — and over the portfolio's novelty (`references/design-philosophy.md` §3–§4).
3. **One primary element or action per view.** If two things compete, neither is primary (`references/visual-hierarchy.md` §5).
4. **Colour is never the only channel** carrying state, and contrast is a requirement, not a preference (`references/color-and-typography.md` §3–§4).
5. **Every repeated value comes from a token**, and motion has a purpose, a token duration, and a designed reduced-motion alternative — an ad-hoc value is a design decision nobody can review, and motion without a purpose is decoration that costs frames (`references/design-systems.md` §2.1, `references/motion-design.md` §2, §7).
7. **Mobile is a designed experience, not a compressed desktop**, and consistency with a genuine established system beats novelty — deviate deliberately, record the deviation, or not at all (`references/responsive-design.md` §9, `references/design-philosophy.md` §5–§6).

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Intent | The task the interface serves is named, and the composition is organised around it |
| Hierarchy | Contrast, grouping, proximity, reading order, and action priority resolved deliberately |
| Colour | A structured palette of semantic tokens; contrast verified across every real surface combination; dark mode as a token set, not an inversion |
| Typography | A type scale, a measure, defined leading, weight and tracking discipline, a bounded number of families, fluid sizes where the content warrants |
| Spacing and layout | A spacing scale with its gaps intact; grid or flex chosen for the content; container queries where the component is the context |
| Responsive | Content-driven breakpoints; navigation pattern changes across sizes; no horizontal overflow; safe-area respected |
| Interaction | Affordances legible without hover; feedback on every action; error messages that name what happened and what to do next; recovery always available |
| Motion | Duration and easing tokens; choreography that moves one thing at a time; reduced motion as a designed alternative |
| States | Initial, populated with realistic content, empty, loading, error, and interactive — designed, not defaulted blank panels |
| Evidence | Interface claims captured at the responsive profiles with assertions (`RULEBOOK/DELIVERY-STANDARDS.md` §4) |

## 5. Decision-making guidance

The first decision is whether this work needs new design at all.

| Symptom | Correct answer |
|---|---|
| "A brand-new application surface, a new primary flow, or a redesign" | Yes — run the two-mockup workflow in §7. Substantial means the cost of choosing wrong is a rebuild, not a re-paint. |
| "A new screen inside an existing, established product" | Match the existing system. Restart branding on an established brand is a Level 3 change to what an existing user experiences (`RULEBOOK/CORE.md` §4.2). |
| "A component that differs slightly from an existing one" | Consistency first. Add a variant only with a stated reason the existing component cannot serve. |
| "A new token for this value" | Not for a value with one consumer and no second prospect (`references/design-systems.md` §2.2). |
| "A motion treatment because the element felt static" | Not until you can name what the motion communicates. |
| "A dark-mode version" | A second token set, not an inverted filter. |

Mechanism decisions — which font, which grid, which breakpoint set, which easing curve — are Level 2: investigate, recommend, state the trade-off, proceed, record it. **Motion mechanism selection (CSS vs spring vs WAAPI vs library) is not a design decision** — it belongs to `skills/animations/`. Constraint, contrast, and accessible names are shared obligations with `skills/frontend/references/accessibility.md`.

## 6. Native language/framework capabilities

- **Design tokens** — colour, spacing, type, radius, elevation, motion, and breakpoints as one named system the frontend consumes (`references/design-systems.md` §2), plus HTML/CSS/JS mockups: the static, self-contained artifact the two-mockup workflow produces.
- **Colour and type systems** — semantic over literal naming, neutral ramps, a single reserved accent, contrast ratios, dark mode as a token set, the type scale, measure and leading, tracking and weight, variable and web fonts, fluid type (`references/color-and-typography.md` §2–§3).
- **Layout primitives and responsive behaviour** — grid and flex, container queries, breakpoint tokens, density, safe-area, content width and measure, mobile-first, the navigation pattern change, responsive images and type (`references/spacing-and-layout.md`, `references/responsive-design.md`).
- **Motion intent** — what motion communicates, choreography and stagger, entrance and exit as designed states, loading and progress states, reduced motion (`references/motion-design.md`).

## 7. Recommended implementation patterns

- **The two-mockup workflow for substantial new applications**, in this order:
  1. **Understand the product** — who uses it, what they are trying to accomplish, and what "done" means for them (`references/interaction-design.md` §2).
  2. **Three logo/brand directions** where branding is not yet established — three, so the decision is a comparison rather than a single artifact.
  3. **Inspiration research** from `inspiration/` — see below.
  4. **The design system** — tokens, primitives, and the type and colour scales the directions will be built with (`references/design-systems.md`).
  5. **Two complete HTML/CSS/JS mockup directions across the whole flow** — not two landing pages. Each must cover the primary flow and the states that break it: empty, loading, error, populated with realistic content.
  6. **Present both, with the trade** — what each composition makes easier, what it makes harder, and what it commits the product to.
  7. **Obtain approval before substantial production UI is written**, and record which was chosen, why, and what was rejected (`RULEBOOK/DELIVERY-STANDARDS.md` §3).
- **`inspiration/` is the reference-image folder** at `skills/design/inspiration/`. List what is there before designing; select the references that apply and say which and why. Record what is being learned from each source — the specific transferable principle ("a 12-column grid with a 4-column sidebar that collapses below 1024px", "a single accent reserved for primary actions") — and cite the references considered in the proposal. Extract the principle; never reproduce the image, and never treat a generated image as a direction.
- **Tokens before components.** A token with one consumer is not a token yet.
- **Designed states, not convenient ones.** The empty state is the state most users see first.
- **Deliberate deviation, recorded** — a second way to do the same thing costs more than the inconsistency it fixes (`references/design-philosophy.md` §5).

## 8. Anti-patterns

- **Two mockups that differ by a colour scheme**, presented as a choice. A/B of a button colour is a variant of the first mockup, not a second composition.
- **A mockup of the happy path only**, with the empty state discovered during implementation.
- **Generic gradient-heavy aesthetics** — decoration standing in for hierarchy.
- **Placeholder or `lorem` data shipping** — a design that only works with invented content:

```html
<!-- Bad: the layout is only correct for content that will never exist -->
<p class="card-body">Lorem ipsum dolor sit amet, consectetur adipiscing elit.</p>
```

- **Hamburger menus on desktop**, where a persistent nav costs nothing.
- **Auto-rotating carousels, infinite scroll with no pagination fallback, and icon-only controls whose purpose only appears on hover**:

```css
/* Bad: the affordance exists only for a mouse */
.icon-btn::after { content: attr(data-label); opacity: 0; }
.icon-btn:hover::after { opacity: 1; }
```

- **Colour-only status** — a green/red dot with no second channel.
- **Six typefaces, and inconsistent spacing** — two anti-patterns that ship together.
- **The Owner never asked**, and the second composition silently discarded, so the product's structure is decided by file order.

## 9. Good and bad examples

### Bad — everything emphasised, ad-hoc values, no states

```html
<section class="hero" style="background: linear-gradient(135deg, #7c3aed, #2563eb)">
  <h1 style="font-size: 44px; font-weight: 800; letter-spacing: -0.03em;">
    The Future of Everything
  </h1>
  <p style="font-size: 18px; margin-top: 17px; color: #94a3b8;">
    Lorem ipsum dolor sit amet, consectetur adipiscing elit.
  </p>
  <button style="background: #f59e0b; padding: 13px 19px;">Get Started</button>
  <button style="background: #ec4899; padding: 13px 19px;">Learn More</button>
</section>
```

Four failures: a gradient doing the work of hierarchy, two equally loud primary buttons, ad-hoc spacing and sizes that no token owns, and placeholder content. Nothing in this markup survives contact with real data.

### Good — tokens, one primary, states designed

```html
<section class="hero">
  <p class="eyebrow">Project analytics</p>
  <h1 class="hero__title">See where the week went</h1>
  <p class="hero__lede">Every task, grouped by the outcome it moved.</p>
  <div class="hero__actions">
    <button class="btn btn--primary">Create your first project</button>
    <button class="btn btn--ghost">See a sample</button>
  </div>
</section>
```

```css
:root {
  --space-3: 12px; --space-4: 16px; --space-6: 24px; --space-8: 32px;
  --text-lg: 1.25rem; --text-xl: 1.75rem; --text-3xl: 2.5rem;
  --color-accent: oklch(0.62 0.19 255); --color-surface: oklch(0.98 0.01 255);
  --duration-fast: 120ms; --ease-out: cubic-bezier(0.32, 0.72, 0, 1);
}

.hero { background: var(--color-surface); padding: var(--space-8) var(--space-4); }
.hero__title { font-size: var(--text-3xl); font-weight: 600; letter-spacing: -0.02em; }
.btn--primary { background: var(--color-accent); }   /* the one accent, on the one primary */
.btn--ghost { background: transparent; }             /* secondary reads as secondary */
```

Every repeated value is a token, exactly one action is primary, and the same structure carries the empty state ("Create your first project") rather than a blank panel. Contrast is then verified at the required ratio, not assumed.

## 10. Performance considerations

- **Layout shift is a design failure**, not a frontend bug: reserve space for images, fonts, and injected content (`references/spacing-and-layout.md` §8, `skills/frontend/references/performance.md` §3).
- **Fonts and images are a weight budget.** Choose families and sizes knowing what ships (`references/color-and-typography.md` §3.6)).
- **Density is a real design lever** — achieve it through spacing steps and hierarchy, not by shrinking type below legibility (`references/spacing-and-layout.md` §5) — and motion costs frames: budget it, because a choreographed entrance on a long list is a jank budget (`references/motion-design.md` §4, `skills/animations/`).
- **Responsive behaviour is measured at the profiles**, not assumed at one width (`references/responsive-design.md` §11`, `skills/testing/references/playwright.md`).

## 11. Security considerations

- **Dark patterns are not a design decision.** Do not design a confirmation that hides the destructive option, a cancel path that costs more than the subscribe path, or consent that is pre-checked (`references/anti-patterns.md` §11)).
- **Contrast is an accessibility control**, enforced by `skills/frontend/references/accessibility.md` §9 and WCAG — treat the ratio as a requirement.
- **Privacy is a design surface.** What data a form asks for, what a screen displays, and what a default is are design decisions with retention and disclosure consequences (`RULEBOOK/SECURITY.md` §7–§8)).
- **No client-side secrecy.** Nothing the interface "hides" is protected by being hidden (`RULEBOOK/SECURITY.md` §3.1)).
- Where a design preference appears to conflict with a security or accessibility rule, **the security rule holds** and the conflict is raised (`RULEBOOK/CORE.md` §7)).

## 12. Testing expectations

- **Validate intuitiveness by walkthrough.** Hand the flow to someone who has not seen it, or walk it yourself as that person: can the primary action be found without instruction, can every error be recovered from (`references/interaction-design.md` §8))?
- **Evidence at the responsive profiles** — desktop, tablet, mobile — with assertions, per `skills/testing/references/playwright.md` §2–§5.
- **Cover the states that break**: initial, populated with realistic content, empty, loading, error, interactive, and the responsive transition itself (`references/responsive-design.md` §11)).
- **Never substitute a screenshot for an interaction test.** The gallery proves states; the test proves the user can reach them (`skills/testing/references/playwright.md` §6)).
- **Screenshots carry what they prove** — a descriptive title, the state, and how it was reached. A gallery without assertions is decoration.

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 visual proof; §3 the recorded mockup decision |
| `RULEBOOK/CORE.md` | §1.3 the user's outcome is the standard; §4.2 branding and behaviour changes to an existing product are Level 3 |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §3 anti-overengineering — the authority for not building a speculative component library |
| `RULEBOOK/DECISION-MAKING.md` | §5 recording the reasoning behind a design choice |
| `skills/frontend/` | Implements this skill's intent; a conflict is raised, not silently resolved by either side |
| `skills/frontend/references/accessibility.md` | Semantics, keyboard, focus, and contrast — the mechanics this skill's decisions must satisfy |
| `skills/animations/` | Owns motion mechanism and the frame budget; this skill owns the tokens and the intent |
| `skills/mobile-development/` | Touch-first conventions, gestures, and safe-area |
| `skills/3d-development/` | Scene and shader design where the interface is dimensional |
| `skills/testing/references/playwright.md` | How design intent becomes captured evidence |
| `skills/design/inspiration/` | The reference-image folder used in the mockup workflow |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry doc: the governing rule, the two standing rules, the skill boundaries, reference routing, and design evidence | Starting any design work |
| `references/interaction-design.md` | Understanding the user before designing, affordances, predictable navigation, reducing cognitive load, feedback and recovery, unintuitive vs intuitive worked examples, validating intuitiveness | Building any new flow — mandatory before implementation |
| `references/design-philosophy.md` | Design as communication, the user's needs over convenience, restraint, consistency and the cost of novelty, when to follow a system, brand identity vs usability | Deciding whether to follow or deviate from an established system |
| `references/visual-hierarchy.md` | The four contrasts, grouping and proximity, reading order, action priority, density and whitespace, focal points, how hierarchy fails | Any composition "feels wrong" |
| `references/color-and-typography.md` | Semantic colour, palette structure, contrast as a requirement, colour never the only channel, dark mode as a token set, the type scale, measure and leading, tracking, variable and web fonts, fluid type | Choosing colours or type |
| `references/spacing-and-layout.md` | The spacing scale and its gaps, grid and flex, container queries vs media queries, breakpoint tokens, density, safe-area, content width and measure, layout shift as a design failure | Any layout decision |
| `references/responsive-design.md` | Mobile-first, fluid vs fixed, content-driven breakpoints, container queries, the navigation pattern change, responsive images and type, touch and pointer, testing profiles | Any interface that runs at more than one size |
| `references/motion-design.md` | Motion tokens, what motion communicates, choreography and stagger, entrance and exit as states, loading and progress, reduced motion as a designed alternative | Any motion decision |
| `references/design-systems.md` | Tokens, granularity discipline, the primitive layer, when the system grows, the component layer | Establishing or extending a design system |
| `references/anti-patterns.md` | The failure catalogue — generic gradient aesthetics, everything emphasised, hamburger on desktop, auto-rotating carousels, lorem data, colour-only status, icon-only controls, dark patterns, inconsistent spacing, six typefaces, decorative motion | Reviewing any interface |

## 15. Completion and quality criteria

A design artifact is complete when:

- [ ] The task the interface serves is named, and the composition is organised around it.
- [ ] Intuitiveness was validated by walkthrough, not asserted.
- [ ] Substantial new work has two meaningfully different mockups and a recorded human decision — which was chosen, why, and what was rejected; an established product's system was followed, with any deviation recorded.
- [ ] One primary element or action per view, unambiguous.
- [ ] Every repeated value comes from a token; no ad-hoc colour, size, or duration.
- [ ] Contrast verified at the required ratio across all real surface combinations; colour is never the only channel.
- [ ] Spacing comes from the scale, with the gaps intact, and the layout survives its smallest and largest content.
- [ ] The mobile view preserves the workflow rather than compressing the desktop one.
- [ ] Motion has a purpose, a token duration, and a designed reduced-motion alternative.
- [ ] Empty, loading, error, and populated-with-realistic-content states are designed.
- [ ] Inspiration sources are cited with the principles taken from each, and nothing was reproduced.
- [ ] Evidence captured at the responsive profiles with assertions, each screenshot carrying what it proves (`RULEBOOK/DELIVERY-STANDARDS.md` §4).