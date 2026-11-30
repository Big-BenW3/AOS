# Refactoring

**Lifecycle stages:** 1 → 5 → 6 → 7 → 8. A structure change with behaviour held constant, run as a sequence of verified steps rather than a rewrite.
**When to run:** When the current structure is causing a real, present cost — a change that is hard to make, a bug that keeps recurring, a boundary that keeps leaking. Not when the code could be nicer.
**Entry conditions:** A test suite exists that proves the current behaviour, or characterisation tests have been written first (§2). Without one of those two, there is no entry condition and no refactor.
**Completion criteria:** Every step was committed with the tests green; the full suite, type-check, and lint are green at the end; performance characteristics are unchanged or the change is reported; and the whole series was self-reviewed as one diff (`workflows/code-review.md`).

---

## 1. What makes it a refactor

> **Behaviour is held constant, and a test suite proves it.**

Two clauses, and the second is what makes the first checkable. "Behaviour is held constant" is not an intention; it is a property the tests either establish or do not. A refactor changes the structure of the code with no change to what it does, verified by tests that passed before and pass after.

**Without that, it is not a refactor — it is a rewrite with a refactor's name.** The distinction is not semantic. A rewrite is a legitimate activity with a legitimate risk profile: it needs its own design, its own authority level, its own verification, and an honest statement that behaviour may change. A refactor has none of those costs, which is exactly why mislabelling a rewrite as a refactor is dangerous — it lets an activity that deserves Stage 5 approval skip it.

Use the lifecycle path honestly: a genuine refactor is 1 → 5 → 6 → 7 → 8, where Stage 5 is short and decides the target structure. A rewrite is a different assignment, and it goes through the full lifecycle with the Owner.

---

## 2. The precondition, and what to do with no tests

The single most important rule in this document: **if there are no tests, write characterisation tests first, then refactor.**

A characterisation test does not assert what the code *should* do. It asserts what the code *currently* does, including the parts that look like bugs. Its purpose is not to validate the legacy behaviour; it is to pin it, so the refactor cannot silently change it.

```ts
// Legacy. Untested. About to be refactored.
export function computeCharge(sub: Subscription, month: Date): number {
  if (sub.status === "trialing") return 0;
  let amount = sub.plan.price;
  if (sub.seats > sub.plan.includedSeats) {
    amount += (sub.seats - sub.plan.includedSeats) * sub.plan.seatPrice;
  }
  if (sub.coupon) amount = amount - (amount * sub.coupon.percentOff);
  if (month.getMonth() === 11) amount = amount * 0.9;   // December discount
  return Math.round(amount);
}
```

The characterisation suite, written before any change:

```ts
describe("characterisation: computeCharge — pins current behaviour before refactor", () => {
  const base = { status: "active", seats: 5, credit: 0, coupon: null } as const;
  const plan = { price: 4000, includedSeats: 5, seatPrice: 800 } as const;

  it("charges nothing while trialing", () => {
    expect(computeCharge({ ...base, status: "trialing", plan }, jan())).toBe(0);
  });
  it("charges the base price at exactly the included seat count", () => {
    expect(computeCharge({ ...base, plan }, jan())).toBe(4000);
  });
  it("adds per-seat overage beyond includedSeats", () => {
    expect(computeCharge({ ...base, seats: 7, plan }, jan())).toBe(5600);
  });
  it("applies a percentage coupon before the month discount", () => {
    expect(computeCharge({ ...base, coupon: { percentOff: 0.25 }, plan }, jan()))
      .toBe(3000);
  });
  it("multiplies by 0.9 in December", () => {
    // Pinned deliberately. This looks like a bug — see the note below.
    expect(computeCharge({ ...base, plan }, dec())).toBe(3600);
  });
  it("rounds to whole currency units", () => {
    expect(computeCharge({ ...base, coupon: { percentOff: 0.333 }, plan }, jan()))
      .toBe(2668);
  });
});
```

Read the December case carefully, because it is the whole point of the technique. A 10% discount in December is almost certainly a bug. **Do not fix it here.** The characterisation test pins it, the refactor preserves it, and the bug is fixed in a *separate* commit — a behaviour change, with its own message and its own review. If the test suite had not existed, the refactor would have quietly dropped or kept the discount, and nobody would have known which.

Three rules for writing them:

