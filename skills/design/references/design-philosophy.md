# Design Philosophy

Design is communication. Every screen is an argument that the user should do one particular thing next, made with the smallest number of elements that can carry it. This document establishes what the argument is for, and the restraint that keeps it honest.

## 1. The governing rule

> **Design serves the user's task. It does not serve the implementer's convenience, the brand's novelty, or the reviewer's impression of ambition.**

The default failure is structural, not aesthetic. An engineer builds the interface the data model makes easy — the order form mirrors the database, the dashboard shows every field the API returns, the navigation reflects the frontend routes — and then asks the user to understand it. The user does not care about the data model. They came to do one thing. `interaction-design.md` §2 is the method for finding out what that is; this document is the posture that makes the method stick.

## 2. Design is communication, not decoration

Every element on a screen is making one of five statements. Ask which, and the element either earns its place or does not.

| Statement | Example |
|---|---|
| **This is what this is** | A heading, a label, a card boundary |
| **This is what you can do** | A button, a link, a checkbox |
| **This is what happened** | A status badge, a toast, a result count |
| **This is where you are** | Nav highlighting, breadcrumbs, tab state |
| **This is more important than that** | Contrast, size, space, position |

An element that makes none of these statements is decoration. Decoration is not forbidden — it carries brand, and brand is a legitimate statement — but it is the first thing to remove when a screen is busy, and it never outranks the four statements above it.

The test: **remove the element and see whether the user can still complete the task.** If they can, it was decoration, and it either becomes a brand decision that is stated or it goes.

## 3. The user's needs over the implementer's convenience

These are the same decisions, made two ways. The second column is always available, always cheaper today, and always more expensive across the product's life.

| Implementer's convenience | The user's need |
|---|---|
| Expose the API's status enum (`payment_pending_review`) | Use the user's word: "Waiting for review" |
| One form with 40 fields because the schema is flat | Grouped steps, with the advanced set disclosed |
| A dashboard with every available widget | The three numbers the task actually needs |
| Validation errors on a summary page after submit | Field-level errors, before submit where possible |
| Empty state = a blank panel | A meaningful next step |
| A generic "Continue" button | A button named for its action |
| Falling back to raw identifiers when a name is long | A truncation that still identifies the thing |

The measure is not politeness. It is the task: **the interface is judged by whether the user can do the thing without help**, and every convenience taken at the user's expense is a support ticket with a delay attached.

## 4. Restraint

Restraint is not minimalism as a style. It is the discipline of not spending the user's attention without a reason.

Three restraint rules that hold across every layer:

1. **Spend attention sparingly.** Emphasis is a finite resource per view. The second bold red thing on a screen dilutes the first.
2. **Add elements only when the need is proven.** A component added because it might be needed is a component to maintain, document, test, and eventually delete (`design-systems.md` §3).
3. **Solve with the fewest elements, then verify it is actually usable.** Fewest is not a goal in itself — an interface so spare that the user must guess is not restrained, it is incomplete (`visual-hierarchy.md` §4).

The failure is symmetric. Too much and the user cannot find the primary action; too little and they cannot tell what the control does. Both are defects and neither is fixed by adding or removing more.

## 5. Consistency, and the cost of novelty

> **The same action in different places should look and behave the same way. Novelty is a decision, not an accident.**

Consistency is what lets a user apply what they already learned. Once they have learned that a red badge means failed, the next red badge costs nothing to read. Every deviation re-charges them.

**The cost of novelty is paid at three points:** the user learns the new pattern, every subsequent instance of it re-teaches it, and the one place it differs from the established pattern produces a bug report that will live as long as the product.

Deviate deliberately, and only when:

| When novelty is justified | When it is not |
|---|---|
| The established convention contradicts the actual task | It looks fresher |
| The pattern is new to the product and there is no convention yet | The designer has seen it elsewhere |
| The variant resolves a genuine ambiguity the convention creates | A single screen wants to feel special |
| It is a defined exception, documented, with a reason | It was faster than following the system |

Two buttons that look identical and behave differently are a defect. Two buttons that look different and behave the same are a missed opportunity for the user's learned vocabulary.

## 6. When to follow an established system, and when to deviate

Follow the system by default. The system encodes every decision already made, and re-deciding a settled decision is expense without information.

The decision procedure:

