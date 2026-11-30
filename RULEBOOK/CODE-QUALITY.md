# Code Quality

**Purpose** — Define what professional-grade software engineering looks like in this project. This is the enforcement layer for ENGINEERING-PHILOSOPHY: philosophy says *build simply*, this document says *here is what "well" means in code*.

**Scope** — Always on for implementation work. Applies at Lifecycle Stages 6 and 8.

**Precedence** — Below CORE, LIFECYCLE, SECURITY, and DELIVERY-STANDARDS. Above domain documents on matters of structure and quality. Where a skill reference offers a language-specific rule that conflicts with this document on a general matter, this document governs.

---

## 1. The standard

> An experienced engineer who has never seen this code must be able to **read it, review it, understand it, change it, and test it** — without asking you anything.

Every rule below exists to serve that sentence. When a rule seems arbitrary, test it against it. When a rule would clearly obstruct it, raise the conflict rather than follow it.

---

## 2. Structure and organisation

| Requirement | Rule |
|---|---|
| **Clean organisation** | Folders group by responsibility, not by technical type. A folder of `utils/` holding everything from string helpers to database access is a smell; `string/`, `data/`, `platform/` is a shape. |
| **Logical boundaries** | Each module has one reason to change. If you cannot name it in one sentence, the boundary is wrong. |
| **Appropriate modularity** | Modules are small enough to hold in your head and large enough to do one whole thing. |
| **File size** | A file that requires scrolling to navigate is a signal. Split along the seams that already exist in the content. No fixed line limit; use judgement, and be honest about it. |
| **Consistent naming** | One term per concept across the whole codebase. `user`, `customer`, and `account` are not three names for one thing. |
| **Reusable components** | Extracted when there is a second real use case, on a named axis of variation (ENGINEERING-PHILOSOPHY §2.6). |
| **Conventions** | Match the codebase. Read the surrounding files before writing new ones. |

**Boundary test:** can you test this module in isolation, and change its implementation without editing its consumers? If not, the boundary is decorative.

---

## 3. Type safety

Types are the cheapest form of documentation and the cheapest form of verification. They cost nothing at runtime and catch whole classes of defect before execution.

| Requirement | Rule |
|---|---|
| **Strong typing by default** | Avoid `any` and `unknown`-by-default. Prefer `unknown` plus a narrowing guard over a cast. |
| **No unsafe assertions** | Type assertions (`as`, non-null `!`) are lies you are telling the compiler. Each one must be justified by a real invariant the compiler cannot see, with a comment stating that invariant. |
| **Explicit contracts** | Function signatures state their contract: inputs, outputs, and what is not accepted. Prefer domain types over primitives where the primitive is ambiguous (`UserId` over `string`). |
| **Validation at boundaries** | Every untyped input crossing a boundary — HTTP body, env var, file, external response, `JSON.parse` — is validated with a schema, not assumed. See SECURITY. |
| **Exhaustiveness** | Use discriminated unions and exhaustive switches so adding a variant becomes a compile error rather than a silent fallthrough. |
| **Honest types** | Do not type a function as returning `Foo` when it can return `null`. Do not type optional as required. A type that describes the happy path is worse than no type, because it is believed. |

```ts
// Bad: two lies, no explanation
const user = payload.users[0] as User!;
const name: string = user.profile.name;

// Good: the invariant is stated and checked
function findUser(payload: SearchResponse, id: UserId): User | undefined {
  return payload.users.find((u) => u.id === id);
}
```

---

## 4. Implementation quality

### 4.1 Functions

- **Small and focused.** One responsibility, one level of abstraction. If you need "and" to describe it, split it.
- **Few arguments.** Three or fewer as a rule; beyond that, take an options object or reconsider the responsibility.
- **Clear control flow.** Early returns over deep nesting. Guard clauses at the top. The happy path should read as a straight line.
- **No side effects hidden in getters, no I/O in pure logic.** Make the impurity visible in the name (`loadUser`, not `getUser` when it reads a database).

```ts
// Bad: nesting that must be mentally unwound
function process(items: Item[]) {
  const out = [];
  for (const item of items) {
    if (item.active) {
      if (item.value > 0) {
        if (!item.processed) {
          out.push(item.value * 2);
        }
      }
    }
  }
  return out;
}

// Good: the conditions read as a sequence
function process(items: Item[]) {
  return items
    .filter((i) => i.active && i.value > 0 && !i.processed)
    .map((i) => i.value * 2);
}
```

### 4.2 Errors

- **Handle errors explicitly.** Every failure path has a defined behaviour: which error type, what the caller sees, what gets logged, whether the operation is retryable.
- **Never swallow an error.** An empty `catch` is a defect. If you truly cannot handle it, rethrow wrapped with context.
- **Fail loudly and early** at boundaries; fail gracefully at the edges a user sees.
- **Never expose internal error detail to a client** — no stack traces, SQL, or identifiers in responses. See SECURITY §11.

```ts
// Bad: the error vanishes and the bug becomes unreproducible
try { await save(record); } catch {}

// Good: context added, and the failure is observable
try {
  await save(record);
} catch (err) {
  throw new SaveFailedError(`save(record) failed for user=${record.userId}`, { cause: err });
}
```

### 4.3 Comments

- **Comment why, not what.** If a comment restates the code, delete the comment or improve the code.
- **No narration.** `// increment counter` above `counter++` is noise.
- **Document non-obvious constraints** — the reason for an odd-looking guard, the bug it prevents, the external behaviour it works around. Cite the source when it is an external quirk.
- **Keep comments truthful.** A stale comment is an active lie that misleads every future reader.
- **Public APIs get doc comments** describing contract, edge cases, and error behaviour.

