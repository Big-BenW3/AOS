# Bug Investigation

**Lifecycle stages:** 2 → 6 → 7 → 10 (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §13). Investigate, fix, verify, hand off. Stage 5 is entered only if the fix changes structure, and Stage 3 only if the diagnosis reveals a requirement defect.

**When to run:** A symptom is reported — an error, a wrong output, a crash, a regression — and the job is to make it stop, correctly. This is the path for "this endpoint returns 500" and for "the total is off by one cent" alike.

**Entry conditions:** A symptom that can be stated, and at least one of: a reproduction, a log line, a stack trace, a commit range, or a report with a timestamp. None of these is optional to collect, but their absence is a finding to record, not a reason to start guessing.

**Completion criteria:** The cause is stated as a mechanism (or honestly stated as unknown), a fix addresses that cause, the reproduction passes, the existing suite is green, a regression test exists, and the handoff states impact, fix, and what could not be verified.

Load with `RULEBOOK/PROBLEM-SOLVING.md` (the method), `RULEBOOK/SECURITY.md` (every bug is a candidate vulnerability), and `workflows/debugging.md` whenever the cause is not yet known and finding it is the work.

---

## 1. The symptom-versus-cause rule

"The endpoint returns 500" is a symptom. "We issue 40 queries per request and 38 of them repeat the same lookup" is a cause. A symptom tells you where to look; a cause tells you what to change. Restate the problem until the cause is visible, and if it is not visible after a bounded search, say so in those words rather than inventing a plausible mechanism.

The restatement test: say the problem in one sentence and ask whether the sentence describes the *problem* or your *assumed fix*. "The pool timeout is too short" describes an assumed fix. "Each request holds a pool connection for 38 sequential queries" describes the problem. The second sentence survives being wrong; the first cannot.

Three consequences, and they are not negotiable:

- **A fix applied to a symptom is a defect with evidence attached.** Widening a timeout, catching the exception, or retrying the operation removes the report, not the failure. The failure now recurs silently, with no log line to find it by.
- **"Unknown" is an acceptable diagnosis.** "Not diagnosed; here is what we ruled out and here is the mitigation we shipped" is a legitimate Stage 2 output (`RULEBOOK/PROBLEM-SOLVING.md` §9). "Probably a race somewhere" is not — it is speculation wearing a diagnosis's clothes.
- **The cause you state is the claim you will be held to.** State it precisely enough to be falsified. "Something in the serializer" cannot be wrong, which is how you know it is not a claim.

---

## 2. Step 1 — reproduce

Before reading a single line of source, establish whether the failure is observable on demand. A reproduction converts an anecdote into an experiment: without one you are changing code and hoping, which is indistinguishable from guessing.

Ask, in order:

1. **Does it happen every time?** Deterministic failures are a gift — you can bisect, instrument, and step. Intermittent failures require characterising the condition before anything else.
2. **What is the minimal reproduction?** The smallest command, request, input, or script that fails. Shrink through the whole investigation, not once at the start; the minimal reproduction at the end is what becomes the regression test.
3. **What exactly does "works" mean?** A specific output, a specific status code, a specific assertion — not "looks fine."

```console
$ curl -sS -o /dev/null -w '%{http_code}\n' http://localhost:3000/api/reports/summary
500

# 12 attempts, sequential — is it deterministic?
$ for i in $(seq 1 12); do curl -sS -o /dev/null -w '%{http_code} ' \
    http://localhost:3000/api/reports/summary; done; echo
200 200 200 200 200 200 200 200 200 200 200 200

# 16 concurrent requests — the condition may be load, not the request itself
$ hey -n 400 -c 16 http://localhost:3000/api/reports/summary
...
Status code distribution:
  [200]  342 responses
  [500]  58 responses
```

That last block is a reproduction: 400 requests, 16 concurrent, roughly 1 in 7 fails. Write it down verbatim — it is the artifact you will re-run at Step 7.

### 1.1 When it is deterministic

