# Component Architecture, Abstraction and Reusability

Components are the unit of reuse in a frontend. Reuse is valuable, and so is knowing when reuse is the wrong answer. This document governs where components go, what they own, and when an abstraction earns its place.

## 1. The governing rule

> **Do not create abstractions merely because they are possible. Do not duplicate implementations merely because duplicating code is easy.**

The two errors are symmetric and both are common:

- **Premature abstraction** — a generic component parameterised for variation that does not exist, which every future change must now understand.
- **Premature duplication** — the same business rule pasted into six files, which must now be changed in six places and will be changed in five.

The correct decision depends on whether the implementations share **actual responsibilities, behaviour, invariants, or business rules** — not whether they happen to look alike.

## 2. Do not abstract after seeing a pattern once

A pattern used once does not automatically deserve its own abstraction.

A page contains a unique onboarding illustration with specific positioning, transitions, and behaviour. Do not build a generic illustration framework because the implementation is moderately involved. Keep it scoped to where it lives. It is the *only* illustration of its kind; generalising it serves no second caller and every change to it now has to keep an abstraction alive.

**However** — the number of usages is not the only criterion. A genuinely complex one-off operation can deserve a well-named helper or a focused component when that makes its host materially easier to read. Extract from a 40-line inline block into a function called `computeOnboardingIllustrationLayout` and the calling component becomes legible. That is not reuse; that is naming. Both are legitimate and they are not the same act.

The distinction: **extraction for comprehension is always available; generalisation requires a second case.**

## 3. Do not force unrelated functionality into one abstraction

Suppose the application contains product cards, user profile cards, transaction cards, and notification cards. They may all have a title, a subtitle, and a content area.

That does **not** mean they are one component. Sharing a visual shape is not sharing a responsibility. A product card's job is to display a price and trigger a purchase; a transaction card's job is to show an amount and a status; a notification card's job is to present a message and a dismissal. They will diverge in their first month, and the shared component will become the place that divergence is fought.

### 3.1 The bad shape

```tsx
<UniversalCard
  type="product"
  showPrice
  showAvatar={false}
  showStatus
  compact={false}
  horizontal={true}
  hideFooter
  customHeader
  specialLayout="product"
/>
```

This component accumulates flags and conditional behaviour for unrelated concepts. Each prop is a request for a variation that only one caller needs. The result is a component with a combinatorial surface, most of it dead, where no single line can be read without evaluating the rest.

The tell is the prop list. When a component needs `specialLayout` to distinguish its callers, the abstraction has already failed — the thing being parameterised is the component's identity.

### 3.2 The right shape

```tsx
<ProductCard product={product} />
<UserProfileCard user={user} />
<TransactionCard transaction={transaction} />
<NotificationCard notification={notification} />
```

Each component owns its own responsibility, takes only the data it needs, and can change without coordinating with the others. Four components that read as four things beats one component that reads as nine flags.

They may legitimately share smaller primitives:

```tsx
<CardSurface>
  {children}
</CardSurface>
```

`CardSurface` handles only the genuinely shared visual behaviour — the surface, the padding, the border, the focus ring. It does not know what a product is. Vocabulary is preserved: the shared primitive is about *presentation*, and the semantic components are about *domain*.

## 4. Extract when the abstraction is real

Consider currency formatting. Product prices, cart totals, and invoices must all follow the same formatting rules — the same locale rules, the same precision, the same currency handling. That is a genuine shared responsibility, not a coincidental resemblance.

```ts
export function formatCurrency(
  amount: number,
  currency: string,
  locale: string
): string {
  return new Intl.NumberFormat(locale, {
    style: "currency",
    currency,
  }).format(amount);
}
```

This abstraction represents one rule applied in three places. Changing it is a one-line change in one file, and the change is guaranteed consistent.

**Do not** then create a generic utility called `formatEverything()` with numerous unrelated conditions:

```ts
// Bad: one function, many unrelated responsibilities
export function formatEverything(value: unknown, kind: string, opts?: object) {
  switch (kind) {
    case "currency": /* ... */
    case "date": /* ... */
    case "bytes": /* ... */
    case "phone": /* ... */
    case "percent": /* ... */
  }
}
```

The shared function is now coupled in six directions, none of its callers can be type-checked properly, and every addition changes everyone's call site. Separate functions with honest names are better.

## 5. The abstraction decision framework

Before extracting functionality into a reusable component, helper, service, or module, ask:

1. **Do the implementations share the same underlying responsibility?** Not the same shape — the same job.
2. **Are their behaviours expected to remain consistent?** If they should diverge, do not couple them.
3. **Are the differences expressible through a small, understandable interface?** If expressing them requires flags, variants, or a mode enum, the interface is too big.
4. **Will extraction reduce actual complexity?** Measure in readers, not lines.
5. **Will it make testing easier?** A shared rule tested once beats a rule tested four times.
6. **Will it make future changes more predictable?** One place to change instead of four is the win; one place to change that then has nine call sites is a trap.
7. **Does it introduce unnecessary configuration or indirection?** Configuration is a permanent cost paid at every call site.

**If the answer is mostly no, keep the implementations separate.**

