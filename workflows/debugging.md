# Debugging

**Lifecycle stages:** Deep Stage 2 (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §13). This document is the depth mechanism for research and investigation; it ends by handing a located cause back to `workflows/bug-investigation.md` §6, where the fix is made and verified.

**When to run:** The cause is not yet known and finding it *is* the work. A symptom exists, a reproduction may exist, and the gap between them is the whole assignment.

**Entry conditions:** A symptom that can be stated, and at least one of: a reproduction, a stack trace, a log line, or a commit range. If none of these exists, the first task is to obtain one — cheap evidence first (`workflows/bug-investigation.md` §3), not a debugger.

**Completion criteria:** The cause is stated as a mechanism that the evidence supports — or is honestly stated as unknown, with the list of what was ruled out and the mitigation shipped. The instrumentation is removed or promoted. The record of what was tried, what changed, and what was observed is written down.

---

## 1. The method

Debugging is the controlled search for a cause. Its output is a sentence, not a patch. Everything below exists to make that sentence true rather than plausible.

### 1.1 Which workflow fits which situation

They overlap at Stage 2 and the framing decides what "finished" means:

| Situation | Use | Because |
|---|---|---|
| A symptom is reported, and it must be fixed and shipped | `workflows/bug-investigation.md` | The spine: reproduce, evidence, hypothesis, isolate, fix, verify, report |
| The cause is unknown and locating it is the whole task | This document | The techniques below are what you do at bug-investigation §2–5 when the cause resists |
| Both, in sequence | This document, then `bug-investigation.md` §6 | `RULEBOOK/PROBLEM-SOLVING.md` §8: investigation drives both framings |

Practical rule: **start in `bug-investigation.md`; come here the moment you are inside its Step 2–5 and the cause is no closer.** Leave the moment you have a confirmed cause, and go back to its Step 6 to fix, Step 7 to verify, Step 8 to report. Do not fix a bug inside a debugging session — a fix made before the cause is known cannot be verified against a mechanism, only against a symptom.

### 1.2 The order of operations, and why it is not negotiable

```mermaid
flowchart TD
    A["Symptom observed, cause unknown"] --> B{"Reproducible?"}
    B -->|"Always"| C["Deterministic: read the trace,<br/>then step in the debugger"]
    B -->|"Sometimes"| D["Characterise the condition:<br/>load, timing, data, environment"]
    C --> E{"Have you found the frame<br/>that assumed something false?"}
    D --> E
    E -->|"Yes"| F["Change one thing. Re-run.<br/>Did the predicted observation hold?"]
    E -->|"No"| G{"Which dimension varies?"}
    F --> H{"Cause found?"}
    G -->|"Input"| I["Bisect the input:<br/>which record triggers it"]
    G -->|"Layer"| J["Bisect the layer:<br/>does it fail below the handler"]
    G -->|"State"| K["Bisect the state:<br/>does it need the prior operation"]
    G -->|"Time"| L["Bisect time:<br/>does it need N seconds,<br/>an expiry, a TTL"]
    I --> H
    J --> H
    K --> H
    L --> H
    H -->|"Yes"| M["Write the cause down.<br/>Remove or promote<br/>the instrumentation"]
    H -->|"No, bounded search exhausted"| N["State 'not diagnosed', list what<br/>was ruled out, ship a mitigation"]
```

*What this shows:* the loop is entered on a symptom and exits on a sentence. The first branch separates deterministic from intermittent failures, and that is the highest-leverage distinction available: a deterministic failure can be bisected, stepped through, and re-run at will, while an intermittent one must first be characterised into a condition you can set up deliberately. The middle band — input, layer, state, time — is where most real causes live, and each is a different kind of bisection, not a different amount of effort. The two exits are equal in legitimacy: a cause and an honest "not diagnosed" are both results. The illegitimate exit is a guess that gets implemented.

---

## 2. Read the error properly

A stack trace is the cheapest and most-misread piece of evidence in existence. Read it deliberately.

### 2.1 Bottom-up versus top-down, and when each applies

