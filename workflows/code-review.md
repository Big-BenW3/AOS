# Code Review

**Lifecycle stages:** 8 — applied to your own diff before anyone else's, and to theirs.
**When to run:** Whenever a diff exists and Stage 7 is green. Self-review is never skipped at any size (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §8); a formal second review enters when the change is consequential, crosses a boundary, or touches security, money, or data integrity.
**Entry conditions:** The diff builds, type-checks, lints clean, and the tests pass at this commit. A review requested on a red diff is a review of the wrong thing — the reviewer's first finding will be "it does not build," and every other comment is provisional.
**Completion criteria:** Every blocking comment is resolved or escalated. Every non-blocking comment and nit has an explicit author response. The refined diff is still green, and `git show --stat` matches the stated intent (`skills/git/references/commit-hygiene.md` §9).

---

## 1. What this workflow decides

Review exists to catch what the author cannot see in their own work. It is the last stage that runs before the change becomes part of the system, and it is the cheapest place to find a defect that costs hours in production.

Two obligations run through the whole procedure, and they belong to different people:

- **The author owes a reviewable diff.** A 3,000-line pull request with the description "fixes the export" is not reviewed; it is skimmed (`skills/git/references/remotes-and-collaboration.md` §4).
- **The reviewer owes a reading.** Reading line 1 first and arriving at the end is not reviewing. The order in §4 is the difference between reviewing the change and reviewing the diff.

Neither obligation is satisfied by approval. Approval is the *output* of a review, not a substitute for one.

### When a second reviewer is required

Self-review is never skipped. A second reviewer is required when the change is consequential, crosses a boundary, or touches security, money, or data integrity (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §8). Concretely:

| Trigger | Why a second reader is mandatory |
|---|---|
| An authentication, authorization, or session change | The author already knows the check exists; only a second reader verifies it is on the *right object* |
| A new or changed public API surface | Every future caller inherits the shape. It is expensive to reverse and cheap to argue about now |
| A schema change involving personal, financial, or sensitive data | It triggers the security review (`RULEBOOK/SECURITY.md` §15) and is a Level 3 decision (`RULEBOOK/CORE.md` §4.2) |
| Money movement, balances, or data integrity | Its failure is not detectable by the user in time (`skills/testing/references/test-strategy.md`, "Test types by workload") |
| A shared boundary other teams consume | The author cannot see the callers they do not own |
| A dependency addition | It is a permanent security and maintenance commitment (`RULEBOOK/SECURITY.md` §13) |

A second review earns its keep only if it adds something self-review structurally cannot: **a reader who did not write the code, does not hold the author's assumptions, and cannot see the author's intent.** If the second reviewer reads only the description and the tests, or defers to the author's reasoning because it sounds plausible, the review is theatre. The single most useful thing a second reviewer can say is "I cannot tell from this diff whether X is safe" — that sentence is the review.

---

## 2. The author's obligation: a reviewable diff

Prepare the diff before requesting review. Every minute spent here is repaid several times over, because a diff that needs explaining gets explained in comments, and comments are where review time goes to die.

