# Background Jobs

Background work is the answer to a specific problem: **the caller cannot wait for this, and the failure of this must not fail the caller.** When neither is true, the job is latency with extra steps.

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 prohibits a queue without that justification. This document is the technique for when you have it.

## 1. When async is genuine

Four conditions, and a job that meets none of them belongs in the request:

| Condition | Test |
|---|---|
| **The caller cannot wait** | The work takes longer than the request budget — an export, a video encode, a bulk import, a provider webhook round trip |
| **The work must survive the process** | A restart, a deploy, or a crash must not lose it. An in-process promise does not survive; a queue row does |
| **The failure must be retryable** | A transient provider error should retry; a bug should not retry forever |
| **The volume is bursty** | 200 emails after a signup spike, or none for an hour |

If the work takes 20 ms and the caller can wait 20 ms, do it inline. A queue adds a serialization boundary, a failure mode, an ordering caveat, and an operational surface — that is a real cost and it is paid on every read of the code.

The other half of the decision: **"async" is not a rate limit.** A queue does not make slow work fast. It moves the slowness somewhere the user is not watching while it accumulates.

## 2. Queues, in-process schedulers, and cron

| Mechanism | Guarantees | Use when |
|---|---|---|
| **In-process scheduler** (`setInterval`, a thread, a celery beat in the web process) | Nothing survives the process; runs once per instance | A cache refresh, a heartbeat — stateless, periodic, and losing one tick is harmless |
| **Cron** (system crontab, a scheduled function provider) | Runs at a time, once per schedule, no retry, no concurrency control | A nightly report, a daily cleanup, where "exactly once" is not required and overlap is impossible |
| **A real queue** (a durable table, Bull, BullMQ, pg-boss, Celery, SQS, River) | Durable, at-least-once, retryable, competing consumers, dead-lettered | The work is user-visible, must survive a restart, and must not block the caller |

The commonest wrong choice is an in-process scheduler for work that must survive a restart — the "token refresher" that stops running the moment the second instance deploys, because two instances now refresh twice and each is convinced the other is doing it.

The second commonest wrong choice is cron for work that can overlap: two instances scheduled at the same minute, both running the same job, both writing the same row. If you use cron, use a lock or a single-instance scheduler.

**A durable table is a queue.** Before adding a broker, consider a `jobs` table with `status`, `run_at`, `attempts`, and a `SELECT ... FOR UPDATE SKIP LOCKED` worker. It is transactional with the write that created the work, observable with the tools you already have, and it needs no new operational surface. A dedicated broker is justified when the volume, fan-out, or cross-service topology exceeds what one table can hold — stated as a number, not as a feeling (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.4).

## 3. Idempotency keys

At-least-once delivery means the same job runs more than once. **Design every job to be safe to run twice.**

```ts
type SendWelcomeEmail = {
  idempotencyKey: string;    // e.g. `welcome:${userId}:${templateVersion}`
  userId: UserId;
  to: string;
};

async function sendWelcomeEmail(job: SendWelcomeEmail): Promise<void> {
  // The database enforces it, so a retry cannot double-send
  const inserted = await db.result(
    `INSERT INTO job_results (idempotency_key, done_at)
     VALUES ($1, now())
     ON CONFLICT (idempotency_key) DO NOTHING`,
    [job.idempotencyKey],
  );

  if (inserted.rowCount === 0) return;      // already done — replay, not a new send

  await mailer.send(job.to, templates.welcome(job.userId));
}
```

Rules for the key:

- **Stable and derived from the intent**, not from the delivery. `welcome:${userId}:v2` is stable across retries and changes when the template changes — which is exactly when a resend is legitimate.
- **Enforced by a unique constraint in the database**, not by a check-then-act read. Check-then-act is a race under concurrent consumers, and the race sends the email twice.
- **Unique per logical unit of work**, so a whole batch's retry does not redo the parts that succeeded.

The same pattern applies to the HTTP boundary: an acting endpoint accepts and honours an idempotency key (`skills/backend/references/api-design.md` §6, `error-handling.md` §3 — never retry a non-idempotent operation).

## 4. Retry, backoff, and dead-lettering

Retry the failures that are transient. Do not retry the failures that are permanent.

