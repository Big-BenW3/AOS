# Playwright and Responsive Verification

Playwright is the tool that produces evidence. It drives a real browser, so what it captures reflects the running application rather than a description of it. Under `RULEBOOK/DELIVERY-STANDARDS.md`, this is how interface claims become verifiable.

## 1. The governing rule

> **One viewport is not verification. Every screenshot in a handoff must correspond to an actual test or verified application state.**

These are the two failures this document exists to prevent: a desktop-only pass that ships a broken mobile layout, and a screenshot captured by hand that shows a state the application was never tested in.

## 2. Responsive test profiles

For web applications, define desktop, tablet, and mobile test profiles.

Establish representative device dimensions **according to the application's requirements** — these are representative profiles, not universal specifications.

| Profile | Example viewport | What it must prove |
|---|---|---|
| **Desktop** | 1440 × 900 | Full layout, multi-column composition, sidebar/primary structure |
| **Tablet** | 768 × 1024 | Intermediate breakpoint behaviour, navigation transition |
| **Mobile** | 390 × 844 | Single-column layout, touch targets, no horizontal overflow |

A real project extends or replaces these: an internal tool may only ever run at 1920×1080; a mobile-first consumer app earns a 320px sanity check and possibly a notch-safe-area profile. **The profiles are the application's requirements, not a default.**

## 3. What must be verified at each profile

Not merely "it renders" — the specific things that break responsively:

| Area | Verify |
|---|---|
| **Layout integrity** | No overlap, no collapse, no unintended reflow |
| **Navigation** | Menus become usable at this width — a hamburger that appears, a dropdown that does not run off-screen |
| **Menus** | Open, close, keyboard-reachable, dismiss on outside click |
| **Forms** | Fields usable, labels visible, no zoom-on-focus, submit reachable |
| **Dialogs** | Sized to the viewport, scrollable, closeable, focus trapped |
| **Buttons** | Minimum touch target, not stacked into unreachable positions |
| **Interactive elements** | Every control operable at this size and input type |
| **Text wrapping** | No clipping, no orphaned single words, no overflow ellipsis on essential content |
| **Image scaling** | Correct aspect, no distortion, loaded at appropriate weight |
| **Horizontal overflow** | **No horizontal scrollbar** unless the component is deliberately horizontally scrollable |
| **Scroll behaviour** | Scroll positions preserved on navigation; scroll containers not the whole page |
| **Authentication flows** | Login, error, and session-expiry paths at every profile |
| **Responsive transitions** | The breakpoint itself — resize across it and confirm nothing is left mid-transition or duplicated |
| **Accessibility-relevant behaviour** | Focus order, visible focus, contrast, and semantics at each profile |

## 4. State coverage

Per `RULEBOOK/DELIVERY-STANDARDS.md` §4.2, capture the states that actually break:

- **Initial / default**
- **Populated** — with realistic content, not lorem
- **Empty** — the most commonly broken and least commonly tested state
- **Loading**
- **Error**
- **Interactive / active** — hover, focus, selected, expanded, disabled
- **Important user flows** — captured step by step
- **Responsive behaviour** — the same view across breakpoints

## 5. The evidence contract

Each screenshot must carry:

- **A descriptive title**
- **The screen or feature**
- **What the screenshot proves** — the specific claim
- **The interaction or state**, and how it was reached
- **Notable implementation detail** if visible

```ts
// Evidence is produced by the test, not staged by hand
test("empty project list shows onboarding CTA", async ({ page }) => {
  await loginAsNewUser(page);            // no projects
  await page.goto("/projects");

  const empty = page.getByTestId("projects-empty-state");
  await expect(empty).toContainText("Create your first project");
  await expect(page.getByRole("link", { name: "Create project" })).toBeVisible();

  await page.screenshot({
    path: "evidence/03-projects-empty.png",
    fullPage: true,
  });
});
```

The assertion and the capture are one act. A screenshot without an assertion is decoration; an assertion without a screenshot is invisible to the person reviewing the delivery.

## 6. Do not substitute screenshots for interaction testing

A screenshot proves a *state*. It does not prove that the user can *get there*.

- Click the button. Then screenshot.
- Submit the form. Then screenshot the error.
- Resize. Then screenshot the reflow.
- Complete the flow. Then screenshot each step.

**Screenshots are the artifact; the test is the proof.** A component that is visually correct and functionally inert is a defect that a gallery of screenshots will happily hide.

## 7. Writing tests that test behaviour

- Assert on what the user sees and can do, not on implementation details. A test asserting a CSS class name breaks on a rename and protects nothing.
- Prefer role and accessible-name locators (`getByRole`) over CSS selectors tied to markup.
- Use `expect(...).toBeVisible()` / `toContainText()` over snapshots of markup where possible; snapshots of large DOMs produce diffs that get rubber-stamped.
- Use `test.describe` / `test.step` to make the failure output read as a narrative.
- Keep a small set of deterministic, fast tests that run on every change, and a broader set for the states in §4.
- Fix flakiness at the cause. Playwright's auto-waiting exists so explicit `waitForTimeout` is almost always wrong — an arbitrary sleep is a test that will fail in CI and pass locally, in rotation.

## 8. What Playwright proves, and what it does not

| Proves | Does not prove |
|---|---|
| The application renders and behaves in a real browser | The server's behaviour under load |
| The flow is completable | The logic is correct for every input (use unit/integration tests) |
| The responsive behaviour at the tested profiles | The behaviour at an untested width |
| Accessibility-relevant DOM and semantics | Actual screen-reader comprehension (augment with axe and manual checks) |
| Visual state at a moment | Visual correctness across states (compare screenshots deliberately) |

**Coverage is a weak signal** (`RULEBOOK/DELIVERY-STANDARDS.md`). A passing suite does not mean the requirements are met; it means the things you thought to assert are currently true.

## 9. Failure modes

- **One viewport tested, three shipped.**
- **Screenshots staged by hand** rather than produced by the test — a gallery of states the application was never tested in.
- **A screenshot with no assertion** — decoration that proves nothing.
- **An assertion with no screenshot** — invisible to the person reviewing the delivery.
- **`waitForTimeout` as a fix for flakiness** — fails in CI, passes locally, in rotation.
- **Selectors tied to markup** — the test breaks on a rename and protects nothing.
- **Only the happy path captured** — empty, loading, and error are where interfaces break.
- **Mobile assumed to work** because desktop did.
- **Existence claims** — a test asserting a control exists rather than that the user can complete the task.
- **Coverage treated as proof** — the suite passes, therefore the requirements are met.

## 10. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 visual proof, §5 technical evidence — what Playwright output must satisfy |
| `RULEBOOK/SECURITY.md` | §16 negative-path verification |
| `skills/testing/references/e2e-testing.md`, `integration-testing.md`, `unit-testing.md`, `test-strategy.md` | The other layers of the pyramid |
| `skills/design/references/responsive-design.md` | The design intent Playwright enforces |
| `skills/frontend/references/accessibility.md` | The accessibility assertions that belong here too |
| `skills/product-engineering/references/engineering-quality-review.md` | The Testing row of the quality matrix |

**Reference:** https://playwright.dev/docs/intro