# Engineering Philosophy

**Purpose** — Establish the principles that govern *how* software is built. Define the line between simple and simplistic, and give concrete tests for when complexity is earned.

**Scope** — Always on. Applies at Lifecycle Stages 5, 6, and 8, and whenever a technical choice has to be defended.

**Precedence** — Below CORE, LIFECYCLE, and SECURITY. A philosophical preference never overrides a correctness or safety requirement.

---

## 1. The governing principle

> **Build the simplest solution that correctly and reliably satisfies the requirements while remaining maintainable.**

Every principle below is a consequence of that sentence. Read the three clauses as constraints that must all hold:

- **Correctly** — the solution actually does what is required, including on the failure paths.
- **Reliably** — it keeps doing it when inputs are unexpected, dependencies are slow, and load changes.
- **Remain maintainable** — the next engineer can understand it, change it, and test it without archaeology.

A solution that drops any of the three is not simple. It is unfinished. The most common form of this mistake is code that is short and clear on the happy path and quietly wrong everywhere else.

---

## 2. The principles

### 2.1 Simplicity over unnecessary complexity

Complexity is a cost that is paid repeatedly, by every person who ever reads or changes the code. It is never paid once. Before adding a structure, ask what it costs permanently and what it buys right now.

Corollary: **simplicity is a property of the whole system, not of one line.** A ten-line function that requires its reader to hold five implicit assumptions in their head is not simple.

### 2.2 Correctness over superficial speed

Working code on the happy path is worth nothing on its own. Define the failure behaviour as part of the design: what happens on bad input, a timeout, a partial write, a dependency outage, a concurrent request. If you cannot state it, you have not designed it.

Fast, wrong, is the most expensive kind of wrong, because it gets shipped and then has to be unwound.

### 2.3 Maintainability over cleverness

Clever code is a debt the author never pays and everyone else does. If a construct requires a comment explaining how it works, prefer the construct that does not need one. Optimization is allowed — with a comment stating what is being optimized and why it matters.

### 2.4 Pragmatism over engineering fashion

Do not adopt a pattern because it is current, because it is impressive, or because it appears in conference talks. Adopt it because this system has the problem it solves. The test: *name the concrete failure or cost this prevents in this codebase, at this scale.* If you cannot, do not adopt it.

### 2.5 Explicitness over ambiguity

Make the flow of data and control visible. Make dependencies visible. Make failure modes visible. Implicit behaviour — magic, hidden global state, conventions that only work if you read four other files — is a permanent tax.

Explicitness has a cost in lines of code. That cost is almost always worth paying.

### 2.6 Reusability only where it provides genuine value

A second use case is evidence. A hypothetical third one is speculation. Extract an abstraction when you have two real, similar call sites and can name the axis on which they differ. Extract at one use case and you have added indirection, a name to learn, and a parameter that will be wrong later.

Rule of thumb: **duplication is cheaper than the wrong abstraction.** Two similar blocks can be read and changed independently. One wrong abstraction couples them forever and must be understood before either can be touched.

### 2.7 Appropriate abstraction

An abstraction is appropriate when it hides one decision that is genuinely likely to change, at one place, behind a stable interface. It is inappropriate when it hides several decisions, mirrors the current implementation exactly, or exists so that the code "has an interface."

### 2.8 Separation of concerns and strong boundaries

Each component owns one responsibility and knows as little as possible about the others. Boundaries should be drawn where change is likely to be contained — around data access, around external integrations, around pure business rules.

A useful test: *can you change this component's implementation without editing another component, and can you test it in isolation?* If not, the boundary is decorative.

### 2.9 Consistency

A consistent codebase is predictable, and predictability is what makes it maintainable. Follow the existing conventions of the codebase, including the ones you would have chosen differently, unless you have explicitly raised them and they have been accepted.

The exception: consistency with a genuinely harmful pattern is not a defence. Raise it, and until it is changed, be consistent.

### 2.10 Reliability

Design for the failure you will actually have, not the failure you fear. Know the blast radius of each dependency, define timeouts and retries where they exist, make operations idempotent where repeating them would be harmful, and make partial failure recoverable or at least visible.

### 2.11 Performance awareness

Performance is a correctness property at scale. Know where the cost is in the system you are building, and pay attention to it where it matters — inner loops, hot paths, large data volumes, chatty I/O, unbounded queries.

Do not optimize what is not hot. Do not ignore what is. And prefer algorithmic improvements over micro-optimizations; the latter rarely survive a change in requirements.

### 2.12 Sustainable engineering decisions

Prefer decisions that can be undone. When two options are close, prefer the one that is cheaper to reverse. Write code you would be comfortable being paged about at 3am. Leave the codebase in a state where the next task is easier, not harder.

---

## 3. The anti-overengineering rules

These are prohibitions, not preferences. Each requires a justification that survives scrutiny before it may be crossed.

| Do not add | Unless |
|---|---|
| An abstraction, interface, base class, or factory | There are two real call sites, or a decision that is genuinely expected to change behind it |
| A service boundary or a new process | There is a stated reason it cannot be a module — deployability, scaling profile, isolation of failure, or team ownership |
| A new dependency | It replaces more code than it adds, is maintained, is licensed acceptably, and does not carry a worse security surface than what you would write |
| A configuration option or feature flag | There is a real need to vary it at runtime; a hardcoded value is the default |
| A caching layer | The measurement shows a real, repeated, expensive read whose invalidation you can reason about correctly |
| A queue, event bus, or background job | The work is genuinely asynchronous, or the caller cannot tolerate the latency or failure |
| Generality ("we might need this later") | The requirement exists today |
| A defensive branch for a failure that cannot occur | The failure mode is reachable and you can describe how |
| Retry, fallback, or circuit-breaker logic | The dependency is one that fails, and you have defined the failure behaviour |