---

## 5. Avoiding bloat

> **If three clear lines can accomplish something safely and maintainably, do not write twenty.**

This is a graded requirement, not a style note. Bloated code is as much a defect as broken code — it is harder to review, harder to change, and it hides the actual logic inside scaffolding.

### 5.1 Prohibited patterns

| Anti-pattern | Why it is a defect |
|---|---|
| **Overly long functions** | Requires the reader to hold the whole thing in memory. Split by responsibility. |
| **Excessive conditional nesting** | Cognitive load multiplies. Invert conditions, extract, use early returns. |
| **Unnecessary wrappers** | A function that only forwards its arguments adds a name and a stack frame, and nothing else. |
| **Redundant state** | Derived values stored rather than computed become stale. Compute, or store with an explicit invalidation rule. |
| **Repeated validation** | Validate once at the boundary. Validating the same thing in three layers means three places to fix when it changes. |
| **Duplicate logic** | Two copies diverge silently. But do not abstract on the first similarity — see §5.2. |
| **Comments explaining obvious code** | Signals the code is unclear. Fix the names instead. |
| **Excessive defensive programming** | Branches for unreachable failures add untested code paths and imply guarantees that do not exist. |
| **One-use abstractions** | Indirection with no reuse. Inline it and name the concept with a function. |
| **Unnecessary dependencies** | Supply-chain surface, version churn, bundle size. Each must be justified. |
| **Complicated implementations of simple requirements** | The clearest signal: re-read the requirement, then re-read your code. |
| **Boilerplate generated "just in case"** | Scaffolded patterns that are never exercised. Delete them. |

### 5.2 The duplication boundary

There is a real tension between "no duplicate logic" and "no premature abstraction." Resolve it this way:

- **Exact duplication of non-trivial logic** → extract, if the logic is likely to change together.
- **Similarity that is coincidental** → leave it. The two blocks will diverge, and the abstraction will then be wrong.
- **Test the abstraction:** *when one instance changes, does the other have to change?* Yes → extract. No → separate code that happens to look alike.

### 5.3 Conciseness is not the goal

Never trade correctness, security, clarity, or maintainability for line count. The connection example in ENGINEERING-PHILOSOPHY §5.3 is longer than the broken version because it does more work. That is correct.

The measure is: **every line is doing necessary work, and nothing necessary is missing.** A long function full of necessary work beats a short one that is quietly wrong, and a short function that does the same job beats a long one that does the same job worse.

---

## 6. Dependency discipline

Before adding a dependency, check:
1. Can the standard library or existing project code do this correctly in reasonable lines?
2. Is it maintained, and what is its security history?
3. What is the licence, and is it compatible?
4. What does it pull in transitively?
5. Is its API the shape you want, or will you be fighting it?

Prefer fewer dependencies. Prefer well-established ones over new ones. Pin versions and understand the upgrade path.

---

## 7. Language-specific standards

This document sets the cross-language standard. **Detailed language and framework standards belong in `skills/`**, not here — a language manual does not belong in a constitution.

| Concern | Where it lives |
|---|---|
| TypeScript (`tsconfig`, narrowing, generics) | `skills/frontend/references/typescript.md` |
| React component patterns | `skills/frontend/references/react.md` |
| Next.js specifics | `skills/frontend/references/nextjs.md` |
| API design conventions | `skills/backend/references/api-design.md` |
| Postgres schema and query quality | `skills/database-engineering/references/schema-design.md`, `indexing.md` |
| Contract and program correctness | `skills/blockchain/references/smart-contract-security.md` |
| Performance technique | `skills/frontend/references/performance.md`, `skills/3d-development/references/performance.md` |

When a skill reference contradicts this document on a general matter, this document governs. When it is more specific on its own subject, it governs.

---

## 8. Pre-implementation and review checklist

Use this at Lifecycle Stage 6 (as you write) and Stage 8 (as you review). Answer every item.

**Structure**
- [ ] Each module has one responsibility I can state in a sentence.
- [ ] Naming uses one term per concept, matching the codebase.
- [ ] No file is long enough to need navigation aids.

**Types and contracts**
- [ ] No unjustified `any`, `as`, or non-null assertions.
- [ ] Every boundary input is validated.
- [ ] Return types are honest about null/undefined/failure.

**Implementation**
- [ ] Functions do one thing at one level of abstraction.
- [ ] Control flow reads as a straight line on the happy path.
- [ ] Every error path has defined behaviour; nothing is swallowed.
- [ ] Comments explain *why*, and none of them are stale.

**Bloat**
- [ ] No wrapper that only forwards.
- [ ] No derived state stored without invalidation.
- [ ] No defensive branch for an unreachable failure.
- [ ] No abstraction with a single real use case.
- [ ] Nothing added "in case it is needed later."

**Dependencies**
- [ ] Every new dependency passes §6.

**Verification**
- [ ] Build clean, type-check clean, lint clean.
- [ ] Tests pass, including the ones I added.

---

## 9. Related documents

| Document | Relationship |
|---|---|
| ENGINEERING-PHILOSOPHY.md | The *why* this document enforces. |
| LIFECYCLE.md | Stages 6 and 8. |
| SECURITY.md | Overrides this document on validation, error exposure, and access control. |
| DELIVERY-STANDARDS.md | Stage 8 output and the exit gate. |
| `skills/*` | Language and framework depth. |