# Interaction Design and Intuitive Software

Functional software and intuitive software are different things. A feature can be technically correct and still be confusing to use. Intuitiveness is a product engineering responsibility, not a design preference — it is the difference between software that works and software that gets used.

## 1. The governing rule

> **Design around the user's task, not around the available technical components.**

The default failure is structural: the engineer builds the system that the data model makes easy, then asks the user to understand it. The order form mirrors the database. The dashboard shows every field the API returns. The navigation reflects the frontend routes.

The user does not care about the data model. They care about the thing they came to do. Every section below is a way of closing the gap between those two.

## 2. Understand the user before designing the interface

Before building interfaces, answer:

| Question | Why it matters |
|---|---|
| **Who will use this feature?** | Determines vocabulary, assumed knowledge, and tolerance for complexity |
| **What are they trying to accomplish?** | The task is the unit of design — not the screen, not the form |
| **What do they already know?** | Determines what needs explaining and what would be patronising |
| **What is their expected mental model?** | If your model differs from theirs, they will be wrong in predictable ways |
| **What information do they need?** | Missing information produces guessed input |
| **What decisions must they make?** | Every decision is a place to get stuck |
| **What could confuse them?** | Predict the failure, do not discover it in support |
| **What mistakes are likely?** | Make the likely mistake recoverable and the destructive one hard |
| **What should happen next after an action?** | Uncertainty after submission is the commonest source of duplicate submissions |

Two practices follow: **name the task in the user's words** before writing any component, and **walk the task end to end** as the user, including the failure paths, before declaring the interface done.

## 3. Clear affordances

An element should communicate how it is used.

- **A button should look and behave like a button.** Not a div with an onClick and a custom cursor.
- **A link should behave like navigation** — it should be a link, and it should be reachable by keyboard.
- **A text field should communicate what information belongs in it** through label, placeholder (a hint, not a label), and format expectations.
- **A destructive action should communicate its consequences** before it is taken, not after.
- **An expandable section should visibly communicate that it can expand** — an affordance, not a hidden gesture.
- **A disabled action should communicate why it is unavailable** when that information is useful. A greyed-out button with no explanation is a dead end.

**Never make critical interactions depend exclusively on hover.** Hover is unavailable on touch, unavailable on keyboard, and unavailable to a large part of the population. A control whose only disclosure of function is a hover state is a control that does not function for those users.

## 4. Predictable navigation

Users should be able to answer, at any moment:

- **Where am I?** — the current location is visibly marked
- **What can I do?** — the available actions are discoverable
- **Where will this take me?** — the destination is predictable from the control
- **How do I go back?** — and does back undo, or lose, my work?
- **What happens after I submit?** — success and failure both have a defined next step
- **Has my work been saved?** — the answer is visible without asking

**Use consistent navigation patterns.** The same action in different places should behave the same way. **Avoid changing the interaction behaviour of similar controls without a good reason** — two buttons that look identical and behave differently are a defect that will be reported as a bug for the life of the product.

## 5. Reduce cognitive load

Do not make users remember information unnecessarily.

| Do | Instead of |
|---|---|
| **Preserve form values when a correctable validation error occurs** | Clearing the form and forcing a retype |
| **Show relevant contextual information near the action** | Making the user navigate away to find it |
| **Use sensible defaults** | An empty select with 80 options |
| **Break complex processes into understandable steps** | One form with 40 fields |
| **Avoid asking for the same information repeatedly** | Re-entering a shipping address |
| **Reveal advanced functionality when users need it** | A toolbar of 40 buttons |
| **Use clear terminology rather than internal engineering language** | Exposing table names, IDs, and status enums |

**Do not hide essential functionality behind unnecessary interactions.** Progressive disclosure is for genuinely advanced options, not for the primary path. If a first-time user cannot find the main action, the disclosure structure is wrong.

## 6. Feedback and recovery

**Every important user action should produce appropriate feedback.**

| Action | Required feedback |
|---|---|
| Save | Clear confirmation, and a visible indication of what was saved |
| Failed payment | Understandable explanation and safe recovery options |
| Loading operation | An appropriate loading state — see `skills/design/references/motion-design.md` for its timing |
| Empty dashboard | A meaningful next step, not a blank panel |
| Failed form submission | Precise, field-level feedback |
| Successful upload | Confirmation and the resulting state |