| Requirement | The test | Where it is defined |
|---|---|---|
| **Small** | Would ~400 lines be the point past which review quality collapses? Then split | `skills/git/references/remotes-and-collaboration.md` §4 |
| **One logical change** | Can you describe it in one sentence without "and"? | `skills/git/references/commit-hygiene.md` §2 |
| **A message that says why** | Does the description carry what the diff cannot — the problem, the rejected alternative, the consequence? | `skills/git/references/commit-hygiene.md` §3 |
| **Current** | Rebased on the trunk, so the reviewer reads the change, not the conflicts | `skills/git/references/remotes-and-collaboration.md` §4 |
| **Green before pushing** | Build, lint, type-check, tests — locally, on the branch you are pushing | `skills/git/references/remotes-and-collaboration.md` §4 |
| **Self-reviewed first** | You read your own diff as a reviewer before anyone else did | `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §8 |

**Separate formatting churn from logic changes.** A formatter run across a file and a behaviour fix in one diff produce a diff nobody can read: `git blame` becomes useless, and the logic change is invisible inside whitespace. Run the formatter in its own commit, before or after the change, never inside it (`skills/git/references/commit-hygiene.md` §6).

**Never mix in unrelated changes.** The test from `skills/git/references/commit-hygiene.md` §2: would a reviewer's approval of one change imply approval of the other? Would you revert them together? If not, they are two commits. The practical mechanism is `git add -p` — stage the hunks that belong to this change, commit, then stage the rest. Most hygiene problems are solved here, before any history rewriting is needed.

The PR description is a communication artifact (`RULEBOOK/COMMUNICATION.md` §2, delivered at the end and attached to the change). Write what you would have told the reviewer at the start of the work: what you understood, what you decided, what you did not cover, and what you could not verify. §14 is the worked example.

### Splitting a diff that is too large

A diff past roughly 400 lines is not reviewed; it is skimmed (`skills/git/references/remotes-and-collaboration.md` §4). Split by logical change, and split in the order that makes each piece independently reviewable:

1. **Mechanical moves first.** Renames, file relocations, formatter runs, and dependency bumps go in their own commits at the front. A pure move is reviewable by inspecting that nothing changed, which takes seconds rather than an hour.
2. **The behaviour-preserving refactor second.** If the feature needs a structural change to land cleanly, extract or move the code in a commit that does not alter behaviour — with the tests proving it (`workflows/refactoring.md` is the procedure).
3. **The behaviour change last**, and as small as it can be.

Three 120-line PRs are reviewed properly in the time one 2,000-line PR is skimmed. The split also buys you `git bisect` and `git revert` (`skills/git/references/commit-hygiene.md` §7): a bug introduced by the migration is then distinguishable from a bug introduced by the dependency bump, which it never is when they share a commit.

### Self-review, concretely

Read your own diff before anyone else does (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §8). The commands, in order:

```console
$ git log --oneline main..HEAD        # how many logical changes are actually here?
$ git show --stat main..HEAD          # does the file list match the stated intent?
$ git diff main...HEAD               # the whole change, top to bottom, as one diff
```

`git show --stat` is the cheapest review available: the file list should match the sentence in your subject line. When it does not, the commit is not what you think it is (`skills/git/references/commit-hygiene.md` §9). `git diff main...HEAD` with three dots shows the change against the merge base rather than against the tip, which is the diff the reviewer will actually see.

Then read the diff as a stranger. Two habits make it work: read it in the order the author wrote it rather than the order the files happen to be listed in, and ask of every hunk "what did I assume when I wrote this that is not visible here?" The assumptions you cannot justify in the description are the ones the reviewer will block on.

---

## 3. The review sequence

```mermaid
flowchart TD
    A["Stage 7 green — diff ready"] --> B{"Is the stated intent clear?"}
    B -->|"no"| C["First comment: restate the why<br/>before any line-level feedback"]
    B -->|"yes"| D["Pass 1 — correctness and edges"]
    D --> E["Pass 2 — security, SECURITY §16"]
    E --> F["Pass 3 — do the tests test the behaviour"]
    F --> G["Pass 4 — structure and coupling"]
    G --> H["Pass 5 — naming and readability"]
    H --> I["Pass 6 — mechanics: CODE-QUALITY §8, bloat"]
    I --> J["Ask: should this change exist at all"]
    J --> K["Label every finding: blocking / non-blocking / nit"]
    K --> L["Author responds: change it,<br/>change it differently, or push back"]
    L --> M{"Blocking item unresolved?"}
    M -->|"yes"| N["Re-read the delta only"]
    N --> O{"Blocking resolved?"}
    O -->|"no"| P["Escalate to Owner — CORE §4"]
    O -->|"yes"| Q["Approve"]
    M -->|"no"| Q
