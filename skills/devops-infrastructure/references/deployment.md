# Deployment

A deployment is a routine event, not a project. It has a stated strategy, a tested rollback, a defined ordering against the database, health checks that gate traffic, and a post-deploy verification whose output is evidence. This reference covers all five.

## 1. Strategies and when each fits

| Strategy | Mechanism | Fits when | Cost |
|---|---|---|---|
| **Rolling** | Replace instances in batches | Most services, any size | Both versions serve simultaneously; every request path must tolerate mixed versions |
| **Blue/green** | Two full environments; switch the router | A release that must be all-or-nothing, and a fast, complete fallback | 2× capacity during the cutover; the switch itself is a single point of failure |
| **Canary** | A small percentage of traffic to the new version, then ramp | Anything with a real user population and a measurable signal | Requires a metric you can watch and a rollback that is automatic |
| **Shadow** | Send real traffic to the new version without serving its responses | A risky change where you want real-load evidence with no user impact | Double the load on dependencies; requires response diffing, not just monitoring |

The decision procedure:

1. **What is the blast radius of a bad deploy?** One instance or all of them.
2. **What signal tells you it is bad,** and how fast do you see it (`observability.md` §4)?
3. **How fast must the rollback be** — seconds, minutes, or "before anyone notices"?
4. **What does the strategy cost** in capacity and complexity?

```
Start here:
  └─ No real user population yet ──────────► rolling (simple, sufficient)
  └─ User population + a good signal ──────► canary at 5%, watch, ramp
  └─ Cannot tolerate mixed versions ───────► blue/green
  └─ Need real-load evidence, no risk ─────► shadow, then canary
```

**Do not adopt blue/green for a service where a mixed-version fleet is harmless**, and do not run a canary without a signal that can actually distinguish the versions. A canary that is watched for "did the pod crash" is a rolling deploy with extra steps.

## 2. The rollback requirement

> **A rollback that has been written but never executed is a hope.**

The requirement has three parts, and all three are mandatory:

1. **It must exist** — a documented, single command or a single merge.
2. **It must have been executed** — in staging, as part of the change that introduced the deploy.
3. **It must be fast** — a rollback measured in minutes is a rollback; one measured in hours is an incident.

```bash
# Rollback is one command, pointing at the previous immutable artifact.
./deploy.sh --image registry.example.com/app:$PREVIOUS_SHA --env production

# Not: rebuild main, wait for CI, and hope.
```

Rules:

- **Rollback to a known-good artifact, never to "main."** Main may have advanced.
- **Test the rollback in the same change** that introduces the deploy path. This is a required check, not a chore (`SKILL.md` §12).
- **A rollback that requires a database change is not a rollback.** See §3.
- **Record the rollback's actual execution time** in the handoff. It is evidence (`RULEBOOK/DELIVERY-STANDARDS.md` §5).

## 3. Database deployments and the ordering problem

> **Schema before code. Always expand/contract.**

A deploy where the new code expects a column the migration has not yet added fails. A migration that drops a column the old code still reads fails. The ordering is not optional.

Cross-reference `skills/database-engineering/references/migrations.md` for the migration mechanics, and `skills/database-engineering/references/schema-design.md` §3 for why the migration is planned forward **and** reverse, sized for the data volume. This section is the ordering discipline:

| Phase | Change | Who is running it |
|---|---|---|
| **1. Expand** | Add the new column nullable, add the new index concurrently, backfill | Old code, unaffected |
| **2. Migrate** | Dual-write to both columns; deploy the code that reads the new column | Both code paths |
| **3. Contract** | Remove the old column in a **separate, later** deploy | New code only |

```sql
-- Phase 1: expand. Safe while the old code is the only code running.
ALTER TABLE job ADD COLUMN assignee_id uuid NULL;
CREATE INDEX CONCURRENTLY job_assignee_idx ON job (assignee_id);

-- Phase 3: contract, in a later release, after the old code is gone.
ALTER TABLE job DROP COLUMN owner_id;
```

Rules:

- **Never deploy a drop in the same release as the code that stops using the column.** The old code is still running until the rolling deploy finishes.
- **Backfill separately from the schema change,** and in batches — a backfill inside a migration holds locks and blocks.
- **Irreversible migrations are Level 3** (`RULEBOOK/CORE.md` §4.2): destructive migrations and credential rotation that can break live clients require the Owner's explicit approval.
- **Forward and reverse are both executed** and both reported, with timing and row counts (`RULEBOOK/DELIVERY-STANDARDS.md` §5).
- **Connection draining is a deploy concern** (see §4), and a migration that runs mid-deploy can hold a lock while old connections are still querying.

## 4. Zero-downtime and connection draining

A zero-downtime deploy is a sequence of promises, each with a failure mode.

| Step | What guarantees it | The failure |
|---|---|---|
| New instances start and pass readiness before receiving traffic | A `readinessProbe` that checks the real dependency | Traffic sent to an instance that is still warming up |
| Old instances stop receiving traffic before they stop | The load balancer's deregistration delay | A request routed to a pod that has already exited |
| In-flight requests complete before the process exits | A graceful shutdown period: stop accepting, then finish, then exit | A connection killed mid-response |
| Database connections close cleanly | A connection drain on shutdown plus a pool with a bounded lifetime | A leaked connection and an exhausted pool |
| Clients reconnect | Client retry with backoff and idempotency keys (`offline-first.md` §5) | A hard failure surfaced to a user on a deploy |