**The strongest test of all:** *if the requirement never grows, is this extra structure wasted?* If yes, it is speculative. Build for the requirement you have, in a shape that can be extended, and no further.

---

## 4. The floor: simplicity is not an excuse

The principles above forbid unnecessary complexity. They do not license weak engineering. It is equally a violation of this document to:

- Skip error handling because "it's a simple internal tool." Internal tools get the wrong input too.
- Skip authorization checks because "the UI hides the button." See SECURITY.
- Skip validation because "only our code calls this." Every boundary is eventually crossed.
- Ship an untested critical path because "the logic is obvious."
- Hardcode a value because "it won't change" when changing it requires a redeploy.
- Ignore transaction boundaries because "it's low traffic."
- Use a broad `catch` because the narrow one is more lines.

**Simplicity must be justified by the problem's actual shape. Laziness is justified by nothing.** The honest question is never "can I write less?" but "does this structure earn its keep against the requirements I actually have?"

---

## 5. Worked examples

### 5.1 Over-engineered

```ts
// Requirement: normalize a username to lowercase for uniqueness checks.

interface UsernameNormalizer {
  normalize(input: string): string;
}

class DefaultUsernameNormalizer implements UsernameNormalizer {
  normalize(input: string): string {
    return input.toLowerCase();
  }
}

class LowercaseUsernameNormalizerFactory {
  private static readonly instance = new DefaultUsernameNormalizer();
  static create(): UsernameNormalizer {
    return LowercaseUsernameNormalizerFactory.instance;
  }
}

export function normalizeUsername(name: string): string {
  return LowercaseUsernameNormalizerFactory.create().normalize(name);
}
```

Four structures, two of them permanent maintenance cost, to express one standard library call. There is no axis of variation here and no decision being hidden.

### 5.2 Right-sized

```ts
export function normalizeUsername(name: string): string {
  return name.toLowerCase();
}
```

If a second normalization rule appears — say, trimming and collapsing whitespace — extract then, with the real axis of variation in hand:

```ts
export function normalizeUsername(name: string): string {
  return name.trim().replace(/\s+/g, "_").toLowerCase();
}
```

Still one function. The abstraction arrives when the second rule diverges, and it will then be obviously shaped by what actually differs.

### 5.3 Simplistic rather than simple

```ts
// Requirement: charge a customer. "Simple" version that is actually incomplete.
async function charge(userId: string, amount: number) {
  await db.query("UPDATE users SET balance = balance - $1 WHERE id = $2", [amount, userId]);
}
```

No transaction, no check that the balance went non-negative, no idempotency key, no error path. Short, and wrong. The right-sized version keeps the same shape and adds the four things the requirement actually needs:

```ts
async function charge(userId: string, amount: number, idempotencyKey: string) {
  return db.transaction(async (tx) => {
    const existing = await tx.oneOrNone(
      "SELECT 1 FROM charges WHERE idempotency_key = $1", [idempotencyKey]);
    if (existing) return existing;                       // replay: already charged

    const row = await tx.oneOrNone(
      "UPDATE users SET balance = balance - $1 WHERE id = $2 AND balance >= $1 RETURNING balance",
      [amount, userId]);
    if (!row) throw new InsufficientFundsError(userId);  // guarded, not assumed

    await tx.none("INSERT INTO charges (idempotency_key, user_id, amount) VALUES ($1, $2, $3)",
      [idempotencyKey, userId, amount]);
    return row;
  });
}
```

The length difference is not complexity being added. It is requirements that were being ignored.

---

## 6. Applying the philosophy

### 6.1 The three questions before adding structure

1. **What does this buy right now?** A named, current benefit — or nothing.
2. **What does it cost permanently?** Reading, maintaining, testing, and the constraint it locks in.
3. **Can I get the benefit more directly?** Usually yes: a function, a clear name, or an explicit comment.

If any of the three makes you uncomfortable, do not add the structure yet. Write the simple version, note the pressure point, and revisit when there are two real cases.

### 6.2 When the philosophy conflicts with CODE-QUALITY

CODE-QUALITY is the enforcement layer for this document. Where CODE-QUALITY is silent, this document governs. Where they appear to conflict, CODE-QUALITY's rule wins on its own subject and the conflict is worth raising with the Owner if it recurs.

### 6.3 Completion criteria

The philosophy has been applied when:

- Every structure in the code has a stated reason that survives §6.1.
- No abstraction exists with a single hypothetical use case.
- Failure behaviour is explicit everywhere it matters.
- The code satisfies the requirements without adding generality for the future.
- Nothing was skipped for simplicity that §4 forbids skipping.

---

## 7. Related documents

| Document | Relationship |
|---|---|
| CORE.md | §1.3 and §6.1 frame this document's authority |
| CODE-QUALITY.md | Enforcement layer: what "well-built" looks like in code |
| DECISION-MAKING.md | How to choose between options once the philosophy has narrowed them |
| LIFECYCLE.md Stages 5, 6, 8 | Where this document is applied |
| SECURITY.md | Overrides this document on any safety question |