```

**What this shows and why the order is the order.** The review runs as a fixed sequence of passes, not as a single reading, because the passes have different costs and different values and they are not interchangeable. A correctness defect in a beautifully named function is worse than an ugly function that works, so correctness is read first and style is read last. The intent check sits before everything because a reviewer who cannot state what the change is for cannot judge any of the later passes — every subsequent finding would be a guess. The loop at the bottom is the part most reviews get wrong: after the author responds, the reviewer re-reads the *delta*, not the whole diff, because re-reading everything costs the reviewer time they will not spend next time and trains the author to batch feedback. Escalation is a node in the diagram rather than an exception to it, because a disagreement that is genuinely a Level 3 decision is not resolved by persistence — it is resolved by the Owner (`RULEBOOK/CORE.md` §4.2).

---

## 4. The reviewer's reading order

Read in this order, and do not skip forward:

1. **The stated intent.** What is this change for, and what did it reject? If the description does not say, stop.
2. **The diff.** The whole thing, in the order the author wrote it.
3. **The tests.** What the tests assert, and whether they assert the behaviour or the implementation.
4. **Everything else.** The checklist, the bloat pass, the scope question.

If the intent is unclear, **that is the first comment — before any line-level feedback.** "I cannot tell from the description whether this is meant to fix the race or only to make the logging louder; the two have different risks" is a more valuable comment than any ten notes about naming, because until it is answered, every other note is provisional. A reviewer who starts at line 1 reviews the wrong thing: they review the code that was written rather than the change that was proposed, and the commonest result is a wave of style comments on a diff that should not exist at all.

---

## 5. What to look for, in priority order

The order is not arbitrary. It ranks by the cost of the defect if it ships, and by how likely the defect is to survive review unnoticed.

| # | Pass | Why it sits here |
|---|---|---|
| 1 | **Correctness and edge cases** — does it do what the intent says, on the boundary, on the empty input, on the second call, under concurrency | A wrong change that is beautifully structured is worse than an ugly change that works. This is also the pass the author is *least* able to do on their own work, because they tested the path they were thinking about. |
| 2 | **Security** — `RULEBOOK/SECURITY.md` §16, item by item, for the surface touched | Security is second only to CORE in precedence (`RULEBOOK/CORE.md` §7). More practically: authorization and injection defects look like ordinary code. `findById(req.params.id)` reads exactly like `findByIdForUser(req.params.id, req.user.id)`. That is why it gets its own pass rather than being folded into correctness. |
| 3 | **Do the tests actually test the behaviour?** | A green suite that asserts nothing is the reason defects reach production. A test that asserts a mock was called proves the mock was called. This pass comes after security because the security negative path is one specific instance of it, and it comes before structure because a suite coupled to the current structure constrains every future refactor. |
| 4 | **Structure and coupling** | It determines the cost of the *next* change, which is the only cost that compounds. It is not pass 1 because a well-structured wrong implementation still has to be rewritten. |
| 5 | **Naming and readability** | `RULEBOOK/CODE-QUALITY.md` §2. One term per concept; a boundary test the next engineer can apply. Cheap to fix, and it makes every later read cheaper. |
| 6 | **Style** | The cheapest comments and the least valuable. Nearly all of it should be automated; if you are writing style comments by hand, the linter is missing a rule. |

**Never lead with a style comment.** The author reads the first thing you wrote as the most important thing you found. Opening with "use `const` here" on a diff with an unchecked ownership check teaches the author that your reviews are noise, and the next review gets skimmed.

### Each pass in practice

The pass table says *what* to look at. These are the questions that actually find things in it:

- **Correctness and edges** — What happens on the empty input, the first call, the second call, the concurrent call? Does the happy path read as a straight line, and does every `catch` either handle the error or rethrow it with context (`RULEBOOK/CODE-QUALITY.md` §4.2)? Is there a path where a partial write leaves state inconsistent?
- **Security** — Is every new endpoint denied by default and authorized per request, per object, on server-held state? Are boundary inputs validated against an allowlist? Does any response, log, or header carry internal detail? Does any error path fail *open*?
- **The tests** — Would each test fail if the code were wrong? Do they assert public behaviour or the shape of a mock? Is there a negative path for every branch that has defined behaviour, and for every protected operation? Name the defect each test catches; if you cannot, it is a ritual (`skills/testing/references/test-strategy.md`).
- **Structure and coupling** — Can each module be changed without editing its consumers, and tested in isolation? Does a change here force a change somewhere unrelated? Is there a second caller for the abstraction that was just introduced?
- **Naming** — Is there one term per concept across the whole codebase, and does it match the term the codebase already uses? `user`, `customer`, and `account` are not three names for one thing.
- **Style** — Is any of this not already covered by the linter or the formatter? If so, that is the finding, and it belongs on the tooling rather than in this review.

---

## 6. The mechanical pass — `RULEBOOK/CODE-QUALITY.md` §8

Run the checklist mechanically, answering every item rather than the ones that catch your eye. It is mechanical on purpose: it is the pass that catches what judgement misses, because judgement is attracted to interesting code and the defects are usually in the boring part. Where an item does not apply, say so in one clause; a silently skipped item is an unanswered one.

**Structure** — each module has one responsibility you can state in a sentence; naming uses one term per concept and matches the codebase; no file is long enough to need navigation aids.

**Types and contracts** — no unjustified `any`, `as`, or non-null assertion (each one needs a stated invariant the compiler cannot see); every boundary input is validated; return types are honest about null, undefined, and failure.

**Implementation** — functions do one thing at one level of abstraction; control flow reads as a straight line on the happy path; every error path has defined behaviour and nothing is swallowed; comments explain *why* and none of them are stale.

**Bloat** — see §7. This is the section that most often produces a blocking comment.

**Dependencies** — every new dependency passes `RULEBOOK/CODE-QUALITY.md` §6: standard library first, maintenance and security history, licence, transitive pull-in, API shape. A new dependency is also a permanent security commitment (`RULEBOOK/SECURITY.md` §13), and it triggers §15's security review.

**Verification** — build clean, type-check clean, lint clean; tests pass, including the ones added in this change. Read the output rather than glancing at the exit code (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §7).

---

## 7. The bloat check

Bloated code is a defect, not a preference (`RULEBOOK/CODE-QUALITY.md` §5). It is harder to review, harder to change, and it hides the actual logic inside scaffolding — which is precisely why it survives review: it does not look broken.

The four patterns that survive review most often, and what to say about each:

| Pattern | The comment |
|---|---|
| **An unnecessary wrapper.** A function that only forwards its arguments adds a name and a stack frame, and nothing else. | "This wrapper only forwards to `computeProration`; inline it at the call site so the reader goes straight there." |
| **A defensive branch for an unreachable failure.** (`RULEBOOK/CODE-QUALITY.md` §3 table: a defensive branch for a failure that cannot occur, unless the failure mode is reachable and you can describe how.) | "Blocking: this branch handles `null` from `findById`, which returns `Order \| undefined` and is already checked above. An untested branch implies a guarantee that does not exist — delete it, or tell me how `null` is reachable." |
| **An abstraction with one real caller.** An interface with one implementation, a factory with one product. | "Non-blocking: `InvoiceExporter` has one implementation and no second axis of variation. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6 wants two real call sites before this exists. Ship the concrete function; extract when the second one appears." |
| **A comment restating the code.** `// increment counter` above `counter++`. | "Nit: this comment repeats the line. Delete it, or rename `x` so the line explains itself." |