Shrink immediately and keep the shrunk form under version control or in the ticket. A deterministic reproduction is also your bisect oracle (`git bisect run` needs exactly this — a command that exits non-zero on failure).

### 1.2 When it is intermittent

An intermittent failure is not a blocker to guess past. It is a different investigation, and the first task is to characterise it. Gather four things before touching code:

| Dimension | What to establish | Where it comes from |
|---|---|---|
| **The condition** | Concurrency, a specific record, a specific user, a specific time | The reporter, the logs, the failing payload |
| **The frequency** | 1 in 8, once a day at 03:00, only on Tuesdays | Count the occurrences; a single sighting is not a frequency |
| **The environment** | Production only, staging and production, one region, one node | Deploy records, hostnames in the log lines |
| **The timing** | Within N ms of the previous request, after N seconds of uptime, after a deploy | Timestamps, uptime, the deploy log |

With those four you can usually construct a reproduction — concurrency, a repeated window, a seeded dataset — and if you cannot, you have narrowed the search rather than stalled. If you cannot reproduce at all after a bounded attempt, **record that as the finding**: "not reproducible locally; occurs 1 in 7 under 16-way concurrency in production; not reproduced sequentially" is a precise, useful statement. "Cannot reproduce" alone is not, and it is the sentence that precedes a guess.

Never treat an intermittent failure as low priority because it is intermittent. Concurrency bugs are intermittent *and* catastrophic; see `workflows/debugging.md` §6.

---

## 3. Step 2 — gather evidence, ordered by cost

Cheap first. The stack trace you already have is free; a profiler is minutes of setup and you will read its output wrong if you do not yet know what you are looking for. Never skip to the most expensive tool because it feels thorough.

| Order | Evidence | Command / source | Cost |
|---|---|---|---|
| 1 | The actual error and stack trace | The exception text, verbatim, including the innermost frame | Free |
| 2 | Logs for the specific request | `grep -F 'req-7f3a' app.log \| tail -50` — the correlation ID, not a time window | Seconds |
| 3 | The failing test | The test runner's output for the one failing test, not the suite summary | Seconds |
| 4 | Recent commits and deploys | `git log --oneline -20`, the deploy log, `git tag --sort=-creatordate \| head -3` | Seconds |
| 5 | Config and environment diff | `git diff v2.4.0 -- .env.example docker-compose.yml k8s/`, `printenv \| sort` | Seconds |
| 6 | The data involved | The failing record, the count of rows, the shape of the payload | Minutes |
| 7 | Instrumentation | Log lines at the boundary (`workflows/debugging.md` §3) | Minutes |
| 8 | Debugger | `node --inspect-brk`, `python -m pdb` (`workflows/debugging.md` §4) | Minutes |
| 9 | Profiler | Only for performance symptoms, after a measurement exists | Tens of minutes |

Three rules on reading it:

- **Read the whole error.** The innermost frame of a stack trace names the frame that threw; it rarely names the frame that is culpable (`workflows/debugging.md` §2).
- **One line of evidence, one source.** Do not assemble a theory from four half-remembered log lines. Copy the output.
- **An unexplainable line is a fact, not noise.** If a log line does not fit your emerging theory, the theory is wrong, not the log.

The cheapest evidence is one failing request followed end to end, which is why the correlation ID is generated at the boundary and attached to every hop:

```mermaid
sequenceDiagram
    participant C as Client
    participant A as API handler
    participant S as getProjectSummary
    participant D as Database pool
    C->>A: GET /api/reports/summary (x-request-id: req-7f3a)
    A->>S: summarise(user, req-7f3a)
    loop one query per project
        S->>D: SELECT owner FROM users WHERE id = ?
    end
    D--xS: PoolTimeoutException after 5 s
    S-->>A: rethrown with cause preserved
    A-->>C: 500 + correlation ID
```

*What this shows:* one grep — `grep -F req-7f3a app.log` — yields the whole failing path: the route, the function, the number of database round-trips, and the timeout that ended it. The alternative is a time-window search across four services that returns every line logged in the same second, which is what you do instead when no ID was propagated. That is the entire argument for generating the ID once at the boundary and attaching it to every hop (`skills/devops-infrastructure/references/logging.md` §3): it converts a log search from a sampling exercise into a lookup.