- **Read top-down to find where it failed.** The top frame is the innermost operation — the throw site. This is what you want when the error names the operation itself: `TypeError: Cannot read properties of undefined (reading 'map')` on the top frame is a direct statement about a missing value at a known line.
- **Read bottom-up to find how you got there.** The bottom frames are the entry point, the request path, the task that started this. This is what you want when you do not recognise the operation at all — the bottom tells you which caller, which route, which job, which version of the code is running.
- **Then read the middle for the assumption that broke.** In an application with library frames at the top and framework frames at the bottom, the frames that matter are the first ones that are yours.

| Question | Direction | Reason |
|---|---|---|
| "What failed?" | Top-down | The innermost frame names the operation |
| "Who called this?" | Bottom-up | The outermost frame names the entry point |
| "What is the defect?" | Neither — the first frame of yours | The throw site reports; your code decides |

### 2.2 The frame that threw is rarely the frame that is culpable

The distinction that separates accurate diagnoses from plausible ones:

- **The frame that threw** executed an operation that failed, correctly, on a bad input.
- **The frame that is culpable** assumed something false and passed that bad input on.

The culpable frame is usually a few frames below the throw, and the tell is a value it received rather than produced. In the trace below, the throw is inside `Array.prototype.map` — the standard library, which is never the defect. The defect is `renderRow` receiving `undefined` because the caller read a field the payload does not have.

```
TypeError: Cannot read properties of undefined (reading 'name')
    at Row (src/components/Row.tsx:14:31)            <- threw; reads row.name
    at renderRow (src/components/Table.tsx:22:18)    <- passed row through
    at Table (src/components/Table.tsx:9:30)
    at Dashboard (src/routes/Dashboard.tsx:31:7)
    at process.processTicksAndRejections (node:internal/process/task_queues:105:5)
```

Read it bottom-up: the route is `Dashboard`, the component is `Table`. Read it top-down: the throw is in `Row`. The culpable frame is `renderRow`, which forwarded an item it never checked. The fix is at that frame — validating or guarding the shape — not in `Row`, and not at the route.

### 2.3 The "first exception wins" trap

When an error is caught, logged or wrapped, and rethrown, the trace shows two stories and only one of them is the origin. The rethrow site looks like the cause because it is the most recent thing that happened.

```ts
try {
  await chargeCard(order);                       // the origin: declined
} catch (err) {
  throw new Error("order settlement failed");    // the rethrow: hides it
}
```

The printed trace points at settlement. The origin is a declined card. Two rules:

- **Preserve the cause.** `new Error("order settlement failed", { cause: err })` keeps the chain (`skills/typescript-engineering/references/error-handling.md` §146 — inspect cause chains for root cause when debugging). A rethrow that drops `cause` destroys the entire debugging surface.
- **Search for the rethrow when the trace makes no sense.** If the innermost frame is a constructor or a generic `Error` with a hand-written message, grep for that message and find where it is thrown from.

For aggregate failures, `AggregateError` (ES2021) carries an `errors` array — `err.errors` — and `Promise.any` rejects with the first one of those. Walk both.

### 2.4 Async stack traces are incomplete, and `Error.cause` is how you follow them

Async stack traces contain only the frames of the current microtask chain. The frame that *scheduled* the failing callback is usually absent, and the longer the async distance between cause and symptom, the less the trace says.

```ts
Error.stackTraceLimit = 100;                    // default 10 truncates async frames
```