Two more from §5.1 that appear in review constantly: **redundant state** (a derived value stored without an invalidation rule — it will be stale), and **repeated validation** at three layers, which means three places to fix when it changes. On duplication, apply the §5.2 boundary rather than the reflex: *when one instance changes, does the other have to change?* Yes → extract. No → leave the two blocks alone; they will diverge, and the abstraction will then be wrong.

---

## 8. "Does this change need to exist?"

Before the first line-level comment, ask whether the diff should exist at all. This is the question reviewers skip, because by the time a diff arrives it has momentum.

- **Scope.** Does every file in `git show --stat` serve the stated intent? A drive-by rename in a bug fix is two changes wearing one description.
- **Gold-plating.** A configuration option with no runtime need, a caching layer with no measured read, generality for a requirement that does not exist today. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 is the table; each item needs a justification that survives scrutiny before it may be crossed.
- **Solving a problem nobody reported.** The strongest test in that document: *if the requirement never grows, is this extra structure wasted?* If yes, it is speculative.

This is not permission to block anything unfamiliar. It is a question, asked once, in a comment, before the reviewer spends an hour on a diff that should be two commits or should not be one. "Non-blocking, but worth asking: the description does not mention the retry wrapper — is there a failure we have actually seen that motivates it?" is usually the right form.