---

## 4. Step 3 — form a hypothesis, and state it

A hypothesis is a sentence with a falsifier attached. Write it, then write what would confirm it and what would kill it. If you cannot name either, you do not have a hypothesis — you have a guess with a document attached, and a guess with a document attached is worse than a guess because it stops the search.

```markdown
**Hypothesis:** each `/api/reports/summary` request issues one query per project
(N+1 in `getProjectSummary`), so the fixed-size pool is held for tens of
sequential round-trips and concurrent requests exhaust it inside the 5 s acquire
timeout.

**Confirms it:** the query count per request drops to a constant small number
after the fix, and the 16-way concurrent run goes green for 400 requests.

**Falsifies it:** the query count is already constant, or the same 1-in-7 failure
survives at concurrency 1 after the fix.
```

A hypothesis also needs a **predicted observation**, not just a confirmation. "If this is right, we will see exactly 38 `SELECT ... FROM orders` lines per request ID in the log" is checkable in one command; "the bug is in the serializer" is not.

State the hypothesis before running the check. Doing it after is how a coincidence becomes a conclusion.

---

## 5. Step 4 — bisect

Use bisect when something broke **and the suspect commit is unknown** — "it worked last week." When you already have a suspect (a deploy, a migration, a config change), skip straight to `git log -p` and `git blame` on the file. Bisect answers "which change introduced this" definitively; it does not answer "why did this change break it."

```console
# a tag or sha where the behaviour was known good, and the current HEAD
$ git bisect start
$ git bisect bad                          # HEAD is bad
$ git bisect good v2.4.0                  # known good
Bisecting: 14 revisions left to test after this (roughly 4 steps)
```

Then let git do the search with an automated oracle. `git bisect run` takes a script and interprets its exit code:

| Exit | Meaning to git |
|---|---|
| 0 | Good |
| 1–124, 126, 127 | Bad |
| 125 | Skip — the build or the test is not runnable at this commit |

```bash
#!/usr/bin/env bash
# scripts/bisect-summary-500.sh — the reproduction, as an oracle
set -u
cd "$(git rev-parse --show-toplevel)"

if ! npm ci --silent >/dev/null 2>&1; then exit 125; fi          # cannot build
if ! npx vitest run tests/regression/summary.spec.ts >/dev/null 2>&1; then exit 1; fi
exit 0
```

```console
$ chmod +x scripts/bisect-summary-500.sh
$ git bisect run scripts/bisect-summary-500.sh
running 'scripts/bisect-summary-500.sh'
...
9c1f0a2 is the first bad commit
commit 9c1f0a2
Author: ...
Date:   Thu Mar 12

    perf(reports): load project names inside getProjectSummary
$ git bisect log                # the record — paste this into the ticket
$ git bisect reset              # ALWAYS. A forgotten bisect leaves HEAD detached
```

Four disciplines:

- **The oracle must be exactly the reproduction.** If it depends on an uncommitted file, a service, or a network call, it will produce a confident wrong answer.
- **`git bisect run` with a flaky reproduction is a coin flip.** If the failure is 1 in 7, run the oracle N times per commit or bisect manually with the count recorded.
- **Never force a bisect through a commit that does not build.** Exit 125 and let git skip it.
- **Reset when finished.** `git bisect reset` restores your branch; forgetting it is the commonest way to discover you committed to a detached HEAD.

`git worktree add ../bisect <sha>` (`skills/git/references/fundamentals.md` §8) lets you inspect a historical commit without disturbing your working tree — the object database and refs are shared, so the bisect sees the same history.

When the commit is already identified, read it rather than the range:

```console
$ git log -p --follow src/reports/summary.ts       # every change to the file
$ git log -S "getProjectSummary" --oneline          # when did this symbol appear
$ git blame -w -C -C -C src/reports/summary.ts      # who wrote this line, moved code followed
```