**An error message must explain what happened and what the user can do next** where possible. "Something went wrong" and "Error 400" both fail this: the first explains nothing, the second explains something the user cannot act on.

Error messages should be specific, in the user's language, and actionable. Where the cause is genuinely unknown, say that honestly and give the user a way to get help — do not invent a cause.

## 7. Unintuitive versus intuitive

### Bad

```text
[ + ]

[ Continue ]

Error 400
```

The user cannot tell what the plus button does, what Continue will accomplish, or what went wrong. Every element is technically functional and the interface is unusable.

### Better

```text
Add a new team member

Invite someone to collaborate on this project.

[ Email address                  ]

[ Send invitation ]

Unable to send invitation.
The email address is already a member
of this project.
```

The improved version communicates the purpose, the action, and the failure in language the user understands. Nothing about the underlying implementation changed — the difference is entirely in the interface, and it is the difference between a usable feature and an abandoned one.

Note what made it work: a **label that states the purpose** rather than an icon, a **button named for its action** rather than a generic journey word, and an **error that names the actual cause and implies the actual remedy**.

## 8. Validating intuitiveness

**Do not declare an interface intuitive simply because it looks attractive.**

Evaluate:

- **Can a new user identify the primary action** without instruction?
- **Can the user complete the expected task without guidance?**
- **Are the labels understandable** to someone who has not read the code?
- **Are error states recoverable?**
- **Does navigation behave predictably?** — is the current location marked, is back consistent
- **Are visual and interaction conventions consistent?** — do similar controls behave the same way
- **Does the interface work for keyboard and assistive technology users?** — see `skills/frontend/references/accessibility.md`
- **Does the mobile experience preserve the intended workflow?** — not merely compress the desktop one; see `skills/mobile-development/references/native-capabilities.md`

**Use usability testing or task-based walkthroughs when appropriate.** The cheapest form is a walkthrough: state the task, watch someone who has not seen the interface attempt it, and record where they hesitate. Hesitation is data.

For substantial UI work, capture the resulting states as evidence per `RULEBOOK/DELIVERY-STANDARDS.md` §4 — including the empty, loading, and error states, because those are the states this document is about.

## 9. Review checklist

- [ ] Every control communicates its purpose without hover.
- [ ] Similar controls behave consistently.
- [ ] The current location is always obvious.
- [ ] Every form preserves values on correctable validation errors.
- [ ] Every error message explains what happened and what to do next.
- [ ] Empty, loading, and error states have designed content, not blank panels.
- [ ] Terminology is the user's, not the codebase's.
- [ ] The primary action is discoverable without instruction.
- [ ] Keyboard and assistive technology paths were exercised.
- [ ] Mobile preserves the workflow rather than shrinking the desktop layout.

## 10. Failure modes

- **An interface that mirrors the data model** — the form follows the database, the navigation follows the routes.
- **Controls whose only disclosure is hover** — unavailable on touch, on keyboard, and to much of the population.
- **Identical-looking controls that behave differently** — reported as a bug for the life of the product.
- **A form cleared on a correctable validation error.**
- **An error message that names nothing the user can act on** — "Something went wrong", "Error 400".
- **A blank panel instead of a designed empty state.**
- **Brand-new navigation per screen**, so the user cannot predict where an action leads.
- **The primary action requiring instruction to find.**
- **A mobile experience that is the desktop layout shrunk.**
- **Declaring an interface intuitive because it looks attractive.**

## 11. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/CORE.md` | §1.3 — the user's outcome is the standard, not the code's existence |
| `skills/design/references/design-philosophy.md` | The visual foundation this builds on |
| `skills/design/references/motion-design.md` | Motion as feedback |
| `skills/frontend/references/accessibility.md` | Keyboard and assistive-technology requirements |
| `skills/mobile-development/references/native-capabilities.md` | Touch-first interaction |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 — the evidence this interface must produce |
| `skills/product-engineering/references/engineering-quality-review.md` | The UI row of the quality matrix |