```ts
const RETRYABLE = new Set(["ECONNRESET", "ETIMEDOUT", "PROVIDER_5XX", "RATE_LIMITED"]);

export async function runJob<T>(job: Job<T>, handler: (payload: T) => Promise<void>) {
  const maxAttempts = 5;
  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      await handler(job.payload);
      await markDone(job.id);
      return;
    } catch (err) {
      const code = classify(err);
      if (!RETRYABLE.has(code) || attempt === maxAttempts) {
        await markDead(job.id, code, err);          // dead-letter, with the reason
        logger.error({ event: "job.dead", jobId: job.id, code, attempt }, "job exhausted");
        return;
      }
      // Full jitter: exponential base, randomized spread, so a fleet does not retry in lockstep
      const backoffMs = Math.min(30_000, 500 * 2 ** (attempt - 1)) * (0.5 + Math.random() / 2);
      await scheduleRetry(job.id, backoffMs);
      logger.warn({ event: "job.retry", jobId: job.id, code, attempt, backoffMs });
      return;
    }
  }
}
```

- **Exponential backoff with full jitter.** A fixed 5-second retry on 200 failed jobs produces a thundering herd against the dependency that just recovered.
- **Classify, do not blanket-retry.** A malformed payload, a validation error, or a bug retries five times and dies, burning five attempts and producing four useless alerts. Send it straight to the dead-letter queue.
- **A dead-letter queue is a to-do list, not a trash can.** It needs an owner, a metric, and an alert. An unmonitored DLQ is a silent data-loss mechanism wearing a letter jacket.
- **Cap the attempts and the total time.** A job that has been retrying for six hours with a stale payload has usually been making things worse.

## 5. Visibility timeouts

A queue that lets two workers run the same job produces the failure the idempotency key was supposed to prevent — and hides it.

```ts
// Claim a job: the database decides the winner, not the application
const job = await db.oneOrNone(
  `UPDATE jobs
      SET status = 'running', locked_by = $1, locked_at = now(),
          run_after = now() + interval '60 seconds'      -- visibility timeout
    WHERE id = (
      SELECT id FROM jobs
       WHERE status = 'pending' AND run_after <= now()
       ORDER BY run_after
       FOR UPDATE SKIP LOCKED
       LIMIT 1
    )
    RETURNING *`,
  [workerId],
);
```

Three things make this correct:

- **`FOR UPDATE SKIP LOCKED`** so two workers claim two different jobs rather than both blocking on the first.
- **A `run_after` beyond the lease**, so if the worker dies mid-job the job becomes visible again after the timeout rather than sitting in `running` forever.
- **The lease must be longer than the worst-case run.** A 30-second timeout on a 90-second export means the job is claimed twice, and both runs send the email.

A job that is never re-queued after a crash — the "stuck in running" queue that grows by one every incident — is the failure mode this prevents.

## 6. Failure notification

A failed background job is invisible unless something says so. The user who never got their confirmation email does not file a ticket; they assume the order did not happen.

| Failure | Notification |
|---|---|
| Job dead-lettered | Alert with the job type, the payload minus secrets, the classified code, and the attempt count |
| Queue depth above a threshold | Alert — the workers are losing, and it will not recover on its own |
| Job age above a threshold | Alert — work is being accepted faster than it is completed |
| Repeated failure of one job type | Alert on the pattern, not on each instance |
| Expected-but-did-not-run | A scheduled job that silently stopped, detected by a watchdog row (`last_success_at` going stale) |

Alert on the first dead-letter per job type per hour, not on every dead-letter — an alert everyone has learned to ignore is worse than no alert. And never put the payload in the alert if it can contain a token or personal data (`RULEBOOK/SECURITY.md` §11).

## 7. Partial failure and resumability

The hard case. A job that processes 500 records and dies on 312 leaves a partial result, and the retry starts from the beginning — but some of the first 311 are not safe to redo.

```ts
type BulkExport = {
  exportId: ExportId;
  cursor: string | null;     // resume point, persisted
  processed: number;
};

// Each unit commits its own progress. A crash loses at most one unit.
for await (const batch of paginate(cursor)) {
  const rows = await transform(batch);
  await db.transaction(async (tx) => {
    await tx.none("INSERT INTO export_rows (...) VALUES (...)", rows.map(rowToParams));
    await tx.none("UPDATE exports SET cursor = $1, processed = processed + $2 WHERE id = $3",
      [batch.nextCursor, rows.length, exportId]);
  });
  cursor = batch.nextCursor;      // the next retry starts here, not at zero
}
```

Design decisions to make explicitly, at design time:

- **Is the job atomic or resumable?** Atomic: all of it or none, in one transaction — correct for small jobs, impossible for large ones. Resumable: checkpoints, with the question "what does a repeated unit do?" answered by §3.
- **Does the whole job have a single idempotency key, or each unit?** Usually each unit, plus a completion key for the final state transition.
- **Is a partial result visible to the user?** An export that is half-written and marked complete is a lie. Mark it `partial` and say so in the response, not in a log line (`skills/backend/references/error-handling.md` §2 row 14).

## 8. Ordering