`git blame` without `-w -C -C -C` lies about refactored code (`skills/git/references/fundamentals.md` §4). `git log -S` (pickaxe) answers "when did this line appear" without reading history, and is the cheapest high-value command in this section.

---

## 6. Step 5 — isolate

Shrink the reproduction until the cause is the only thing left. The test is mechanical: can you delete anything and still see the failure? Keep deleting.

Four axes, binary-searched one at a time (`workflows/debugging.md` §5 develops each):

| Axis | The question | How |
|---|---|---|
| **Input** | Which of these 4,000 records triggers it? | Halve the set repeatedly until one record remains |
| **Layer** | Does it fail below the HTTP handler? | Call the service function directly; drop the router |
| **State** | Does it fail only after some operation ran? | Replay the prior operations, then the failing one |
| **Time** | Does it fail only after N seconds, or after a TTL? | Run it immediately; then run it after the wait |

```console
$ node -e '
const {summarise} = require("./src/reports/summary");
// The failure, with no server, no HTTP, and no router in the picture:
(async () => {
  const rows = await db.projects.findAllFor(1);   // the N+1, isolated
  console.time("summarise");
  await summarise(rows);
  console.timeEnd("summarise");
})();'
summarise: 3842ms
```

The output of isolation is a script or a test you will keep. It is the reproduction you re-run at Step 7, and the skeleton of the regression test.

---

## 7. Step 6 — diagnose, then fix

The cause is now stated as a mechanism, and the fix addresses the mechanism. There are exactly three legitimate fix classes, and choosing between them is a judgement about where the defect lives:

| Class | The defect is here | The fix |
|---|---|---|
| **Correct the logic** | The code does not do what it intends | Change the algorithm, the loop, the conditioning — the N+1 becomes one query |
| **Correct the contract** | Two components disagree about what is promised | Change the schema, the validation, the error shape — at the boundary, once |
| **Correct the caller** | One component is used wrongly by another | Change the call site — the caller passed an unbounded list to a function documented as bounded |

Suppressing the error is none of them. Concretely, these are not fixes:

- Catching the exception and returning `null`.
- Widening a timeout from 5 s to 30 s.
- Adding a retry around an operation that failed for a stated reason.
- `try { … } catch { /* ignore */ }` because the test is red.
- Deleting the input that triggers the failure.

Each of these converts a loud failure into a silent one. If the correct fix is genuinely "change the contract," that is a Level 2 decision at minimum — and if it changes what a user experiences, it is Level 3 and requires the Owner's approval before implementing (`RULEBOOK/CORE.md` §4.2). Present it as a decision with options; do not arrive with it already shipped.

```ts
// Before: one query per project — the cause, not the symptom.
async function getProjectSummary(userId: string) {
  const projects = await db.projects.findAllFor(userId);      // 1 query
  return Promise.all(projects.map(async (p) => ({
    ...p,
    owner: await db.users.findById(p.ownerId),               // N queries
  })));
}

// After: the lookup is batched. Same contract, one query per relation.
async function getProjectSummary(userId: string) {
  const projects = await db.projects.findAllFor(userId);
  const owners = await db.users.findByIds(projects.map((p) => p.ownerId));
  const byId = new Map(owners.map((o) => [o.id, o]));
  return projects.map((p) => ({ ...p, owner: byId.get(p.ownerId) }));
}
```

One more rule, and it covers most real fixes: **the fix must be the smallest change that removes the mechanism.** A refactor smuggled into a bug fix cannot be reviewed, cannot be reverted, and cannot be bisected later. Put the refactor in its own commit (`skills/git/SKILL.md` §2 — one logical change per commit is what keeps `bisect` and `revert` usable).

---

## 8. Step 7 — verify

Two conditions, both required, and in this order:

1. **The reproduction now passes.** Re-run the command you wrote down in Step 1, verbatim, and paste its output. Never claim a fix works without re-running it.
2. **The existing suite is green.** Run it; read the output rather than the exit code. "42 passed, 0 failed" is a result, "all tests pass" is a claim (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2).

