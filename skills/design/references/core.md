# Design — Core

The entry reference for `skills/design`. Read it first. It establishes what this skill owns, what it does not, when to load it, and the two rules that hold across every file in it: **intuitiveness is an engineering requirement**, and **substantial new user-facing applications get two mockups and a human decision**.

## 1. The governing rule

> **Design is the specification of intent. It is not the decoration applied afterwards, and it is not a layer an engineer may quietly substitute for their own.**

A frontend without design intent produces interfaces that work and are hard to use. A design without an implementable form produces mockups that survive two sprints. The rule that keeps both honest: **design defines the what, `skills/frontend/` implements the how, and neither side may substitute for the other alone.**

## 2. What this skill covers

| Reference | Owns |
|---|---|
| `design-philosophy.md` | Design as communication, restraint, consistency, when to follow a system and when to deviate deliberately |
| `visual-hierarchy.md` | Contrast, grouping, reading order, action priority, the one primary element per view |
| `color-and-typography.md` | Palette structure, contrast requirements, the type scale, measure, fluid type, as tokens |
| `spacing-and-layout.md` | The spacing scale, grid and flex, container queries, mobile-first, breakpoints, layout primitives |
| `motion-design.md` | Motion in the design vocabulary, duration and easing tokens, choreography, reduced-motion as a designed alternative |
| `responsive-design.md` | Mobile-first, content-driven breakpoints, container queries, responsive images and type, navigation pattern change |
| `interaction-design.md` | Intuitiveness, affordances, navigation, feedback, error states, validation |
| `design-systems.md` | Tokens, the primitive layer, and when the system grows |
| `anti-patterns.md` | The failure catalogue, with the reason each pattern fails the user |

## 3. What this skill does not cover

| Not here | Where it lives |
|---|---|
| Writing the markup, state, and rendering behaviour | `skills/frontend/` — `core.md`, `react.md`, `nextjs.md` |
| Accessibility mechanics (ARIA, focus, keyboard) | `skills/frontend/references/accessibility.md` |
| Motion technique: which library, which easing curve, the frame budget | `skills/animations/` |
| Gesture physics and touch interaction on device | `skills/mobile-development/references/native-capabilities.md` |
| Deck and presentation layout | `skills/product-engineering/references/` |
| 3D scenes and shaders | `skills/3d-development/` |
| Test automation and evidence capture | `skills/testing/` |

The boundary is readable in one sentence: **this skill decides that a destructive confirmation is a 480 px sheet with a 180 ms ease-out entrance; `skills/frontend/` decides that it is a focus-trapped `<dialog>` mounted on a client boundary; `skills/animations/` decides that the curve is `cubic-bezier(0.32, 0.72, 0, 1)`.**

Never review a design decision as a technical decision, or the reverse. "The token is wrong" is a design finding. "The token is applied with `style={{}}` instead of a class" is a frontend finding.

## 4. When to load this skill

Load it, in full or by reference, whenever:

1. You are building a new screen, flow, or component and no design specification exists.
2. You are choosing values that will repeat — a colour, a size, a duration, a spacing value.
3. A layout "looks wrong" and the reason is not yet a technical defect.
4. A user has reported that something is confusing, not that it is broken.
5. You are adding a component to a shared library.
6. You are reviewing an interface against `RULEBOOK/DELIVERY-STANDARDS.md` §4 evidence.

Do not load the whole set for a one-line copy change in a component that already has a design pattern. Match the pattern (`RULEBOOK/CODE-QUALITY.md` §2, consistency). The routing table in §8 loads one file per question.

## 5. The two standing rules

### 5.1 Intuitiveness is an engineering requirement

> **An interface that a first-time user cannot operate without instruction has a defect, and that defect is a build item.**

This is not a preference, and it is not the designer's private concern. It is the difference between software that works and software that gets used, and it is verified with the same seriousness as a failing test. The full requirement — the task-first framing, affordances, feedback, error recovery, and the walkthrough method that validates it — is `interaction-design.md`, which is mandatory reading before building any new flow.

Three consequences that are non-negotiable in implementation:

- **Every control communicates its purpose without hover.** Hover is unavailable on touch, on keyboard, and to a large part of the population.
- **Every error message names what happened and what to do next.** "Error 400" explains something the user cannot act on.
- **The primary action is discoverable without instruction.** If a first-time user cannot find it, the disclosure structure is wrong.

### 5.2 Two mockups and a human decision, for substantial new applications

> **For substantial new applications, produce two mockups of meaningfully different composition and present them to the Owner for a decision. Do not build the application first.**

"Substantial" means: a new application surface, a new primary flow, or a redesign of an existing one — work where the cost of choosing wrong is a rebuild, not a re-paint.

The requirement, and what "meaningfully different" excludes:

- **Two compositions, not two colour schemes.** Different information architecture, different hierarchy, different navigation model. A/B of a button colour is not a second mockup; it is a variant of the first.
- **Each must be complete for the primary flow** — the states that break: empty, loading, error, populated with realistic content. A wireframe of the happy path is not a decision input.
- **Present the trade, not the art.** What each composition makes easier, what it makes harder, and what it commits the product to.
- **The decision is recorded** — which was chosen, why, and what was rejected — in the handoff (`RULEBOOK/DELIVERY-STANDARDS.md` §3).

Without a recorded decision, the second mockup is whichever one the implementer remembered, and the product's structure is decided by file order.

## 6. Relationships to other skills