> **A queue does not preserve order. It preserves at-least-once delivery.**

Every queue that can retry, and every queue with more than one consumer, can deliver job 2 before job 1. Design as if your order is random, because it is.

```ts
// Bad: two jobs, and the second may win the race
await queue.add("apply-coupon", { orderId, coupon });
await queue.add("charge", { orderId });

// Good: one job that does both, in the order required
await queue.add("finalize-order", { orderId, coupon, idempotencyKey });
```

When order genuinely matters, collapse the work into one job, or make each unit order-independent:

| Requirement | Correct design |
|---|---|
| "A must not run before B" | One job performing A then B |
| "The newest version wins, regardless of arrival" | A version or timestamp on the payload; the handler ignores stale versions |
| "Exactly one final state per entity" | An idempotent state transition with a constraint (`UPDATE ... WHERE status = 'pending'`) |
| "In-order stream processing" | A single consumer, a partition key, and a stated reason you accepted the throughput limit |

Do not "fix" ordering with a delay (job 1 waits 5 seconds "in case"), a retry loop that chases state, or an assumption that the queue is FIFO. It is not FIFO across retries, and it is not FIFO with two workers.

## 9. The justification rule

Before adding a queue, answer in writing:

1. **What cannot the caller wait for?** A number — milliseconds or a user-visible timeout.
2. **What is lost if the process restarts mid-job?** If the answer is nothing, an in-process task is enough.
3. **Is the job idempotent?** If not, at-least-once delivery will corrupt something, and the queue is a liability.
4. **What is the failure notification?** Who learns, and how, when it dead-letters.
5. **What is the new operational surface?** A process, a broker, a DLQ to monitor, a metric to alert on.

If any answer is missing, the job is not ready to be a job. The strongest test from `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3: *if the requirement never grows, is this wasted?* A single nightly report is a cron entry. A single 30 ms email is a function call. A queue is for work that must survive, retry, and be observed.

## 10. Review checklist

- [ ] The job meets at least one §1 condition, stated.
- [ ] The mechanism is the simplest one that survives a restart — not a broker for one nightly task.
- [ ] Every job has an idempotency key, enforced by a unique constraint.
- [ ] Retries classify transient versus permanent failures and back off with jitter.
- [ ] A dead-letter queue exists, is monitored, and has an alert.
- [ ] A visibility timeout re-queues a job whose worker died, and it exceeds the worst-case run time.
- [ ] Failure notification exists for dead-letter, depth, age, and stale-success.
- [ ] Partial failure has a defined, resumable shape with checkpoints.
- [ ] No design depends on queue ordering.
- [ ] No payload in an alert or a log can contain a token or personal data.

## Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.10 reliability — make partial failure recoverable or visible; §3 the justification rule for a queue |
| `RULEBOOK/CORE.md` | §4 — a new operational dependency is a Level 3 decision |
| `skills/backend/references/error-handling.md` | §4.5 transactions and partial failure; §2 row 14 partial success |
| `skills/backend/references/api-design.md` | §6 idempotency at the HTTP boundary — the same pattern |
| `skills/backend/references/scalability.md` | §8 backpressure and load shedding — what the queue depth is telling you |
| `skills/system-design/references/queues-and-messaging.md` | Delivery guarantees and broker topology in depth |
| `skills/database-engineering/references/transactions.md` | §6 the outbox pattern — writing the job and its event atomically |
| `skills/database-engineering/references/redis.md` | §6 distributed locks — the coordination a scheduler needs |

## Failure modes

- **A queue added for a 20 ms task**, so every request now has a serialization boundary and nothing gained.
- **An in-process scheduler for work that must survive a restart**, which stops running the moment the second instance deploys.
- **Two cron instances running the same job**, both writing the same row.
- **No idempotency key**, so the retry sends the email twice and the constraint that would have caught it does not exist.
- **Check-then-act instead of a unique constraint**, so the race sends the email twice.
- **A blanket retry on every exception**, so a malformed payload burns five attempts and alerts four times.
- **A fixed retry interval**, so 200 jobs retry against the just-recovered dependency in the same second.
- **A dead-letter queue nobody reads**, which is silent data loss with an audit trail.
- **A visibility timeout shorter than the job**, so the job is claimed twice and both runs act.
- **A job stuck in `running` after a crash**, invisible, accumulating one per incident.
- **A resumable job that restarts from zero**, redoing the safe units and corrupting the rest.
- **An export marked complete when half-written**, so the user downloads a partial file believing it whole.
- **Ordering depended upon**, because job 2 arrived before job 1 and nobody had said the queue is not FIFO.
- **A payload with a token or a personal record pasted into an alert** or a log line.