If a test was deleted, weakened, skipped, or retried-until-green to get there, the fix is not done. That is the Testing row of `skills/product-engineering/references/engineering-quality-review.md` — *test removal to obtain a green build* versus *fix the actual cause of failure* — and the first is a permanently unchecked regression. A green suite over a weakened contract is a defect with evidence attached.

Then add the **regression test that would have caught this specific bug.** Not a test of the area; a test that fails if the mechanism returns. Name it so a future reader knows what it guards:

```ts
// tests/regression/summary-n-plus-one.test.ts
// Guards against the N+1 that exhausted the connection pool (incident 2026-03-12).
it("issues a constant number of queries regardless of project count", async () => {
  const spy = vi.spyOn(db, "query");
  const before = spy.mock.calls.length;

  const one = await getProjectSummary(userId);
  const queriesForOne = spy.mock.calls.length - before;

  spy.mock.calls.length = 0;
  await getProjectSummary(seedTenProjects(userId));      // the shape that broke
  const queriesForTen = spy.mock.calls.length;

  expect(queriesForTen).toBe(queriesForOne + 1);          // grew by one, not ten
  expect(one).toEqual(expectedSummary);
});
```

Choose the layer by what catches the defect: a unit test catches a wrong lookup; an integration test catches the seam against the real database; the concurrent reproduction belongs in the layer that can express it (`skills/testing/references/integration-testing.md`). Every defect should be caught by the cheapest layer that can catch it (`skills/testing/references/test-strategy.md`).

Finally, run the per-consequence minimum from `RULEBOOK/DELIVERY-STANDARDS.md` §1. A bug in an authorization path is not an "isolated logic change" — it needs the full suite, negative paths, a security review, inspected logs, and a confirmed rollback.

---

## 9. Step 8 — communicate

`RULEBOOK/COMMUNICATION.md` §6: early, plainly, without padding. Say what happened, what the impact is, what the fix is, and what could not be verified. A bug the Owner hears about at delivery is a trust problem; at discovery it is engineering. Report at the moment the fact is real — not after you have tried a fix in the hope it becomes unnecessary.

```markdown
**Found:** `/api/reports/summary` returns 500 roughly 1 in 7 requests under
concurrency, in staging and production. Cause: an N+1 in `getProjectSummary`
(38 queries per request) exhausts the 10-connection pool inside the 5 s acquire
timeout. Deterministic at 16-way concurrency; not reproducible sequentially.

**Impact:** 14% of concurrent summary requests fail since the v2.4.0 deploy on
Thu 12 Mar. No data written, no data lost — the request fails before any write.

**Fix:** batch the owner lookup into one query by id set. Reproduction (400
requests, 16-way) now 400/200. Suite: 212 passed, 0 failed, including the new
`summary-n-plus-one` regression test. Command and output in the handoff.

**Not verified:** the fix has not run against production traffic volume; the
concurrency reproduction was run against staging data shape, not production data
volume.

**Open question:** pool size 10 with a 5 s acquire timeout is a second latent
constraint. Raising it is a separate change, and I have not done it here because
it would mask the next N+1 rather than prevent it. Your call.
```

Two things that sentence about not verifying does. It keeps the delivery honest per `RULEBOOK/DELIVERY-STANDARDS.md` §2.3, and it surfaces a decision the Owner may want to make — which is the point of reporting early.

---

## 10. When a bug is actually a vulnerability

A crash on malformed input, an authorization bypass, data leakage, an injection surface, a secret in a log. These arrive dressed as ordinary bugs and they are not. **Stop the investigation as a bug fix and treat it per `RULEBOOK/SECURITY.md` §15–16.**

The signals, in the order they usually appear:

- The failure is reachable by an unauthenticated or unauthorized request.
- Malformed, oversized, or hostile input produces a crash, a stack trace returned to the client, or a partial write.
- The symptom is "a user can see another user's data."
- A secret, token, or key appears in a log, a response, or an error.
- The "fix" would be to weaken a control, loosen a check, or widen an allowlist.