Three things to check when a trace stops at a task boundary: what scheduled the operation (a timer, a queue consumer, a `Promise.all`, a `setTimeout`), whether it was awaited at all (an un-awaited rejection is swallowed until something inspects it — `skills/python-engineering/references/async-programming.md` §35 states the same for Python tasks), and whether the boundary has a correlation ID you can grep (`skills/devops-infrastructure/references/logging.md` §3 — a log line without the request's correlation ID is an orphan).

```ts
const cause = err;
const seen = new Set();
for (let c = cause; c && !seen.has(c); c = c.cause) {   // follow the chain
  seen.add(c);
  console.error(c.stack);
}
```

---

## 3. Instrumentation before guessing

A debugger answers a question you already know how to ask. Logging answers a question you have not thought of yet, in the code path that is actually running. Reach for the log line before the breakpoint whenever the cause is at runtime and not visible statically — which is most of the time.

### 3.1 Log at the boundary, not in the middle

Add the line where data enters and leaves the suspect unit, not inside its loop. A boundary log states what went in and what came out; a middle log states where you happened to be looking.

```ts
// Boundary: what went in, what came out, how long it took, under which request.
async function summarise(rows: ProjectRow[], ctx: Ctx): Promise<Summary> {
  const log = ctx.logger;                       // carries request_id, route
  log.debug({ event: "summarise.enter", rows: rows.length, t: Date.now() });
  const summary = summariseInner(rows);
  log.debug({
    event: "summarise.exit",
    rows: rows.length,
    owners_found: summary.owners.length,
    duration_ms: Date.now() - t,
    owner_ids_missing: summary.missing,          // the field you suspect
  });
  return summary;
}
```

Read that pair with a correlation ID and you know whether the input was wrong, the output was wrong, or the timing was wrong — three different investigations, separated by one grep. Logging in the middle of the loop tells you only that the loop ran.

Three rules:

- **Never log a secret, a token, or personal data** (`RULEBOOK/SECURITY.md` §7, §11). Strip newlines from untrusted values before logging them.
- **One correlation ID, attached everywhere.** Generate it once at the boundary, propagate it, and attach it to every line, metric, and span.
- **Structured, one event per line.** An unstructured line cannot be queried across the occurrence pattern, and the occurrence pattern is the diagnosis (`skills/devops-infrastructure/references/logging.md` §1).

### 3.2 Remove it, or promote it

Instrumentation is a loan, not an addition. At the end of the investigation, each line you added is either deleted or promoted:

| Keep it? | When | How |
|---|---|---|
| Delete | It recorded a value you already know statically, or an intermediate you only needed once | Remove it in the same change as the fix, before the diff is reviewed |
| Promote | It records a boundary I/O or a failure mode worth alerting on | Make it structured, give it a real level, and keep the event name stable (`logging.md` §2) |
| Delete the level | `console.log`, `print`, `System.out.println` with no level, no ID, and no removal plan | These are never promoted and rarely remembered |

A `console.log` left in a shipped path is a defect in the diff, not a debugging artifact.

---

## 4. The debugger

The debugger earns its place at one specific moment: you can reproduce the failure, you have a hypothesis, and you need to see a value at a point in time. It is not a substitute for reproduction, and attaching one to a live process is a Level 3-shaped action when that process serves users — `skills/devops-infrastructure/references/deployment.md` §223 is explicit: never debug in production while users are affected; roll back first, then investigate, because a rollback preserves the evidence and debugging does not.

### 4.1 What each tool is for

| Tool | Use |
|---|---|
| Line breakpoint | Stop at a line you already suspect |
| Conditional breakpoint | Stop only when the state matches the failure — the highest-value feature in any debugger |
| Exception breakpoint | Stop where the error is constructed, not where it is caught |
| Step over | One source line, staying in the current frame |
| Step into | Into the called function, when the defect may be inside it |
| Step out | Finish the current frame, back to the caller |
| Watch expression | Re-evaluate an expression at every stop — `orders.length`, `row.ownerId === undefined` |
| Call-stack inspection | Read up the frames for the assumption that broke (`§2.2`) |

The conditional breakpoint deserves the emphasis. A loop that fails on one iteration in forty thousand is untraceable with a line breakpoint and trivial with a condition:

```
# Node, Chrome DevTools, chrome://inspect — or VS Code's attach configuration
break src/reports/summary.ts:42 if projects.length > 3 && row.ownerId === undefined
```

### 4.2 Node — `--inspect` and Chrome DevTools

```console
$ node --inspect-brk=127.0.0.1:9229 server.js        # break before the first line
Debugger listening on ws://127.0.0.1:9229/…
```

Then open `chrome://inspect` in Chrome, or attach from VS Code with a `launch.json` of `"request": "attach"` and `"port": 9229`. Breakpoints, conditional breakpoints, exception pausing, and watch expressions are all in the Sources panel; the "Pause on caught exceptions" checkbox is the feature that finds rethrows (`§2.3`).

Further invocations, all real flags:

```console
$ node --inspect server.js                # inspect without breaking
$ node --inspect-wait server.js           # wait for a debugger before executing user code
$ NODE_OPTIONS='--inspect-brk' npx vitest run      # break inside the test runner
$ kill -USR1 <pid>                        # start the inspector in an already-running process
```

`--inspect=0.0.0.0:9229` binds every interface. Use `127.0.0.1` unless you are on a network you control, and never expose the inspector port on a public surface (`RULEBOOK/SECURITY.md` §14 — no debug surface exposed).

Two non-debugger tools that answer questions the debugger cannot: `console.trace()` prints a trace without stopping, which is what you want in an async path where a breakpoint would land thousands of times; and `Error.stackTraceLimit = 100` (`§2.4`), without which async frames are truncated at ten.

### 4.3 Python — `pdb` and `breakpoint()`

```console
$ python -m pdb app.py                     # run under the debugger
$ PYTHONBREAKPOINT=ipdb.set_trace python app.py    # make breakpoint() use ipdb
```

Inside `pdb`:

```
(Pdb) break app.py:42, projects.length > 3     # conditional breakpoint
(Pdb) break app.py:42, len(rows) > 10          # condition is any expression
(Pdb) commands 1                               # run commands automatically at a stop
(Pdb) pp row                                   # pretty-print the suspect object
(Pdb) where                                    # the stack, bottom-up
(Pdb) list                                     # source around the current line
(Pdb) next                                     # step over
(Pdb) step                                     # step into
(Pdb) return                                   # run to the end of this frame
(Pdb) continue
```

`breakpoint()` (3.7+) inserts the stop without importing the debugger, and `PYTHONBREAKPOINT=0` disables every one of them in a run — which is how you keep a `breakpoint()` out of a production path by accident.

For test failures, `pytest --pdb` drops into the debugger at the first failure and `pytest -x --pdb --lf` reruns only the last failure (`skills/testing/`). `python -X dev` turns on development mode, which surfaces the `ResourceWarning`s and `DeprecationWarning`s that ordinary runs hide, and `PYTHONASYNCIODEBUG=1` makes asyncio report callbacks that run too long and coroutines that were never awaited — the two commonest causes of "it works locally."

### 4.4 Rust — `rust-lldb` and `rust-gdb`

```console
$ rust-lldb -- ./target/debug/app           # or: rust-gdb -- ./target/debug/app
(lldb) break main.rs:42
(lldb) run
(lldb) bt                                    # backtrace
(lldb) frame select 3                        # inspect the frame you suspect
(lldb) print result                          # with debug symbols built (-g, debug profile)
(lldb) next / step / continue
(lldb) thread apply all bt                   # deadlocks: every thread's stack at once
```

Debug builds carry the symbols and none of the optimisations that reorder your code and make stepping appear to lie. `thread apply all bt` is the single most useful command for a hang: a deadlock shows as two threads stopped on the same lock acquisition, and a busy-loop shows as a thread that never leaves a small set of frames.

---

## 5. Bisecting the cause, not the commit

`git bisect` bisects commits. Most causes are not commits — they are records, layers, states, and durations. Bisect each the same way: halve the search space, and make each step answer a yes/no question.

| Dimension | The question | The method |
|---|---|---|
| **Input** | Which of these 10,000 records triggers it? | Halve the set until one record remains; then halve its fields |
| **Layer** | Does it fail below the HTTP handler? | Call the service function directly, then the repository, then the query |
| **State** | Does it fail only after some operation ran? | Run the operations in sequence; run only the last one; compare |
| **Time** | Does it fail only after N seconds, or after an expiry? | Run immediately, then run after the wait; then shorten the wait |

```console
# By layer: no server, no router, no HTTP in the picture.
$ node -e 'require("./src/reports/summary").summarise(seed(3)).then(console.log)'
# still fails -> the defect is below the handler

$ psql "$DATABASE_URL" -c "SELECT p.id, p.owner_id, o.name FROM projects p LEFT JOIN users o ON o.id = p.owner_id WHERE p.user_id = 1;"
# 3 rows, 2 with a null name -> the defect is the data, not the code
```

```console
# By time: does it need elapsed time, or only an expiry?
$ node -e 'setTimeout(() => process.exit(runOnce()), 0)'        # immediate
$ node -e 'setTimeout(() => process.exit(runOnce()), 31_000)'   # after the suspect window
```

Record every experiment before running it: what you changed, what you expected, what happened. An experiment whose outcome was not recorded has to be re-run, and an experiment whose prediction was not recorded cannot distinguish a cause from a coincidence.

---

## 6. Concurrency and timing bugs

These are the hardest defects in the discipline, for a structural reason: the failing condition is an interleaving, and every observation you make changes the interleaving.

### 6.1 Heisenbugs

A heisenbug is a defect that disappears when observed. The mechanism is almost always a delay: adding a log line, a breakpoint, or running under a debugger inserts enough time to change the scheduling, and the race no longer triggers.

Consequences you design around:

- **Do not conclude "the log line fixed it."** The log line changed the timing; the defect is unchanged and still in production.
- **Do not remove the instrumentation and declare victory.** Reproduce with the instrumentation at a level of detail that only records, and only then remove it.
- **Reproduce under load instead.** Timing bugs need concurrency or volume to be real:

```console
$ hey -n 2000 -c 32 http://localhost:3000/api/orders      # 2000 requests, 32 at a time
$ k6 run --vus 32 --duration 60s load/checkout.js
```

If you cannot reproduce under load in your environment, that is a finding, not an excuse. Say so, ship a guarded mitigation, and record the gap in the handoff (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2).

### 6.2 Data races and deadlocks

- **Data race:** two writers, no ordering. Rust's ownership rules make the classic version a compile error; shared mutable state across `unsafe`, `static mut`, or a lock-guarded `Cell` is where it survives. `RUSTFLAGS="-Z sanitizer=thread" cargo +nightly run` (nightly required) instruments the accesses and reports the race with both stacks. In other languages, the equivalent is a deterministic scheduler or a load test with an invariant check — a total that must equal the sum of the parts, asserted at the end.
- **Deadlock:** two threads, two locks, opposite order. Diagnose by capture, not by reading code: while the process is hung, dump every stack (`thread apply all bt` in `rust-lldb` §4.4, `jstack <pid>` for the JVM, `py-spy dump --pid <pid>` for Python). Two threads stopped on the same lock acquisition in opposite orders is the whole diagnosis.
- **Async equivalent:** an un-awaited task, a `Promise` never resolved, a lock held across an `await` that re-enters the locked section. `PYTHONASYNCIODEBUG=1` and `tokio-console` (`skills/rust-engineering/references/async-programming.md` §169) report both.

### 6.3 "Works locally, fails in CI"

Treat this as an environment bug until proven otherwise, not as a mystery (§8). The specific concurrency case is real: CI runs tests in parallel with shared state, or a suite that depends on execution order passes when run in the order you happened to run it and fails in the order the runner chose. Check `pytest -p no:randomly`, test isolation, and the fixture namespacing before anything else (`skills/testing/references/e2e-testing.md` — shared state with another test is the second most frequent cause of flakiness after the arbitrary wait, and its symptom is exactly "passes locally, fails in CI").

And the rule that closes the section: **a flaky test is a defect report about a race** (`skills/testing/references/test-strategy.md` — "if a flake is a real race in the product, it is a product bug"). Never silence one without understanding what it was racing with. A retry that turns the suite green is a retry that turned the race invisible.

---

## 7. State and data bugs

Check the data before doubting the code. The most expensive debugging sessions in this discipline are spent reading correct code that was handed wrong input.

| Class | What it looks like | How to check it |
|---|---|---|
| **Bad data** | The failure happens on exactly the rows that violate the invariant the code assumes | `SELECT count(*) FROM t WHERE col IS NULL` — check the assumption, not the branch |
| **A migration that half-ran** | A column exists with the new type and old values; a table exists but the index does not | The migration log; `\d t` in psql; the row counts before and after |
| **A stale cache** | The first read after the write is correct; subsequent reads return the previous value | Read the value directly from the store, then through the cache; compare |
| **An event processed twice** | A duplicate write, a notification sent twice, a balance moved twice | The consumer log grouped by event ID; a count per ID greater than one |
| **Out-of-order events** | The state is correct but the order is wrong, and the code depends on order | The event sequence by ID and by timestamp; the partition key that broke ordering |

The commands are boring, and that is the point. They are cheap, they are definitive, and they are skipped in favour of reading code approximately 30 seconds before the person remembers them.

```console
$ psql "$DATABASE_URL" -c "SELECT count(*) FROM orders WHERE owner_id IS NULL"
 count
──────
    87
```

```console
$ redis-cli --scan --pattern 'summary:*' | head -5
$ redis-cli TTL summary:1                          # the stale entry's remaining life
$ redis-cli DEL summary:1                          # does the failure survive the delete?
```

An idempotency check on the consumer settles "processed twice" in one query. A `TTL` of `-1` on a cache key you thought was expiring settles half the "worked yesterday" reports you will ever receive.

---

## 8. Environment bugs

The "works on my machine" class, which is always a real difference and never a mystery once you enumerate it. Diff the environments rather than reasoning about them:

```console
$ diff <(node -e 'console.log(process.version)') <(ssh ci 'node -e "console.log(process.version)"')
$ diff <(printenv | sort) <(ssh ci 'printenv | sort')
$ diff <(python -VV) <(ssh ci 'python -VV')
$ diff <(npm ls --depth=0) <(ssh ci 'npm ls --depth=0')    # or: git diff main -- package-lock.json
$ diff <(docker compose config) <(ssh ci 'cd /srv/app && docker compose config')
```

The usual suspects, each a real difference that has cost someone a day:

| Difference | Symptom | Check |
|---|---|---|
| Runtime version drift | A syntax error, a missing builtin, a different default | `node -e 'console.log(process.version)'`, `python -VV` |
| Lockfile drift | A dependency behaves differently, a transitive version moved | `git diff main -- package-lock.json`; CI uses the lockfile, you use the local cache |
| A missing env var | A feature silently disabled, or the app crashes at boot | `printenv \| sort`, and confirm the app fails *closed* on a missing secret (`RULEBOOK/SECURITY.md` §7) |
| A different default | A timeout, a buffer size, a `max_connections`, a retry count | The default at the installed version — not the default you remember |
| Timezone | A date boundary moves; a cron fires at the wrong hour | `TZ=UTC node -e 'console.log(new Date().toISOString())'` versus local |
| Locale and collation | Sorting differs; a decimal separator changes; `LC_ALL` | `locale`, and the database's `LC_COLLATE` |
| File-system case difference | `Config.ts` and `config.ts` both exist; one fails on Linux | `ls -l`, and `git ls-files \| sort -f \| uniq -di` |
| A port conflict | "Address already in use," or the request reaching the wrong service | `ss -ltnp` / `netstat -ano \| findstr :3000` |
| Case-insensitive `core.ignorecase` | A rename looks like a no-op on macOS, a delete on Linux | `git config core.ignorecase`; a case-only rename must be staged deliberately |

Two rules. **Same command locally and in CI** — a suite that only runs one way is not gating anything (`skills/testing/references/e2e-testing.md`). And **read the actual version in use**, not the version you last used (`RULEBOOK/PROBLEM-SOLVING.md` §3 — version matters, docs lie and drift, and the running code is the truth).

---

## 9. The discipline that matters most

Three rules, and they are the difference between a debugger and a witch doctor.

### 9.1 Change one thing at a time

One variable per experiment, and re-run the reproduction after each. Two changes at once cannot be attributed: if the failure disappears, you do not know which change removed it, and if it persists, you do not know whether one change would have. A change that works for an unknown reason is not a fix — it is a coincidence you have not scheduled a recurrence for.

### 9.2 Record the experiments

Keep a running log for anything longer than an afternoon: what you changed, what you expected, what happened, and what you concluded. Three reasons, and the third is the one people forget:

1. You will otherwise repeat an experiment you ran two hours ago.
2. A reviewer or the Owner can follow your reasoning without re-running it.
3. When you find the cause, the log is the evidence that the cause is real — the alternatives you ruled out are what make the survivor credible.

### 9.3 Record the cause — including "we never found the root cause"

"We never found the root cause" is a legitimate and honest outcome, and it must be *stated*, not papered over. What it owes the record:

- **What was ruled out**, each with the experiment that ruled it out.
- **What remains possible**, ranked, with what would distinguish them.
- **What was shipped** as mitigation, and what failure it does *not* cover.
- **What would move it forward** — the instrumentation, the access, the data, the reproduction you need.

What it never owes: a plausible-sounding mechanism you did not verify. `RULEBOOK/PROBLEM-SOLVING.md` §5 is unambiguous — speculation is a guess dressed as knowledge, and it is never acceptable. An unknown that is labelled unknown can be picked up next week; an unknown dressed as a cause will be deleted by a future engineer who believes it.

---

## 10. Worked example A — a deterministic bug traced to a cause

**Symptom.** "The invoice total is wrong by one cent on some invoices." Reproducible, deterministic, and rare: 3 of 4,000 invoices in staging.

**Step: read the error properly.** There is no exception. The wrongness is in the output, so the first evidence is the diff between expected and actual, on one record:

```console
$ python -m pytest tests/test_invoices.py -k "total" -q
.  [100%]
$ python -m pdb -c "continue" scripts/check_totals.py   # breakpoints added below
```

**Step: bisect the input.** 4,000 records halved repeatedly until 3 remain, then 1. The three have one property in common: line-item amounts whose first two decimals are not exactly representable in binary floating point — `19.99`, `0.145`, `100.10`.

**Step: bisect the layer.** The handler is skipped; the domain function is called directly and the arithmetic is reproduced with no I/O:

```console
$ python -c "
from decimal import Decimal
from app.invoices import line_total
print(round(19.99 * 0.07, 2), round(19.99 * 0.07 + 0.001, 2))
print(Decimal('19.99') * Decimal('0.07'))
"
1.4 1.4
1.39930000
```

Two different requests, one output: the rounding is not the arithmetic you think it is. The first line loses the representation before it rounds.

**Step: state the mechanism, and change one thing.** Cause: `line_total` rounds each line to two decimals with `round()`, in binary floating point, and the rounded line amounts are summed in the same float. The document total accumulates a representation error of a few ten-thousandths, and a final `round(total, 2)` at the wrong boundary pushes three invoices across a cent. Confirmed by the isolated arithmetic above; falsified if computing in `Decimal` end-to-end leaves those totals unchanged.

```python
# Before: binary float, rounded per line, summed in the same representation.
def line_total(qty, unit_price, vat_rate):
    return round(qty * unit_price, 2) + round(qty * unit_price * vat_rate, 2)

# After: exact decimal arithmetic everywhere, one round at the boundary.
def line_total(qty: Decimal, unit_price: Decimal, vat_rate: Decimal) -> Decimal:
    gross = qty * unit_price
    return (gross + gross * vat_rate).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
```

**Step: verify.** The three staging invoices recompute to the expected total. `pytest -q` → 341 passed, 0 failed, including the new `test_line_total_matches_decimal_reference` which asserts, for the parameterised set of the three triggering amounts, that the function's output equals the `Decimal` reference computed independently. Not verified: the backfill of historical invoices — that is a data migration with a rollback requirement, and it is a separate, Level 3 decision presented to the Owner rather than folded into this fix.

---

## 11. Worked example B — not fully diagnosed, and stated as such

**Symptom.** An order consumer duplicates a fulfilment webhook roughly once per 4,000 messages. Reproducible at scale: 4,000 seeded messages, one run, one duplicate. Not reproducible at low volume.

**Bisecting the cause.** Input: not input-conditioned — the failing record is unremarkable, and replaying it alone does not duplicate. Layer: not the handler — the deduplication check passes correctly when the path is called directly. State: it does need a prior event, but any event, not a specific one. Time: it needs throughput. That leaves a delivery-ordering or at-least-once-delivery hypothesis at the queue boundary.

**What was ruled out, each with the experiment that ruled it out:**

- Not the handler — the direct call reproduces the check passing.
- Not the specific record — replay of that record alone does not duplicate.
- Not a deploy regression — `git bisect run` over the release range lands on no first-bad commit; the consumer's deduplication code is unchanged across it.
- Not a shared-state test artifact — the failure persists with the suite serialised and fixtures namespaced per run.

**What remains possible.** At-least-once redelivery by the broker under a reconnect, with an idempotency key that is computed per-message rather than per-logical-order, so the duplicate is not recognised. Plausible, and **not confirmed**: the broker's redelivery log is not retained for long enough to correlate a duplicate with a redelivery event.

**What was shipped.** A guard, not a fix: the idempotency key is computed from the logical order identity rather than the message identity, so a redelivery is now recognised and dropped. This removes the observed symptom whether or not the broker is redelivering. It is explicitly recorded as a mitigation, and the note says what it does not cover — if the duplicate originates upstream of the key computation, the guard does not see it.

**What would move it forward.** A retained broker delivery log (or a trace with the message ID preserved), so a duplicate can be correlated with a delivery event. That is an access request, and it is raised as an open question rather than resolved by speculation.

**How it is handed off** (`RULEBOOK/DELIVERY-STANDARDS.md` §11):

```markdown
## Not verified
- Root cause of the duplicate fulfilment webhook: **not diagnosed.** Ruled out:
  the handler (direct call reproduces the check passing), the specific record
  (replay does not duplicate), a deploy regression (`git bisect run` over the
  release range found no first-bad commit), and a shared-state test artifact.
- Remaining possibility: at-least-once redelivery with a per-message idempotency
  key. Not confirmed — the broker's delivery log does not retain far enough back
  to correlate. Recorded as an assumption in need of data, not as the cause.
- Mitigation shipped: idempotency key computed from logical order identity. Does
  not cover a duplicate originating upstream of that computation.
- Needs from you: broker delivery log retention, or a trace with message ID
  preserved, to correlate a duplicate with a delivery event.
```

That is a complete Stage 2 output. It is more useful than a fabricated cause would be, because it is actionable: the open question names the access needed, and the mitigation is honest about its boundary.

---

## 12. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §13 | This workflow is deep Stage 2 |
| `workflows/bug-investigation.md` | The spine this deepens; re-enter it at §6 once the cause is located |
| `RULEBOOK/PROBLEM-SOLVING.md` | The investigation method, the source hierarchy, and facts versus assumptions |
| `RULEBOOK/COMMUNICATION.md` §6 | How a finding — including a non-finding — is reported |
| `RULEBOOK/SECURITY.md` §7, §11, §15 | When the defect is a disclosure; what may be logged; when a review is required |
| `RULEBOOK/DELIVERY-STANDARDS.md` §2, §11 | The evidence rules; the "not verified" section |
| `skills/devops-infrastructure/references/logging.md` | Structured logging, levels, correlation IDs — the promotion target for instrumentation |
| `skills/devops-infrastructure/references/deployment.md` §223 | Roll back before debugging production |
| `skills/typescript-engineering/references/error-handling.md`, `skills/javascript-engineering/references/error-handling.md` | `Error.cause`, cause chains, and the async error path |
| `skills/testing/references/test-strategy.md`, `e2e-testing.md` | Flakes as defect reports; the causes of "fails in CI" |
| `skills/git/references/fundamentals.md`, `history-rewriting.md` | `bisect`, `blame`, `log -S`, and the reflog when a rewrite goes wrong |