1. **Run the code to get the expected values.** An expected value you reasoned about rather than observed is an assumption with a test around it. Run the function, capture the output, paste it in. `RULEBOOK/DELIVERY-STANDARDS.md` §2.3 applies to test fixtures exactly as it applies to test results.
2. **Name the file and the suite so the next engineer knows what they are.** `characterisation:` in the description is the signal that these tests describe the past, not the specification. When the behaviour is later corrected, those tests get updated deliberately.
3. **Cover the boundaries, not just the happy path.** The value of the suite is that it catches a refactor changing a boundary: zero, one, max, empty, coupon at 100%, the overage boundary at exactly `includedSeats`.

---

## 3. The decision to refactor at all

Ask first: is the current structure causing a real, present cost?

| A real cost | Not a reason |
|---|---|
| A change that is hard to make — the same edit lands in five files | "This could be nicer" |
| A bug that keeps recurring in the same place | "The newer pattern is cleaner" |
| A boundary that keeps leaking — the same dependency reaching through it in three places | "It is what the framework's tutorial does" |
| A module nobody can test in isolation, so the fix always goes untested | "This file is long" (length alone is a signal, not a cost — `RULEBOOK/CODE-QUALITY.md` §2) |

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2 governs: complexity is a cost paid repeatedly by every person who ever reads or changes the code, and never paid once. So the refactor must buy something that outlives the hour spent doing it. §3's anti-overengineering table applies in both directions — a refactor that introduces an abstraction, a config option, or generality "for later" has made the code worse, not better.

State the cost in one sentence before starting. If you cannot, there is no refactor to do, and the honest move is to leave the code alone and note the pressure point for when a second real case appears.

---

## 4. Authority

| The refactor | Level | Behaviour |
|---|---|---|
| Inside one module — extract a function, rename, inline a wrapper, replace magic values | **1** | Proceed; mention it in one line (`RULEBOOK/DECISION-MAKING.md` §4) |
| Changes a module's internal shape but not its callers | **1** | Proceed |
| Changes a public API, a shared boundary other teams consume, or an exported signature | **2** | Recommend, communicate the trade-offs, proceed within existing authorization |
| Introduces or removes a service boundary, or restructures the architecture | **3** | **Stop.** Present options, implications, risks. Obtain explicit approval (`RULEBOOK/CORE.md` §4.2) |

The test from `RULEBOOK/CORE.md` §4.3: *if this decision is wrong, is it wrong in a way I can fix in minutes, days, or never?* A badly named local helper is minutes. A renamed export four other teams import is days. A module boundary in the wrong place, after six months of code written against it, is never.

---

## 5. The incremental loop

```mermaid
flowchart LR
    A["Green suite at HEAD"] --> B["One behaviour-preserving edit"]
    B --> C{"Tests green?"}
    C -->|"no"| D["The edit found an invariant.<br/>Fix the edit, not the test"]
    D --> B
    C -->|"yes"| E["Commit — one logical change,<br/>message says why"]
    E --> F{"More to do?"}
    F -->|"yes"| B
    F -->|"no"| G["Full suite, type-check, lint"]
    G --> H["Stage 8: self-review the whole series"]
```

**What this shows and why the flow makes sense.** One edit per cycle and one commit per cycle, because both are what make the work safe. A commit that is a single behaviour-preserving step can be reverted without consequence; a commit that contains four steps cannot, and the one that broke the tests is indistinguishable from the other three. The "tests went red" branch is the most valuable node on the diagram: a refactoring step that breaks a test found an invariant, and that is information rather than an obstacle. It usually means the code relied on something you did not know — a shared mutable value, an evaluation-order dependency, a test passing for the wrong reason. Fix the *edit*, never the test: adjusting a test to accommodate a red step is how a refactor becomes a rewrite wearing the same name.

**A refactor should be committable at every step.** That is the concrete form of the incremental rule. If the change cannot be split into steps that each pass the tests, it is a rewrite — and the honest response is to say so, plan it as one, and escalate for the authority level it actually deserves.

**Never mix a refactor and a behaviour change in one commit.** If they must ship together, the behaviour change goes in a separate commit that is obviously small: the refactor commit first, the behaviour change second, each one line in `git log --oneline` recognisable for what it is (`skills/git/references/commit-hygiene.md` §2 — the last row of its test table is exactly this case).

---

## 6. The dispositions

Each disposition below is a real before/after. Apply them one at a time, each in its own commit, each verified. Typical order: pure moves and renames first, then extractions, then the boundary work, then the risky signature changes last, when everything around them is stable.

### 6.1 Extract function

Before — one function doing four jobs at two levels of abstraction, with a mutation buried in the middle:

```ts
export function invoice(sub: Subscription, month: Date): Invoice {
  const items: LineItem[] = [];
  let total = 0;
  items.push({ sku: sub.plan.sku, qty: 1, unitPrice: sub.plan.price, amount: sub.plan.price });
  total += sub.plan.price;
  if (sub.seats > sub.plan.includedSeats) {
    const extra = sub.seats - sub.plan.includedSeats;
    items.push({ sku: `${sub.plan.sku}-seat`, qty: extra, unitPrice: sub.plan.seatPrice,
                 amount: extra * sub.plan.seatPrice });
    total += extra * sub.plan.seatPrice;
  }
  if (sub.credit > 0) {
    const applied = Math.min(sub.credit, total);
    items.push({ sku: "credit", qty: 1, unitPrice: -applied, amount: -applied });
    total -= applied;
    sub.credit -= applied;              // hidden side effect on the caller's object
  }
  const vat = round2(total * sub.taxRate);
  items.push({ sku: "vat", qty: 1, unitPrice: vat, amount: vat });
  return { customerId: sub.customerId, month, items, total: round2(total + vat) };
}
```

After — the same computation, with each step named and the mutation surfaced:

```ts
export function invoice(sub: Subscription, month: Date): Invoice {
  const usage = usageLines(sub);
  const credited = applyCredit(usage.lines, sub.credit);
  const taxed = addTax(credited.lines, sub.taxRate);
  return { customerId: sub.customerId, month, items: taxed, total: totalOf(taxed) };
}

function usageLines(sub: Subscription): { lines: LineItem[]; total: number } { /* … */ }
function applyCredit(lines: LineItem[], credit: number)
  : { lines: LineItem[]; remaining: number } { /* … */ }
function addTax(lines: LineItem[], rate: number): LineItem[] { /* … */ }
function totalOf(lines: LineItem[]): number {
  return round2(lines.reduce((sum, l) => sum + l.amount, 0));
}
```

**What makes it safe:** nothing in the extracted functions is new — the bodies are moved, not rewritten. The compiler flags every call site. `sub.credit -= applied` becomes `remaining` returned from `applyCredit`, which changes behaviour only if a caller relied on the mutation; check that before you commit, and if one did, move the mutation to the caller in a separate step.

### 6.2 Extract module

Before: `src/billing/invoice.ts` is 900 lines and contains the tax rules, the credit rules, and the CSV formatter.

After: `src/billing/tax.ts`, `src/billing/credit.ts`, `src/billing/export-csv.ts`, and `invoice.ts` imports them.

```console
$ mkdir src/billing
$ git mv src/billing/invoice.ts src/billing/tax.ts     # move first, content unchanged
$ git commit -m "refactor(billing): move tax rules to their own module

No behaviour change. The file had grown past the point where a reader
could hold it, and tax was the section with the clearest seam."
```

**What makes it safe:** move before you change. A pure move is reviewable by inspecting that nothing changed — `git show --stat` lists one file deleted and one added with identical content. Extracting *and* editing in the same step produces a diff that cannot be reviewed, because every line looks changed.

### 6.3 Inline

Before: `export function getActiveSubscription(id: UserId): Subscription | undefined { return loadSubscription(id); }` — an indirection with one real caller and no decision hidden behind it. After: delete the wrapper and call `loadSubscription` at the two sites.

**What makes it safe:** a wrapper that only forwards adds a name and a stack frame, and nothing else (`RULEBOOK/CODE-QUALITY.md` §5.1). Inline when there is one caller and no boundary; leave it when the wrapper is the seam (§6.7) or documents a contract at a public edge.

### 6.4 Rename

Before: `proc(o, m)`. After: `computeProratedCharge(order: Order, month: Month)`.

**What makes it safe:** rename in its own commit, so `git log -S` and `git blame` stay meaningful and the rename is trivially revertible. Use the compiler or the language server rather than search-and-replace — a textual replace hits comments, strings, and unrelated occurrences of the same word. Apply `RULEBOOK/CODE-QUALITY.md` §2: one term per concept across the whole codebase, and match the term the codebase already uses rather than the one you prefer (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9).

### 6.5 Introduce parameter object

Before: `createInvoice("c-9182", start, end, "eur", 0.21, "SAVE10", true, false)` — six positional arguments, two ambiguous strings, and one already transposed at a call site. After — the compiler rejects a transposed pair, and the call site reads as a sentence:

```ts
createInvoice("c-9182", { period: { start, end }, currency: "eur", taxRate: 0.21, couponCode: "SAVE10" });
```

**What makes it safe:** `RULEBOOK/CODE-QUALITY.md` §4.1 — three arguments or fewer as a rule, beyond that take an options object. Update every call site in the same commit; with a compiler this is mechanical and complete, without one it is a grep and a careful read.

### 6.6 Replace conditional with polymorphism

Before — the switch that grows a case every quarter, each one a new place to forget:

```ts
function overage(plan: Plan, seats: number): number {
  switch (plan.type) {
    case "per_seat":  return Math.max(0, seats - plan.includedSeats) * plan.seatPrice;
    case "flat":      return 0;
    case "metered":   return 0;            // TODO, and nobody noticed for a year
    default:          throw new Error("unknown plan type");
  }
}
```

After — a discriminated union, so adding a variant is a compile error rather than a silent zero:

```ts
type Plan =
  | { type: "per_seat"; price: number; includedSeats: number; seatPrice: number }
  | { type: "flat"; price: number }
  | { type: "metered"; price: number; meterRate: number };

function overage(plan: Plan, seats: number): number {
  switch (plan.type) {
    case "per_seat":
      return Math.max(0, seats - plan.includedSeats) * plan.seatPrice;
    case "flat":
      return 0;
    case "metered":
      return seats * plan.meterRate;
  }
}
```

**What makes it safe:** exhaustiveness is enforced by the type (`RULEBOOK/CODE-QUALITY.md` §3) — no unreachable `default`, and the compiler flags every construction site of a `Plan` that now needs a new field.

**When not to do it:** with two variants and no named axis of variation, a class hierarchy is heavier than the switch. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6 — extract when there are two real call sites and you can name the axis on which they differ. A switch over three variants that all return 0 is not that.

### 6.7 Introduce a seam at a boundary

Before — the payment provider is called inline, so the billing module cannot be tested without the provider, and every provider change touches the invoice code:

```ts
// src/billing/invoice.ts
import Stripe from "stripe";
const stripe = new Stripe(process.env.STRIPE_KEY!);

async function collect(inv: Invoice): Promise<Receipt> {
  const intent = await stripe.paymentIntents.create({
    amount: inv.total, currency: inv.currency, customer: inv.stripeCustomerId,
  });
  return { id: intent.id, status: intent.status };
}
```

After — the boundary is explicit, and the module is testable without the network:

```ts
// src/billing/payment-gateway.ts — one decision hidden, one stable interface
export interface PaymentGateway {
  charge(amount: Money, customerId: CustomerId): Promise<Receipt>;
}
export const stripeGateway: PaymentGateway = { charge: (amount, customerId) => /* … */ };

// src/billing/invoice.ts — the dependency is a parameter, not an import
export function makeCollector(gateway: PaymentGateway) {
  return async function collect(inv: Invoice): Promise<Receipt> {
    return gateway.charge(inv.total, inv.stripeCustomerId);
  };
}
```

**What makes it safe:** the two real use sites are production and the test, which is the case `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.7 accepts — one decision genuinely likely to change, hidden at one place, behind a stable interface. Note what is *not* justified: an interface with one implementation and no test seam. Introduce the seam for the boundary, and no further.

### 6.8 Replace magic values with named constants

```ts
// Before
const proration = amount * (daysElapsed / 30);
setInterval(sweep, 86400 * 1000);
const tax = total * 0.0825;
// After
const DAYS_PER_BILLING_MONTH = 30;
const MS_PER_DAY = 86_400_000;
const STANDARD_VAT_RATE = 0.0825;     // US sales tax, default jurisdiction
```

**What makes it safe:** a constant is behaviour-neutral by construction, provided the value is copied exactly and the name documents *why* that value, not what it is. `0.0825` with a comment stating the jurisdiction is a fact a future reader can check; `RATE` is a fact they cannot.

### 6.9 Change signature — dangerous

Changing a signature breaks every caller at once, and every caller is a chance to introduce a defect while updating it.

**What makes it safe:**

1. **Change the signature and all internal callers in one commit.** The compiler finds them all; a grep does not. If the language has no compiler, enumerate the call sites first and update them in dependency order.
2. **For a public or cross-team API, do not change the existing signature — add a new one and deprecate the old.** Old callers keep compiling and the deprecation carries a removal date. A breaking change to a shared boundary is Level 2 or 3 (`RULEBOOK/CORE.md` §4), and the removal is a separate, later release.
3. **Change one thing per signature change.** Adding a parameter and reordering two others in the same commit doubles the number of call sites you must reason about.
4. **Run the full suite, not the relevant tests.** The callers you did not know about are exactly the ones the relevant tests do not cover.

### 6.10 Move code between modules — dangerous

A move that changes the code while moving it produces a diff nobody can review.

**What makes it safe:** move, commit, verify, then change. The move commit is content-identical — same functions, same order, no edits — so review is "is this the same code?" rather than "what changed?" Use `git mv` so history follows the file. Then adjust imports and fix any cycles in the following step. If the two modules end up with a circular dependency, the move has found a boundary problem; that is information, and the fix is a boundary decision, not an import trick.

---

## 7. The performance trap

> **A refactor that changes performance characteristics is a behaviour change.**

A refactor that preserves output and doubles latency has changed the system. Users experience latency; nobody experiences structure. So measure before and after, and report the numbers with the method.

```ts
// Measure the changed path before and after. Same input, same machine, same process.
const input = loadFixture("orders-40k.json");          // real shape, real volume

