# Production Readiness

**Lifecycle stages:** 7, 8, 10 in depth. The exit gate before a release.
**When to run:** Before any release that reaches a real environment or real users. Scale the depth to the consequence level (`RULEBOOK/DELIVERY-STANDARDS.md` §1); never scale it to zero. A copy change needs a build and a look — it does not need this document. A new endpoint, a migration, a new dependency, or anything unauthenticated-reachable does.
**Entry conditions:** Stage 7 verification is complete and Stage 8 self-review is done. The change is on a branch, green, and describable in one sentence. A release gate run on unverified code produces a "no" that costs a day to discover.
**Completion criteria:** Every item in §13's table has either the evidence it names or an explicit, reasoned "not applicable." The go/no-go decision is recorded, with what is knowingly shipping incomplete stated rather than discovered later.

---

## 1. The gate is questions with evidence

> **A checklist gets ticked. A gate gets answered.**

The distinction is the whole document. A ticked checkbox records that someone looked; an answered question records what they found. `RULEBOOK/DELIVERY-STANDARDS.md` §1 defines the standard this gate enforces: implemented, verified, and delivered with evidence sufficient that the Owner can judge the work without interviewing you.

So each item below is written as a question, and each question names the evidence that satisfies it. Three outcomes are legitimate for any item:

| Outcome | What it means |
|---|---|
| **Evidence attached** | The question was answered by running the thing, and the output is in the handoff |
| **Not applicable, with the reason** | The question does not apply to this change, and why is stated in one clause |
| **Not answered** | The evidence is missing. This is a gap, and a gap is a "no" until it is closed or explicitly accepted by the Owner |

The third row is the one that matters. A gate that silently converts "we did not check" into "not applicable" is worse than no gate, because it produces the appearance of a decision. `skills/product-engineering/references/shipping-standards.md` §6 states the rule: items that do not apply are marked "n/a" with the reason; they are never silently skipped.

---

## 2. The gate

```mermaid
flowchart TD
    A["Stage 7 verification complete<br/>Stage 8 self-review done"] --> B{"SECURITY §15 trigger present?"}
    B -->|"yes"| C["Security review walked<br/>+ unauthorized path exercised"]
    B -->|"no"| D["Record why §15 does not apply"]
    C --> D
    D --> E{"Schema change?"}
    E -->|"yes"| F["Expand/contract, forward + reverse executed,<br/>Level 3 approval recorded"]
    E -->|"no"| G["Observability: log, metric, alert, dashboard"]
    F --> G
    G --> H{"New dependency or outbound call?"}
    H -->|"yes"| I["Failure behaviour exercised:<br/>timeout, retry, degradation"]
    H -->|"no"| J["Performance measured on the changed path"]
    I --> J
    J --> K{"Migration, backfill, or irreversible step?"}
    K -->|"yes"| L["Rollback executed in staging, timed, recorded"]
    K -->|"no"| M["Runbook, new code path documented,<br/>HANDOFF.md, decision records"]
    L --> M
    M --> N{"Every item evidenced<br/>or reasoned as n/a?"}
    N -->|"no"| O["NO-GO: name the gap and who clears it"]
    N -->|"yes"| P{"Owner decision"}
    P -->|"go"| Q["Release, tag, post-deploy verification"]
    P -->|"no-go"| O
```

**What this shows and why the flow makes sense.** The gate is a sequence of conditional branches rather than a flat list, because the questions are not independent — a schema change forces the rollback question, a new outbound call forces the failure-behaviour question, and both are forced *before* the performance measurement rather than after. Running them in that order means each branch's answer narrows the remaining work instead of discovering it late. The two gates that cannot be skipped by any path are the security trigger at the top and the evidence check at the bottom: §15 of `RULEBOOK/SECURITY.md` is a mandatory review, and the final diamond is what separates a gate from a checklist. The NO-GO node is explicit and loops nowhere — a "no" is a decision with an owner and a clearing condition, not a state the process escapes by waiting.

---

## 3. Correctness and verification

Run `RULEBOOK/DELIVERY-STANDARDS.md` §2.1 at the change's consequence level (§1's table). The items, and what satisfies each:

| Question | Evidence that satisfies it |
|---|---|
| Did the full suite run, green? | The command and the actual output — "142 passed, 0 failed" is a result; "all tests pass" is a claim |
| Were the new tests for normal, boundary, and failure paths added? | The test names, and one of them exercising a negative path |
| Were the affected flows manually exercised? | What you did and what you saw, in the handoff |
| Were the edge cases from design tested, plus one you did not anticipate? | Named, with the result |
| Were the negative paths exercised, not reasoned about? | The failed case's actual output |
| Were logs and errors inspected for the exercised path? | The log excerpt, or a statement that the output was clean |
| Did build, type-check, and lint run clean? | The commands and their output, read rather than glanced at (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §7) |
| Was the adjacent functionality checked — the caller, the consumer, the shared helper? | What was checked |

**Nothing claimed that was not run.** `RULEBOOK/DELIVERY-STANDARDS.md` §2.3's prohibitions are absolute: never claim tests passed that were not executed, never invent or estimate output, never present an expected result as an observed one. If something could not be verified, that is a legitimate delivery — write it under "Not verified" with the reason. A delivery with an honest gap is far more useful than one with an invented result, and it is the only version of the two that survives being checked.

---

## 4. Security

`RULEBOOK/SECURITY.md` §15 makes the review **required before delivery** when the work involves any of:

- an authentication, authorization, or session system;
- a new or changed public API surface;
- a database schema change involving personal, financial, or otherwise sensitive data;
- file upload, import, or export;
- a new third-party integration, or new outbound request capability (SSRF surface);
- a new dependency;
- a change to encryption, key handling, or secret storage;
- **anything an unauthenticated user can reach.**

The last item is the one most often missed. A new public page, a new webhook receiver, a new health endpoint that reports internals, a new static asset path — all are unauthenticated-reachable, and all trigger the review.

The review itself (§15) consists of five things, and the second is the one that cannot be reasoned into existence:

1. Walk §16's checklist for the affected surface, answering every item and stating why an item does not apply.
2. **Verify each protected operation with an actual unauthorized request** — not by checking that the guard exists in the code.
3. Confirm no secret, token, or internal identifier appears in a response or a log.
4. Confirm error paths fail closed and disclose nothing internal.
5. Record what was reviewed and what was found — including "nothing found" — in the handoff.

```console
# The unauthorized path, exercised rather than reasoned about.
$ curl -sS -o /dev/null -w '%{http_code}\n' https://api.example.com/api/orders/o-44190
401
$ curl -sS -H "Authorization: Bearer $OTHER_USERS_TOKEN" \
    -o /dev/null -w '%{http_code}\n' https://api.example.com/api/orders/o-44190
404
```

Two things that response pair proves and a code read cannot: that an unauthenticated request is refused, and that a *wrong-user* request is refused with the same status as a missing record rather than disclosing its existence (`RULEBOOK/SECURITY.md` §3.2, §11). Infrastructure changes get the same treatment — `nc -vz db.internal 5432` must fail from outside the boundary (`skills/devops-infrastructure/references/infrastructure-security.md` §11).

---

## 5. Observability before the release, not after

Observability installed after an incident is a post-mortem action item. Install it as part of the change.

| Question | Evidence that satisfies it |
|---|---|
| Is there a log for the new code path? | The `event` name, and one real log line from the exercised path |
| Is it structured, with a correlation ID? | A line carrying `request_id`, `service`, `version`, `ts` — one field name across every service (`skills/devops-infrastructure/references/logging.md` §3, §4) |
| Are the metrics present? | The metric name, its labels (bounded, no identifiers — `skills/devops-infrastructure/references/observability.md` §2), and a current value |
| Are the alerts on symptoms? | The alert rule, with a runbook link and an owner (`skills/devops-infrastructure/references/observability.md` §4) |
| Does the dashboard answer the on-call question? | The panel, and the question it answers — error rate by version, p50/p99, readiness of every instance |
| Is the deploy annotated, so a spike is attributable? | The annotation or deploy marker on the version-scoped dashboard |

The test that decides whether the setup is real is `skills/devops-infrastructure/references/observability.md` §7: **does the pipeline page someone for something they can act on, at a moment they would want to be paged?** A CPU alert pages for a cause nobody can fix at a moment when nothing is wrong. A burn-rate alert on "zero successful checkouts for 2 minutes" pages for something a user is experiencing and something the on-call can act on.

```yaml
- alert: HighErrorBurnRate
  expr: |
    (
      sum(rate(http_requests_total{status=~"5.."}[5m]))
      / sum(rate(http_requests_total[5m]))
    ) > 0.01
  for: 3m
  labels:
    severity: page
    service: api
  annotations:
    summary: "Error rate above 1% for 3 minutes on {{ $labels.service }}"
    runbook: "https://runbooks.example.com/error-burn-rate"
```