| Skill | The boundary |
|---|---|
| `skills/frontend/` | Design defines intent; frontend implements it. Where they appear to conflict, design governs the *what* and frontend governs the *how* — and a genuine conflict is raised, not silently resolved by either side |
| `skills/animations/` | This skill decides *that* motion exists, what it communicates, and its duration and easing **tokens**. That skill owns the mechanism and the frame budget. Never choose a library here |
| `skills/mobile-development/` | Touch-first interaction, gestures, safe-area, and platform conventions. Design provides the responsive intent; the platform provides what a touch can do |
| `skills/frontend/references/accessibility.md` | Contrast ratios, semantics, and keyboard operability are shared obligations — the colour contrast requirement is a design token decision that an accessibility rule enforces |
| `skills/testing/references/playwright.md` | Turns the design intent into captured evidence at the responsive profiles |

## 7. Design evidence

Interface work is not delivered without captured, reproducible evidence (`RULEBOOK/DELIVERY-STANDARDS.md` §4), at the profiles `skills/testing/references/playwright.md` defines:

- **Initial / default**, **populated with realistic content**, **empty**, **loading**, **error**, **interactive**.
- **Responsive behaviour** — the same view across the breakpoints that exist.
- **The designed states, not the convenient ones.** A screenshot of a full dashboard proves nothing about the empty state, which is the state most users see first.

A screenshot must carry what it proves, how the state was reached, and a descriptive title. A gallery of screenshots without assertions is decoration; the test that produced it is the proof.

## 8. Reference routing

| The question in front of you | Read |
|---|---|
| What does this screen need to accomplish? | `interaction-design.md` §2 |
| Why does this layout feel wrong? | `visual-hierarchy.md` |
| Is this colour combination legal? | `color-and-typography.md` §3 |
| What spacing value should this use? | `spacing-and-layout.md` §1–§2, `design-systems.md` §2 |
| Does this work on a phone? | `responsive-design.md` |
| How long should this transition be? | `motion-design.md` §2, `skills/animations/references/easing-and-timing.md` |
| Should we add a component to the library? | `design-systems.md` §3, `component-architecture.md` §5 |
| Is this a known anti-pattern? | `anti-patterns.md` |
| Is the interface intuitive? | `interaction-design.md` §8 |

## 9. Reference sources

| Topic | Link |
|---|---|
| React — the documented learning path | https://react.dev/learn |
| Tailwind CSS | https://tailwindcss.com/docs |
| Radix UI primitives | https://www.radix-ui.com/primitives/docs/overview/why |
| WCAG 2.2 — contrast and accessible text | https://www.w3.org/TR/WCAG22/ |
| WAI-ARIA Authoring Practices | https://www.w3.org/WAI/ARIA/apg/ |
| web.dev — Core Web Vitals | https://web.dev/articles/vitals |
| MDN — responsive images (`srcset`, `sizes`) | https://developer.mozilla.org/en-US/docs/Web/HTML/Responsive_images |

**Version discipline.** Verify the installed version before relying on a design-adjacent API — Tailwind major versions have renamed arbitrary-value syntax and container-query utilities, and browser support for container queries and `:has()` is now broad but not universal (`RULEBOOK/CORE.md` §6, non-negotiable 2).

## 10. Review checklist

- [ ] The task the interface serves is named, and the composition is organised around it (`interaction-design.md` §2).
- [ ] One primary element or action per view, and it is unambiguous (`visual-hierarchy.md` §6).
- [ ] Every repeated value comes from a token; no ad-hoc colour, size, or duration (`design-systems.md` §2).
- [ ] Contrast verified at the required ratio across all real surface combinations (`color-and-typography.md` §3).
- [ ] Colour is never the only channel carrying state.
- [ ] Spacing comes from the scale, with the gaps intact (`spacing-and-layout.md` §1).
- [ ] The layout survives its smallest and largest content, not just its placeholder.
- [ ] Motion has a purpose, a token duration, and a designed reduced-motion alternative (`motion-design.md`).
- [ ] The mobile view preserves the workflow rather than compressing the desktop one (`responsive-design.md` §9).
- [ ] Substantial new work has two meaningfully different mockups and a recorded human decision.
- [ ] Empty, loading, and error states are designed, not blank panels.
- [ ] Evidence captured at the required profiles with assertions.

## 11. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/CORE.md` | §1.3 — the user's outcome is the standard, not the code's existence |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §3 anti-overengineering — the authority for not building a speculative component library |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 visual proof, §3 the recorded decision |
| `skills/frontend/references/core.md` | The implementation layer, and its routing table |
| `skills/frontend/references/accessibility.md` | Keyboard and assistive-technology requirements the design must satisfy |
| `skills/animations/SKILL.md` | Mechanism selection for the motion this skill specifies |
| `skills/testing/references/playwright.md` | How design intent becomes evidence |

## 12. Failure modes

- Designing the happy path only, and discovering the empty state during implementation.
- Two mockups that differ by a colour scheme, presented as a choice.
- A design reviewed as a technical artifact — "the token value" argued as a code convention rather than a decision.
- A token added for a value with one consumer and no second prospect (`design-systems.md` §2.2).
- Declaring an interface done because it looks attractive, with no walkthrough (`interaction-design.md` §8).
- Motion added because the element felt static, with no purpose it serves.
- A mobile layout that is the desktop layout narrowed to one column.
- Evidence captured only in the populated desktop state.
- The Owner never asked, and the second composition silently discarded.