function bench(label: string, fn: () => void) {
  fn();                                               // warm
  const t0 = performance.now();
  for (let i = 0; i < 20; i++) fn();
  console.log(`${label}: ${((performance.now() - t0) / 20).toFixed(1)} ms/run`);
}

bench("summarise (before)", () => summariseOld(input));
bench("summarise (after)",  () => summariseNew(input));
```

Rules:

- **Measure the path the refactor touched,** not the whole program. A whole-program number moves for a dozen reasons and proves none of them.
- **State the method.** Input size, iteration count, machine, and whether the run was warm. An unmeasured performance claim is not evidence (`RULEBOOK/DELIVERY-STANDARDS.md` §5).
- **If the number moved, stop.** Either the change is really a behaviour change and must be labelled, reviewed, and approved as one, or it is a regression the refactor introduced and must be fixed before the next step.

---

## 8. Common failure modes

- **Refactoring for its own sake.** No stated cost, no stated benefit. The code is churned, the risk is taken, and the next engineer inherits a diff with no rationale. State the cost in one sentence first (§3) or do not start.
- **The big-bang rewrite instead of the incremental path.** A single 4,000-line commit that "restructures the module." It cannot be reviewed, cannot be reverted, cannot be bisected, and it is a rewrite pretending to be a refactor. Split it, or escalate it as the rewrite it is.
- **Changing behaviour "while I'm in here."** A refactor that also fixes a bug, tightens a validation, and changes a default is three changes in one commit. Split them; the behaviour change gets its own commit and its own review (`skills/git/references/commit-hygiene.md` §2).
- **A refactor that expands scope.** It starts at one module and ends by relocating four, because each one was "in the way." Keep the stated cost as the boundary. When the scope grows, that is a new decision — Level 2 at least.
- **The abstraction that makes the code harder.** A wrong abstraction is worse than the duplication it replaced: two similar blocks can be read and changed independently, while one wrong abstraction couples them forever (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6). If the extracted function needs a mode flag, a "sometimes" comment, or a parameter that is wrong for one of its two callers, inline it and go back to duplication.
- **A step that was never committed.** Three days of uncommitted work means there is no point at which the tests were green and the change was small. Commit per step; the commit is the checkpoint, not a formality at the end.
- **Adjusting a test to get green.** The step found an invariant (§5). Fix the edit, not the test.

---

## 9. Related documents

| Document | Relationship to this workflow |
|---|---|
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §13 | The 1 → 5 → 6 → 7 → 8 path this workflow fills in; §6 reviewable increments |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2, §3 | Why to refactor, and the anti-overengineering rules that constrain the target |
| `RULEBOOK/CODE-QUALITY.md` §2, §3, §4, §5 | Structure, types, functions, and the bloat prohibitions the dispositions enforce |
| `RULEBOOK/CORE.md` §4 | Authority: Level 1 inside a module, Level 2/3 at a shared boundary |
| `RULEBOOK/DECISION-MAKING.md` §4, §5 | Which refactor decisions are Level 2, and the record they require |
| `RULEBOOK/DELIVERY-STANDARDS.md` §2, §5 | Verification evidence; performance measurements with the method stated |
| `skills/testing/references/test-strategy.md` | What a characterisation suite must cover, and what a test must catch |
| `skills/git/references/commit-hygiene.md` | One logical change; the refactor/behaviour-change separation |
| `workflows/code-review.md` | Stage 8 applied to the finished series |