**If the same domain rule is repeated, identify a proper shared abstraction** — and put it where the rule lives, not in a generic `utils/`.

**Do not confuse identical-looking code with identical business meaning.** Two blocks that both format a date may format it for different reasons and under different rules, and will diverge.

## 6. Avoid abstraction explosion

Actively avoid:

- One-use generic service factories
- Excessive wrapper components that only forward props and children
- Unnecessary base classes and deep inheritance
- Abstraction for imaginary future requirements
- One generic utility containing unrelated functions
- Excessive configuration objects passed to single-caller components
- Large components with too many boolean props
- Over-engineered design patterns for simple functionality

**Prefer composition and clear responsibilities.**

### Engineering principle

**A little duplication can be preferable to an incorrect abstraction.**

**However: duplicated business rules or security logic must be identified and addressed.** If the same pricing rule or the same authorization check appears twice, that is a defect, not a style choice — two copies will drift, and the one you are not looking at is the one that will be wrong in production.

The goal is not zero duplication at any cost. The goal is a consistent, understandable system where the things that must agree live in one place.

## 7. Component organisation

Organise by responsibility, not by technical type. Adapt to the existing architecture and the project's complexity — this is an example, not a universal structure.

```text
components/
├── ui/                    # primitives: no business knowledge
│   ├── button/
│   ├── input/
│   ├── dialog/
│   ├── dropdown/
│   └── tooltip/
│
├── layout/                # structural chrome
│   ├── app-shell/
│   ├── sidebar/
│   └── navigation/
│
└── features/              # domain behaviour
    ├── authentication/
    ├── dashboard/
    ├── payments/
    └── settings/
```

The rules that make this work:

- **`ui/` primitives must never become business-specific.** A `Button` with a `variant="purchase-cta"` and `showTaxBreakdown` is a feature component wearing a primitive's name. Keep primitives primitive.
- **Feature components own feature behaviour.** They may compose primitives; primitives do not know features exist.
- **Feature boundaries should mirror the product's domains**, so a change to one domain touches one folder.
- **Colocation beats nearest-fit.** A component used by exactly one feature belongs in that feature, not in `ui/`. Promote it only when a second real caller appears.
- **A folder of `utils/` holding everything from string helpers to database access is a smell.** Split along the seams the content already has.

## 8. Component documentation

Important shared components should document:

- **Purpose** — the one job this component does
- **Props** — what each one means, what it defaults to, what it excludes
- **Variants** — the legitimate appearances and when each applies
- **Interaction states** — hover, focus, active, disabled, loading, error
- **Accessibility considerations** — keyboard, screen reader, focus management, required ARIA
- **Expected usage** — a correct example
- **Restrictions** — what it must not be used for

Use self-describing names and typed interfaces. Do not write excessive comments explaining obvious JSX — a component called `SubmitOrderButton` that renders a `<button type="submit">` needs no comment (see `RULEBOOK/CODE-QUALITY.md` §4.3).

Documentation lives next to the component, in the same folder, so it is reviewed alongside it.

## 9. Component review checklist

- [ ] Every component has one responsibility I can state in a sentence.
- [ ] No component needs a prop to distinguish its callers.
- [ ] No prop exists for a variation only one caller uses.
- [ ] Shared primitives contain no business knowledge.
- [ ] Every extraction passes §5's seven questions.
- [ ] No `formatEverything`-style catch-all utility.
- [ ] Duplicated business or security logic has been identified and consolidated.
- [ ] Coincidental similarity has not been abstracted.
- [ ] Folder structure mirrors responsibility, not file type.
- [ ] Shared components are documented with purpose, props, variants, states, and restrictions.

## 10. Failure modes

- **Abstracting after seeing a pattern once** — a generic framework built for a single caller.
- **The universal component** — prop lists that distinguish the callers instead of the components being distinguished.
- **A `formatEverything`-style catch-all utility** — one function coupled in six unrelated directions.
- **Coincidental similarity abstracted as shared meaning** — the two blocks diverge and the abstraction is now wrong.
- **Primitives that know about the domain** — `variant="purchase-cta"` on a `Button`.
- **Components colocated in `ui/` with one caller** — promoted before the second real use case existed.
- **Duplicated business or security logic** — not a style choice; two copies will drift.
- **Excessive wrappers** that only forward props and children.
- **A shared component with no documented restrictions** — it gets used for what it was never meant for.

## 11. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.6 reusability, §2.7 abstraction, §3 anti-overengineering — the authority this document applies |
| `RULEBOOK/CODE-QUALITY.md` | §2 structure, §5 bloat |
| `skills/frontend/references/state-management.md` | Where state and architecture meet |
| `skills/frontend/references/react.md`, `nextjs.md` | Framework mechanics and boundaries |
| `skills/design/references/design-systems.md` | The token layer primitives draw from |
| `skills/product-engineering/references/engineering-quality-review.md` | The review matrix covering components and abstraction |

**Reference sources:**
- Refactoring: https://refactoring.guru/
- React composition: https://react.dev/learn/passing-props-to-a-component
- Effective Dart: https://dart.dev/effective-dart
- Rust API Guidelines: https://rust-lang.github.io/api-guidelines/