Two rules that are easy to skip and expensive to skip: **never log a secret, a token, or a full request body** (`skills/devops-infrastructure/references/logging.md` §5 — a log store is a wide, long-retained, replicated copy of whatever you put in it), and **every ERROR event has a metric beside it**, so "is this happening now?" is answered by a dashboard rather than a text search.

---

## 6. Failure behaviour

> **What happens when the new dependency is down? Is it tested, not just designed?**

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.10 is explicit: define timeouts and retries where they exist, make operations idempotent where repeating them would be harmful, and make partial failure recoverable or at least visible. A design that states the failure behaviour has not verified it; the verification is a run with the dependency actually down.

| Question | Evidence that satisfies it |
|---|---|
| Is there a timeout on every outbound call? | The configured value, in the config or the code |
| Is there a retry, and only where the operation is idempotent? | The retry policy, plus a statement of idempotency for each retried call |
| Is there a circuit breaker or a defined degradation, where the dependency warrants one? | The breaker's threshold, or the degraded path exercised |
| Was the dependency-down path exercised? | The run: dependency stopped, request made, observed behaviour captured |
| Does a dependency failure fail **closed**? | The unauthorized/degraded case's output — an error must not open a path a success would have closed (`RULEBOOK/SECURITY.md` §11) |

The exercise is cheap and it is the only real answer. Stop the dependency in staging, make the request, capture the response and the log line. If the result is a hung request with no log, the failure behaviour is undefined regardless of what the design document says.

---

## 7. Database changes

`skills/database-engineering/references/migrations.md` is the authority for the mechanics. What the gate requires:

| Question | Evidence that satisfies it |
|---|---|
| Is the schema change sequenced before the code, expand/contract? | The phase plan, with each phase a separate deploy |
| Do forward **and** reverse both exist and has the reverse been executed? | The `down` run, with timing and row counts — not a written no-op (`skills/database-engineering/references/migrations.md` §3) |
| Is the migration compatible with the code currently running *and* the code being deployed? | Both versions exercised against it — a rolling deploy runs both simultaneously (`skills/database-engineering/references/migrations.md` §7) |
| Is the backfill sized for the data volume? | A rehearsal on a production-sized copy, with timing |
| Is the backfill idempotent and batched? | The `ON CONFLICT` guard or its equivalent, and the batch size |
| Is the lock risk assessed? | `lock_timeout` and `statement_timeout` set before the DDL; `CONCURRENTLY` for live indexes; `NOT VALID` then `VALIDATE CONSTRAINT` for existing data |
| Is Level 3 approval recorded? | The approval, with date — `RULEBOOK/CORE.md` §4.2 lists any migration with data, a drop, or a type change as requiring explicit approval |

```sql
SET lock_timeout = '3s';       -- fail fast rather than queue behind a long query
SET statement_timeout = '30s';

-- Expand: safe while the old code is the only code running.
ALTER TABLE job ADD COLUMN assignee_id uuid NULL;
CREATE INDEX CONCURRENTLY job_assignee_idx ON job (assignee_id);

-- Contract, in a later release, after the old code is gone.
ALTER TABLE job DROP COLUMN owner_id;
```

The delivery evidence for a migration is forward *and* reverse executed, with timing and verification of the data (`RULEBOOK/DELIVERY-STANDARDS.md` §5). A forward-only run is not a verified migration.

---

## 8. Rollback

> **A rollback that has been written but never executed is a hope.**

`skills/devops-infrastructure/references/deployment.md` §2 makes all three parts mandatory: it must exist as a single command or a single merge, it must have been **executed** in staging as part of this change, and it must be fast — minutes, not hours.

| Question | Evidence that satisfies it |
|---|---|
| What specifically is reverted, in what order? | The ordered steps — code first, database last, or not at all |
| Has the rollback been executed? | The staging run, with the measured execution time |
| Is it a rollback to a known-good artifact, not to "main"? | The immutable reference — a tag or a SHA, not a branch |
| What is verified after the rollback? | Error rate by version back at baseline, and one manual journey through the changed path |
| Do feature flags exist, and do they have removal dates? | The flag, its default, its owner, and the removal date |

```bash
# Rollback is one command, pointing at the previous immutable artifact.
./deploy.sh --image registry.example.com/app:$PREVIOUS_SHA --env production

# Not: rebuild main, wait for CI, and hope.
```