---

## 9. How to comment

Four rules, and they are about the comment, not the code.

**Comment on the code, not the author.** "This branch is unreachable because the caller checks `undefined` first" — not "you forgot to check." The first is a fact about the diff that survives the author leaving the team; the second is a fact about a person that does not.

**Give the reason and a concrete alternative.** A comment without a reason is a preference, and preferences get argued. A comment without an alternative is a complaint. "Blocking: use `findByIdForUser(req.params.id, req.user.id)` and return 404 when it is empty — see the pattern at `invoices.ts:41`" is actionable in ninety seconds. "This looks wrong" is a request for the author to do your work.

**Label every comment explicitly.** Blocking, non-blocking, or nit. A reviewer who does not label forces the author to guess, and the author will guess wrong — usually by over-applying a nit and under-applying a blocker. Label the same way every time so the author learns to triage.

| Label | Means | Author must |
|---|---|---|
| **Blocking** | The change is not correct, not safe, or not reviewable as it stands | Resolve before merge, or escalate |
| **Non-blocking** | The change would be better with this; it is not wrong without it | Respond with change, different change, or pushback |
| **Nit** | Preference, style, or an observation | Take it or leave it; silence is an acceptable answer |

**Ask a question when you have one.** "Do we need the `Content-Length` header, or does the framework set it?" beats asserting a fix you have not worked out. A wrong assertion from a reviewer is more expensive than a question, because the author will implement it.

### The comment exchange

```mermaid
sequenceDiagram
    participant A as Author
    participant R as Reviewer
    R->>A: Blocking + reason + concrete alternative
    A->>R: Change it / change it differently + reason / push back + reason
    alt Blocking, unresolved
        R->>A: Re-state the risk, or escalate to Owner (CORE §4)
    else Blocking, resolved
        R->>R: Re-read the delta, not the whole diff
        R->>A: Approve
    end
```

**What this shows and why the flow makes sense.** The exchange is a loop with exactly one terminal state per comment, and every comment leaves the author with three options rather than two. The "change it differently" branch is the one reviews most often miss: without it, the author's only choices are compliance or silence, and compliance is how a reviewer's wrong suggestion ends up in the codebase. The escalation branch is on the diagram because an unresolved blocking comment is not resolved by repetition — if it is a Level 3 disagreement, the Owner decides (`RULEBOOK/CORE.md` §4.2). Finally, the reviewer re-reads the *delta* rather than the original diff, because that is what keeps a second review cheap enough to actually happen.

---

## 10. Worked example: blocking versus non-blocking

The diff under review:

```diff
+app.get("/api/orders/:id/export.csv", requireAuth, async (req, res) => {
+  const order = await db.orders.findById(req.params.id);
+  if (!order) return res.status(404).end();
+
+  const rows = order.items.map((i) => [i.sku, i.qty, i.unitPrice].join(","));
+  const csv = ["sku,qty,unit_price", ...rows].join("\n");
+
+  res.setHeader("Content-Type", "text/csv");
+  res.setHeader(
+    "Content-Disposition",
+    `attachment; filename="${order.customerName}.csv"`,
+  );
+  res.send(csv);
+});
```