What changes immediately:

1. **The fix and the disclosure are different decisions.** Fixing the code closes the hole. Deciding when and how it is disclosed, who is told, and whether the credential is rotated belongs to the Owner (`RULEBOOK/CORE.md` §4.2 — security and privacy trade-offs are Level 3). Never publish a write-up of an unpatched hole.
2. **A committed secret is already compromised.** Rotate first, then scrub history — scrubbing alone does not un-leak it (`RULEBOOK/SECURITY.md` §7, `skills/git/references/history-rewriting.md` §5).
3. **The security review is required before delivery** (`RULEBOOK/SECURITY.md` §15): walk §16's checklist, verify each protected operation with an actual unauthorized request, and confirm no secret or internal identifier appears in a response or a log.
4. **Preserve the evidence** before you deploy a fix — the failing request, the log lines, the timeline. After the deploy they may be gone.

```mermaid
flowchart TD
    A["Bug report received"] --> B{"Reproducible?"}
    B -->|"Yes"| C["Record the failing condition,<br/>frequency, environment"]
    B -->|"No"| D["Record that as the finding.<br/>Characterise condition, frequency,<br/>environment, timing"]
    C --> E["Gather evidence, cheapest first:<br/>trace, logs by request ID, test,<br/>commits, config, data"]
    D --> E
    E --> F{"Suspect commit identified?"}
    F -->|"Yes"| G["git log -p, git blame -C -C -C,<br/>git log -S"]
    F -->|"No"| H["git bisect start / bad / good,<br/>or instrument the boundary"]
    G --> I["State one hypothesis with<br/>a confirmation and a falsifier"]
    H --> I
    I --> J{"Confirmed by evidence?"}
    J -->|"No"| K["Discard it. Two dead hypotheses<br/>means report and narrow scope"]
    K --> I
    J -->|"Yes"| L["Isolate to the minimal<br/>reproduction"]
    L --> M{"Is the cause a vulnerability?"}
    M -->|"Yes"| N["Stop. SECURITY §15-16.<br/>Escalate to Owner. Fix and<br/>disclosure are separate decisions"]
    M -->|"No"| O["Fix the cause: logic, contract,<br/>or caller"]
    O --> P["Verify: reproduction passes,<br/>suite green, regression test added"]
    P --> Q["Report impact, fix, and<br/>what was not verified"]
```

*What this shows:* the investigation is a loop around a single testable sentence. Reproduction precedes evidence because evidence about an unobservable failure is anecdote. Cheap evidence precedes expensive evidence because the stack trace is free and the profiler is not, and a profiler read without a hypothesis produces noise. The hypothesis is written with a falsifier before it is checked, so that a coincidence cannot be mistaken for a confirmation. The vulnerability branch is a hard exit rather than a step: it leaves the lifecycle and enters `RULEBOOK/SECURITY.md`, because the repair of a vulnerability and the decision to disclose it are different decisions at different authority levels, and treating the second as a sub-step of the first is how disclosures get made by accident.

---

## 11. The three things never to do

1. **Never claim a fix works without re-running the reproduction.** Run the command you wrote down in Step 1 and paste its output. "It should pass now" is a prediction, and a prediction presented as an observation is the most expensive defect in this rulebook (`RULEBOOK/DELIVERY-STANDARDS.md` §2.3).
2. **Never delete, weaken, skip, or retry-past a test to get green.** The suite is the only independent witness to what your change broke. Removing the witness does not restore the fact (`RULEBOOK/CORE.md` §6, `engineering-quality-review.md` principle 10).
3. **Never fix the symptom and call it done.** A widened timeout, a swallowed exception, or a retry around a stated failure removes the report and leaves the failure. The next engineer inherits a system that fails silently with no log line to find it by.

---

## 12. Worked example

**Symptom (as reported).** "GET /api/reports/summary returns 500 sometimes. Started Thursday."