```yaml
# Kubernetes: the probes that make the sequence real.
readinessProbe:
  httpGet: { path: /healthz, port: 8080 }
  initialDelaySeconds: 5
  periodSeconds: 5
  failureThreshold: 2

livenessProbe:
  httpGet: { path: /livez, port: 8080 }
  periodSeconds: 10
  failureThreshold: 3

lifecycle:
  preStop:
    exec:
      command: ["/bin/sh", "-c", "sleep 10"]   # drain, then let the LB deregister

terminationGracePeriodSeconds: 60
```

**Zero-downtime is not "no errors in the log."** It is verified by watching the error rate and the latency through a real deploy, and recording the number (`observability.md` §4).

## 5. Feature flags as deployment control

A feature flag separates deploying code from enabling behaviour. It is a deployment-control mechanism first and a product mechanism second.

```ts
// One evaluation point, one owner, one default.
if (await flags.enabled('new-assignment-flow', { userId, defaultValue: false })) {
  return newAssignmentFlow();
}
return existingAssignmentFlow();
```

- **A flag needs an owner, a purpose, and a removal date.** A flag without a removal date is permanent code — and every permanent flag is a branch that never gets tested (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6, §3).
- **Default to off, and to the old behaviour,** so a missing flag service is a safe state, not a new one.
- **A flag that gates a security control is not a deployment flag.** It is a weakened control and it is Level 3 (`RULEBOOK/SECURITY.md` §3.1).
- **Clean up both branches** when the flag is removed: the code, the tests, and the flag definition.

## 6. Health checks: readiness versus liveness

The distinction is the single most commonly botched piece of a production deployment.

| Probe | Question | Failure means | Action |
|---|---|---|---|
| **Readiness** | "Can this instance serve traffic right now?" | Not ready — do not send it requests | Remove from the load balancer, keep the process running |
| **Liveness** | "Is this process healthy enough to continue running?" | Hung or deadlocked | Restart the process |

```ts
// /healthz (readiness): checks the dependencies the request path needs.
app.get('/healthz', async (req, res) => {
  try {
    await db.query('SELECT 1');
    await cache.ping();
    res.status(200).json({ status: 'ready' });
  } catch (err) {
    res.status(503).json({ status: 'not-ready' });
    // Do NOT restart: the process is fine, the dependency is not.
  }
});

// /livez (liveness): only that the process is responsive.
app.get('/livez', (req, res) => res.status(200).json({ status: 'alive' }));
```

The failure modes of getting this backwards:

- **A liveness probe that pings the database.** The database blips; every instance restarts; the restart storm makes the outage worse.
- **A readiness probe that only returns 200.** A starting instance receives traffic before it can serve it.
- **A liveness probe with a long timeout.** A hung process survives for minutes and serves nothing.

## 7. Post-deploy verification

The first things to check, in order, within the first minutes of a deploy:

1. **The error rate** on the affected service, by version (`observability.md` §4). This is the symptom that matters.
2. **Latency percentiles** — p50 and p99, not the average, and against the pre-deploy baseline.
3. **The health endpoints,** confirming every instance is ready and staying ready.
4. **The deployment record** — that the intended version is the version actually serving, everywhere.
5. **One real user journey,** manually, through the changed path — not a status page, the actual feature.
6. **The migration,** if there was one: the row counts, the timing, and the reverse confirmed.

```bash
# Evidence, collected and attached to the deployment record.
kubectl get pods -l app=api -o wide
curl -sf https://api.example.com/healthz
./smoke.sh --env production --path /orders/new
```

**The evidence obligation** (`RULEBOOK/DELIVERY-STANDARDS.md` §5): an infrastructure delivery includes the deployment result, the health checks, and the rollback exercised. Real output, copied verbatim, with the command that produced it. Same prohibitions as §2.3 — an invented request/response is the same defect as an invented test result.

## 8. The incident rollback runbook

A runbook exists before it is needed, and it is tested.

```markdown
## Deploy failure runbook

**Trigger:** error rate > 1% for 3 minutes, or p99 latency > 3× baseline,
after a deploy, confirmed on the dashboard by version.

**Step 1 — Confirm the deploy is the cause (60 seconds).**
  Compare the error rate by version. If the new version is the only one
  erroring, proceed. If both versions are erroring, it is not the deploy —
  go to the incident runbook instead.

**Step 2 — Roll back (≤ 5 minutes).**
  ./deploy.sh --image registry.example.com/app:$PREVIOUS_SHA --env production
  If the flag gate exists: disable it first — it is faster than a redeploy.

**Step 3 — Verify (≤ 5 minutes).**
  Error rate by version returns to baseline. One manual journey through the
  changed path. Record the numbers.

**Step 4 — Communicate.**
  State what was rolled back, the evidence, and what is still unknown
  (RULEBOOK/COMMUNICATION.md §6).

**Step 5 — Post-incident.**
  Write down what the post-deploy verification missed, and fix the check
  that would have caught it. A runbook that is not updated after an incident
  is a stale document describing a past system (CODE-QUALITY §4.3).
```

**Never debug in production while users are affected.** Roll back first, then investigate. A rollback preserves the evidence; debugging does not.

## 9. Failure modes

- **A deploy with no rollback path,** or one that was never executed.
- **A column dropped in the same release** that the code stops using it.
- **A backfill inside a migration,** holding locks on a production table.
- **A liveness probe that checks a dependency,** turning a brief outage into a restart storm.
- **No `preStop` drain,** killing in-flight requests.
- **A canary with no signal** to distinguish the versions.
- **A feature flag with no removal date,** becoming permanent untested code.
- **A flag gating a security control.**
- **Post-deploy verification that checks only the status page,** not the changed path.
- **Debugging in production** while users are affected, instead of rolling back.
- **A runbook never tested,** discovered to be wrong during an incident.
- **A deploy executed from a laptop** because the pipeline's deploy step was broken.