**Blocking — authorization.** "Blocking: `findById` takes no user, so any authenticated user can export any order by ID. This is IDOR, the commonest auth bug in real systems (`RULEBOOK/SECURITY.md` §3.2). Use `findByIdForUser(req.params.id, req.user.id)` and keep the 404 — the response must not distinguish 'missing' from 'not yours.'"

**Blocking — header injection.** "Blocking: `order.customerName` is interpolated into a header unescaped. A name containing `\r\n` injects a response header, and `RULEBOOK/SECURITY.md` §5 requires newlines in header values to be rejected. Sanitise it to an allowlist (`[A-Za-z0-9._-]`) and fall back to `order-${order.id}.csv`."

**Blocking — the CSV values.** "Blocking: the row joins raw values on `,`. A SKU containing a comma or a quote splits the row, and a value beginning `=`, `+`, `-`, or `@` is a spreadsheet formula that executes when the file is opened. Quote and escape every field, and prefix the formula-leading characters. The export is the feature; malformed output is a defect, not polish."

**Blocking — the missing negative test.** "Blocking: there is no test that a second user's request for this order returns 404. `RULEBOOK/SECURITY.md` §16 requires the negative path exercised with a real request, not reasoned about. Add `it('returns 404 when the order belongs to another user')` against a real session."

**Non-blocking — test coverage.** "Non-blocking: the empty-order case (no items) is untested. It produces a header-only CSV, which I think is right, but nothing pins it. Add it if it is cheap; the header and formula cases above matter more."

**Non-blocking — structure.** "Non-blocking: `toCsv(order)` belongs in `exports/csv.ts` beside the other formatters rather than inline in the route. Not blocking — it is one caller today and the extraction can wait for the second."

**Nit.** "Nit: `rows`/`csv` would read better as `bodyRows`/`document`, and a trailing `\n` on the document is conventional."

Note the shape of every one of these: a label, a reason tied to a rule, and either a concrete alternative or a question. None of them says "you should know better," and none of them requires the author to reverse-engineer the reviewer's intent.

---

## 11. How to receive review

Every comment gets one of three responses. Nothing else counts as a response, including silence and "done."

| Response | When | What it must contain |
|---|---|---|
| **Change it** | The comment is right and you agree | The change. Nothing more. |
| **Change it differently** | The comment identified a real problem but the proposed fix is wrong or overreaches | The reason, in one or two sentences, plus the alternative you took |
| **Push back** | You believe the comment is wrong | The reason, with the specific case or invariant the reviewer did not have |

"Done" in response to an unexplained comment is how wrong changes get made. The reviewer finds a defect; you cannot see it; you implement their suggested fix anyway; the fix is worse than the defect and now nobody can tell which of the two is load-bearing. Responding with a reason costs one sentence and prevents that, and it also tells the reviewer whether their comment was useful — which is how their next one gets better.

Pushback is expected, not adversarial. A reviewer whose comments are never questioned is a reviewer whose comments are not being read.

---

## 12. Disagreements

Two different situations wear the same clothes.