**Step 1 — reproduce.** Sequentially: 12/12 requests return 200. Under load: `hey -n 400 -c 16` gives 342×200 and 58×500, so it is intermittent and conditioned on concurrency, not on the request. Recorded as the reproduction. Frequency: ~1 in 7 under 16-way concurrency; not observed at concurrency 1. Environment: staging and production; not reproduced locally.

**Step 2 — evidence (cheapest first).** The error, verbatim, innermost frame: `PoolTimeoutException: Timed out waiting for connection from pool (5000ms)`. That names the frame that *threw*. Logs for one failing request ID show 38 queries against `orders` and `users` for a single request — that names the frame that is *culpable*. `git log --oneline -20` and the deploy log: v2.4.0 deployed Thursday, touching `src/reports/`. No config or environment change in the diff. No suspect commit inside v2.4.0 — it is large, so the honest move is to read the diff for the file.

**Step 3 — hypothesis.** "Each summary request issues one query per project (N+1 in `getProjectSummary`), so the pool's 10 connections are held across 38 sequential round-trips and concurrent requests exhaust it within the 5 s acquire timeout. Confirms it: query count per request drops to a constant and the 16-way run goes 400/200. Falsifies it: the query count is already constant, or concurrency 1 fails after the fix." Predicted observation, stated before checking: exactly 38 `SELECT` lines per failing request ID.

**Step 4 — bisect.** Not the right tool here — the suspect release is known and its diff is small. Instead: `git log -p --follow src/reports/summary.ts` and `git blame -w -C -C -C src/reports/summary.ts` locate `owner: await db.users.findById(p.ownerId)` inside a `map` introduced in v2.4.0. (For the general case where no suspect release exists, the `git bisect start` / `bad` / `good` / `run` sequence in §5 is the procedure, with the reproduction above as the oracle and `git bisect reset` at the end.)

**Step 5 — isolate.** The N+1 extracted into a script with no server: 10 projects, 38 queries, 4.1 s. Concurrency removed, HTTP removed, router removed. The cause is the only thing left in the reproduction.

**Step 6 — diagnose and fix.** Correct the logic: batch the owner lookup into a single query by id set (§7). Not correct the contract (the response shape is unchanged), and not correct the caller (the caller's usage is correct). The symptom-fixes — pool timeout 5 s → 30 s, pool size 10 → 50, a retry on the acquire — are rejected explicitly and recorded as rejected, because the next N+1 would reintroduce the same failure with a longer fuse.

**Step 7 — verify.** The reproduction re-run verbatim: `hey -n 400 -c 16` → 400 responses, 200 status, 0 errors. Existing suite: `npx vitest run` → 212 passed, 0 failed. Regression test added per §8, asserting the query count is constant as the project count grows. Type-check and lint clean. Full commands and output in the handoff.

**Step 8 — communicate.** Reported on discovery — the day the report arrived, before the fix — with the structure of §9, including the two things that were not verified (production data volume, and production traffic volume) and the open question about pool sizing.

---

## 13. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/CORE.md` §3.2 | A bug report enters at Stage 2; it does not authorise running the full lifecycle |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §12.2, §13 | The 2 → 6 → 7 path, and the table entry for this workflow |
| `RULEBOOK/PROBLEM-SOLVING.md` §2, §4, §5 | The investigation process, the source hierarchy, and the fact/assumption discipline |
| `workflows/debugging.md` | Deep Stage 2 — the techniques used at every step above when the cause resists |
| `RULEBOOK/SECURITY.md` §15–16 | The exit this workflow takes when the bug is a vulnerability |
| `RULEBOOK/COMMUNICATION.md` §6 | How the finding is reported |
| `RULEBOOK/DELIVERY-STANDARDS.md` §1–2 | The verification bar and the evidence rules |
| `skills/git/references/fundamentals.md`, `history-rewriting.md` | `bisect`, `blame`, `log -S`, `reflog`, worktrees |
| `skills/testing/references/test-strategy.md`, `integration-testing.md`, `e2e-testing.md` | Which layer the regression test belongs in |
| `skills/product-engineering/references/engineering-quality-review.md` | The Testing row: fix the cause, never remove the check |