1. **Is there an existing pattern for this need?** If yes, use it, and change it only through the system (`design-systems.md` §3).
2. **Does the existing pattern actually fail here?** Not "could be better" — fail, with a defined user consequence.
3. **Is the failure local or systemic?** A local deviation, documented in place, is cheap. A systemic one is a system change and goes through the system.
4. **Can the system express the deviation as a variant?** If yes, add the variant. If it requires flags and conditionals, the abstraction is failing (`component-architecture.md` §3).

```tsx
// Bad: a one-off that re-decides the button, and will diverge in two sprints
<button className="bg-[#7c5cff] rounded-[6px] px-[13px] py-[7px] text-[15px] font-[550]">
  Continue
</button>

// Good: the system's decision, expressed once
<Button variant="primary">Continue</Button>
```

When the system is genuinely wrong, change the system. A local override is a bug that has not propagated yet — every future component will copy the override instead of the rule.

## 7. Brand identity versus usability

Brand is a legitimate requirement. It is not a licence to make the product harder to use.

| Brand-appropriate | Brand-destroying |
|---|---|
| A distinctive colour palette and type pairing | Contrast below the accessibility ratio (`color-and-typography.md` §3) |
| A signature layout structure | An interface whose structure is unfamiliar for its own sake |
| A characteristic motion character | Motion that delays the user for the logo |
| A confident voice in copy | Clever copy where a clear label belonged |
| A product that feels authored | A product that feels like a template with a logo pasted on |
| Familiar interaction patterns with brand-specific polish | Invented interaction patterns that no user has learned |

The ordering rule: **accessibility and usability are floors; brand is expressed above them.** A brand palette that fails contrast is not a bold choice — it is a product that excludes users, and it will be reported as a bug. The palette changes, not the floor.

Brand lives in the layers that are cheap to change: colour, type, motion character, copy voice, illustration, and the treatment of surfaces. Brand does not get to change where the primary action lives or what a button does.

## 8. Relation to the design system

This document is the posture; `design-systems.md` is the mechanism. The system exists to make restraint and consistency automatic: when every value is a token, no component has to re-decide a colour, and no screen can quietly invent a fifth blue.

Three rules that connect them:

- **The system is only as large as the decisions that exist.** A component library built before the interface requirements are understood is a defect, not a foundation (`design-systems.md` §3).
- **Consistency is enforced by the system, not by review.** If a reviewer must catch an ad-hoc `padding: 13px`, the system is failing before the code is written.
- **Philosophy changes are rare and systemic; system changes are frequent and local.** A brand refresh is the first. A new card variant is the second.

## 9. Review checklist

- [ ] The task the interface serves is named, and the composition is organised around it.
- [ ] Every element makes one of the five statements in §2, or is a stated brand decision.
- [ ] No element exists because it was cheaper to build than to decide about.
- [ ] Similar controls look and behave the same across the product.
- [ ] Every deviation from the system is deliberate, documented, and resolves a real failure.
- [ ] No one-off override where the system could express a variant.
- [ ] Brand expression sits above the accessibility and usability floors, never below them.
- [ ] The primary action is discoverable without instruction.
- [ ] Emphasis is spent once per view.
- [ ] The system's scope matches the requirements that exist today.

## 10. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/CORE.md` | §1.3 — the user's outcome is the standard |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.4 pragmatism over fashion, §3 anti-overengineering |
| `skills/design/references/interaction-design.md` | The method that finds the task; the engineering requirement this philosophy serves |
| `skills/design/references/visual-hierarchy.md` | Where restraint becomes composition |
| `skills/design/references/anti-patterns.md` | What each of these rules looks like when broken |
| `skills/design/references/design-systems.md` | The mechanism that enforces consistency |
| `skills/frontend/references/component-architecture.md` | The component-level parallel: abstraction for the same reason, not because it is possible |

## 11. Failure modes

- An interface designed around the API's shape, with the user expected to translate.
- Emphasis spent everywhere, so nothing is emphasised (`visual-hierarchy.md` §8).
- A one-off override that re-decides a settled token, copied by the next four components.
- Novelty adopted because the design looked dated, at a cost the user pays forever.
- A brand palette that fails contrast, defended as an identity decision.
- Copy that is clever where it needed to be clear — a "Let's go!" button that does not say what it does.
- A component added to the library for a second customer that has not appeared.
- The happy path designed; the empty, loading, and error states left to the implementer.
- A design that looks authored in a screenshot and is unusable in a task walkthrough.