**A reversible choice.** If the decision is wrong in a way you can fix in minutes or days (`RULEBOOK/CORE.md` §4.3's minute test), accept the reviewer's position and move on. Reviewers disagree about names, boundaries, and error shapes constantly, and none of it is worth the round trip. Consistency with the codebase is worth more than your preference (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9), and the reviewer is as entitled to their taste as you are to yours. Record the disagreement in one line if it constrains later work; otherwise drop it.

**A genuine Level 2 or Level 3 decision.** Escalate to the Owner when the disagreement is about:

- a public API, a shared boundary, or a schema change (`RULEBOOK/DECISION-MAKING.md` §4 rows marked 3);
- a security or privacy trade-off — weakening a control, loosening access, changing what data is collected or retained;
- an irreversible operation;
- a scope change that changes cost, time, or risk.

Escalating is not a failure of the review. The lifecycle pauses for it; it does not proceed optimistically and get retroactively approved (`RULEBOOK/CORE.md` §3.3 rule 5). Present it the way `RULEBOOK/COMMUNICATION.md` §4.3 specifies — the question, why it matters, the options, your recommendation, and whether approval is required — and record the outcome as a decision record (`RULEBOOK/DECISION-MAKING.md` §5).

---

## 13. What a review must never do

1. **Never approve to unblock a deadline.** An approval is a statement that you read the diff and believe it is correct, safe, and maintainable. Schedule pressure is the Owner's decision to make, with the risk stated, not yours to paper over with a signature.
2. **Never weaken or delete a test to get green.** Relaxing an assertion, disabling a check, or narrowing a test to make it pass is a green suite over a weakened contract — a defect with evidence attached (`skills/product-engineering/references/engineering-quality-review.md` §3 principle 10, `RULEBOOK/CORE.md` §6, `RULEBOOK/DELIVERY-STANDARDS.md` §2.3). If a test fails, the test found an invariant: fix the code, or change the test deliberately, with a reason, in its own commit.
3. **Never let "the tests pass" substitute for reading the change.** Tests prove the things someone thought to assert. A suite that passes over an unchecked ownership check is not evidence of safety; it is evidence of what was imagined. Read the diff.
4. **Never approve a diff you have not read to the end.** Partial reading produces partial findings, and partial findings are worse than none because they carry the authority of a completed review.

---

## 14. Worked example: a PR description

**Bad.** The description restates the diff and carries nothing the diff could not:

> This PR adds the uniqueness check on the signup email and fixes the resulting 500.

Every word is visible in the diff. It does not say why the 500 happened, what alternative was rejected, what is not covered, or what was verified. The reviewer must ask three questions before they can review anything, and the reader in six months learns nothing about what was being defended against.

**Good.** From `skills/git/references/remotes-and-collaboration.md` §5 — every section is information the diff cannot carry:

```markdown
## What this changes and why

The signup form returned a 500 on an existing email because the unique-index
violation surfaced as an unhandled constraint error. This maps it to the existing
409 ConflictError so the client can show the field-level error.

## Rejected alternative

A pre-check SELECT before insert. It is a TOCTOU race against the constraint the
database already enforces, and it would still 500 under concurrency.

## Scope

- Adds the 409 mapping to the signup route only.
- Does not touch the login route, which has no unique constraint to hit.
- No schema change.

## Not covered / known limitations

- The client shows a generic field error; a specific "email already in use"
  message needs a copy change, tracked separately.
- Not verified against the production data volume — the seeded local set is 40 rows.

## Verification

- `npm test` — 142 passed, 0 failed (full output in the CI run, not pasted here
  because it is 600 lines).
- Manual: duplicate email submitted, 409 returned with the shared error shape.

Refs: INC-2291
```

The rejected alternative is the highest-value section, because it is the one line nobody can reconstruct from the diff later. "Not covered" is the second: it is where the author states the risk they took, so the reviewer can accept it or block it deliberately rather than discovering it.

---

## 15. Related documents

| Document | Relationship to this workflow |
|---|---|
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §8 | The stage this workflow executes; self-review before requesting another's |
| `RULEBOOK/CODE-QUALITY.md` §5, §6, §8 | The bloat prohibitions, dependency discipline, and the mechanical checklist |
| `RULEBOOK/SECURITY.md` §15, §16 | When the security review is mandatory, and the checklist it walks |
| `RULEBOOK/DELIVERY-STANDARDS.md` §1–§3 | The bar the approved diff must clear, and the handoff it feeds |
| `RULEBOOK/COMMUNICATION.md` §4, §5 | The PR description as a communication artifact; explained diagrams |
| `RULEBOOK/CORE.md` §4 | Which disagreements escalate, and which are the reviewer's call |
| `skills/git/references/commit-hygiene.md` | One logical change; the message that says why |
| `skills/git/references/remotes-and-collaboration.md` §4–5 | PR size limits; the description as the reviewer's artifact |
| `skills/product-engineering/references/engineering-quality-review.md` | The good-versus-bad matrix, including the Testing row |