Two rules that decide whether a rollback is real. **A rollback that requires a database change is not a rollback** — reverting a deploy is one command; reverting a migration that has accepted writes is a data reconstruction, which is why `skills/database-engineering/references/migrations.md` §7 says roll back the code and leave the compatible schema in place. And **a flag gating a security control is not a deployment flag** — it is a weakened control and it is Level 3 (`skills/devops-infrastructure/references/deployment.md` §5, `RULEBOOK/SECURITY.md` §3.1).

---

## 9. Performance

> **Unmeasured performance claims are not evidence.**

| Question | Evidence that satisfies it |
|---|---|
| What are the measured numbers for the changed path? | Before and after, on the same input, same machine, same method |
| Is the method stated? | Input size, iteration count, environment, warm or cold |
| Is the environment representative? | Production-like configuration, production-like data volume, the same env-var surface and timeouts (`skills/product-engineering/references/shipping-standards.md` §4) |
| Which number would have moved if the change were wrong? | The specific metric — p99 latency, the row count, the error rate — and its current value |

Post-deploy, watch the same numbers: the error rate by version, p50 and p99 against the pre-deploy baseline, and the health endpoints (`skills/devops-infrastructure/references/deployment.md` §7). **Zero-downtime is not "no errors in the log"** — it is verified by watching the error rate and the latency through a real deploy and recording the number.

---

## 10. Documentation and handoff

| Question | Evidence that satisfies it |
|---|---|
| Is the new code path documented? | The doc, in the place the next engineer will look, describing the system as it now is |
| Is a runbook written where the release introduces a failure mode? | The runbook — trigger, steps, verification, communication — and it has been tested |
| Is `HANDOFF.md` written? | The file, in the repository, following `RULEBOOK/DELIVERY-STANDARDS.md` §6, with §9–§12 complete |
| Are decision records written for anything contested? | The record, per `RULEBOOK/DECISION-MAKING.md` §5 — with the rejected options and the trade-offs accepted |
| Were Level 2 and Level 3 decisions surfaced so the Owner can overrule them? | The list, in the handoff |
| Is the version tagged and the changelog updated? | The annotated tag pushed (`git push origin v1.4.2` — a plain `git push` never pushes tags), the artifact hash, the migration/rollback statement, and the "Not included" section (`skills/git/references/tags-and-releases.md` §7) |

`HANDOFF.md` §9 (Known limitations) and §11 (Not verified) are the most-read and most often dishonest sections in every handoff. Leave them complete. §12 carries the open-question register forward, not reset — a handoff whose §12 is empty on work that had three blocking questions is a handoff that lost them.

---

## 11. The go/no-go

**Who decides.** The Owner decides whether to release. The engineer's job is to make the decision possible: present the gate's state, the gaps, and the risk, plainly enough that a decision can be made without interviewing you. For a consequence level at the bottom of `RULEBOOK/DELIVERY-STANDARDS.md` §1's table, the decision is yours and it is recorded in one line. For anything touching auth, money, data integrity, or a migration, it is the Owner's.

**What a "no" looks like.** Not an argument, and not a mood. A "no" names:

1. **The gap** — which item, and what evidence is missing.
2. **The consequence** — what specifically goes wrong if it ships anyway, stated as a scenario rather than a risk category.
3. **Who clears it, and how** — a named owner and an action.
4. **Whether it is blocking or accepted** — if the Owner accepts the gap knowingly, that acceptance is recorded, and the gap appears in the release note and `HANDOFF.md` §9.

**What is knowingly shipping incomplete.** Some release ships incomplete; almost every real one does. The defect is not the incompleteness — it is that the incompleteness was discovered later rather than stated now. Every known gap goes in the release note's "Not included" section (`skills/git/references/tags-and-releases.md` §7), because without it every deferred feature is rediscovered as a bug report.

---

## 12. Worked go/no-go summary

The gate's output, as it should reach the Owner:

```markdown
# Release gate — v1.4.2 "signup email uniqueness"

**Consequence level:** feature touching existing behaviour (`RULEBOOK/DELIVERY-STANDARDS.md` §1)
**Decision:** **GO, with one accepted gap.**

| Gate item | Evidence | Status |
|---|---|---|
| Full suite green | `npm test` — 142 passed, 0 failed (CI run #882) | GO |
| Affected flow exercised | Duplicate email submitted; 409 with the shared error shape | GO |
| Negative path | Second user's order request returns 404 (output in §6) | GO |
| Security review (§15) | Public API surface changed — walked §16; unauthorized request refused | GO |
| Migration | n/a — no schema change. Reason: uniqueness already enforced by an existing unique index | GO |
| Observability | New event `auth.signup_duplicate` with `request_id`; metric beside the ERROR path | GO |
| Failure behaviour | n/a — no new dependency, no new outbound call | GO |
| Rollback | Redeploy v1.4.1, executed in staging, 41 s | GO |
| Performance | p99 signup 84 ms before → 86 ms after, 5k runs, staging | GO |
| Docs / HANDOFF.md / decisions | Written; ADR-014 records the rejected pre-check SELECT | GO |
| Production data volume | **Not verified** — local seed is 40 rows; the 409 mapping is untested against a table with duplicates | **GO WITH GAP** |

**Knowingly shipping incomplete.** The client shows a generic field error rather than "email already in use"; that copy change is tracked separately. The production-volume gap above is accepted on the basis that the mapping is per-row and does not scan.

**Not applicable, with reasons.** No migration, no new dependency, no schema change — each stated above rather than left blank.
```

Note the shape: every row has either evidence or a reason; the single gap is named with its consequence and its acceptance; and nothing is claimed that was not run.

---

## 13. The release checklist

| Item | Required evidence |
|---|---|
| Full suite run and green | The command and its actual output |
| New tests for normal, boundary, failure paths | Test names; at least one negative assertion |
| Affected flows manually exercised | What was done and observed |
| Edge cases from design plus one unanticipated | Named, with results |
| Adjacent functionality checked | The caller, consumer, shared helper — what was checked |
| Build, type-check, lint clean | Commands and output, read not glanced at |
| Logs inspected for the exercised path | The excerpt, or a statement that it was clean |
| Behaviour matches acceptance conditions | Item by item against the plan |
| Security review (§15) where triggered | The checklist walked, the unauthorized request and its response |
| No secret, token, or internal identifier in any response or log | The check performed and its result |
| Schema before code, expand/contract | The phase plan, one deploy per phase |
| Migration forward and reverse executed | Both runs, with timing and row counts |
| Backfill sized, batched, idempotent | Rehearsal on a production-sized copy, with timing |
| Lock risk assessed | `lock_timeout`/`statement_timeout` set; `CONCURRENTLY`; `NOT VALID` + `VALIDATE` |
| Level 3 approval recorded where required | The approval, with date |
| Observability for the new code path | The event name, the metric, the alert, the dashboard panel |
| Failure behaviour exercised, not designed | The dependency-down run and its captured output |
| Rollback executed, not described | The staging run, the ordered steps, the measured time |
| Performance measured on the changed path | Before/after numbers with the method stated |
| Documentation updated, including what the change invalidated | The docs, in the places the next engineer looks |
| Runbook written where a failure mode was introduced | The runbook, tested |
| `HANDOFF.md` written with §9–§12 complete | The file, durable, honest about gaps |
| Decision records for contested choices | The record, with rejected options and trade-offs |
| Level 2 and 3 decisions surfaced for overruling | The list in the handoff |
| Tag and changelog entry | The annotated tag pushed, artifact hash, migration/rollback statement, "Not included" |
| Not-verified list complete with reasons | §11 of `HANDOFF.md` |

---

## 14. Related documents

| Document | Relationship to this workflow |
|---|---|
| `RULEBOOK/DELIVERY-STANDARDS.md` | §1 definition of done, §2 verification, §3 handoff, §6 `HANDOFF.md`, §7 proportionality, §8 exit sequence |
| `RULEBOOK/SECURITY.md` §15, §16 | The mandatory review triggers and the checklist the review walks |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §7, §8, §10 | The three stages this gate executes in depth |
| `RULEBOOK/CORE.md` §4 | Level 3 approval for migrations, irreversible steps, and security trade-offs |
| `RULEBOOK/DECISION-MAKING.md` §5 | The decision record anything contested requires |
| `skills/devops-infrastructure/references/deployment.md` | Rollback, ordering, health checks, post-deploy verification |
| `skills/devops-infrastructure/references/observability.md`, `skills/devops-infrastructure/references/logging.md` | Metrics, alerts, dashboards; structured logs and correlation IDs |
| `skills/devops-infrastructure/references/infrastructure-security.md` | Infrastructure changes and the reachability check |
| `skills/database-engineering/references/migrations.md` | Expand/contract, forward and reverse, lock risk, the Level 3 gate |
| `skills/git/references/tags-and-releases.md` | The annotated tag, the artifact, and the release note |
| `skills/testing/references/test-strategy.md` | What the suite must cover for the consequence level |
| `workflows/code-review.md` | Stage 8, which runs before this gate |