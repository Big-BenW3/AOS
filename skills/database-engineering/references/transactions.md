# Transactions

A transaction is a promise that several writes agree or none of them do. The interesting engineering is in the three ways that promise breaks: **it is scoped wrong, it holds locks too long, or the isolation level does not provide the guarantee the code assumes.**

`skills/backend/references/error-handling.md` §4.5 states the requirement at the API level; this document is the technique.

## 1. ACID in practice

| Property | What it actually means | How it fails in application code |
|---|---|---|
| **Atomicity** | All statements in the block commit, or none do | A second database connection used inside the "transaction" — it is not in the transaction |
| **Consistency** | The database moves from one valid state to another | The invariant lives in application code and a race bypasses it |
| **Isolation** | Concurrent transactions do not see each other's partial state | The code assumes a guarantee the isolation level does not provide (§2) |
| **Durability** | A committed transaction survives a crash | A synchronous commit was disabled for throughput and nobody wrote down what that cost |

The one that bites in practice is **atomicity via connection discipline**. A transaction is a property of a *connection*, not of a function's scope. The following is not one transaction:

```ts
// Bad: two connections, two transactions, no atomicity.
const tx = await pool.connect();
try {
  await tx.query("UPDATE accounts SET balance = balance - $1 WHERE id = $2", [amount, from]);
} finally { tx.release(); }

await pool.query("UPDATE accounts SET balance = balance + $1 WHERE id = $2", [amount, to]);
// A crash here leaves the debit applied and the credit missing.
```

```ts
// Good: one connection for the whole unit, released by the callback.
const transfer = (from: AccountId, to: AccountId, amount: number) =>
  pool.transaction(async (tx) => {
    await tx.query("UPDATE accounts SET balance = balance - $1 WHERE id = $2", [amount, from]);
    await tx.query("UPDATE accounts SET balance = balance + $1 WHERE id = $2", [amount, to]);
  });
```

This is the most common ORM defect of all: an `async` callback that internally opens a *second* session, so the "transaction" wraps one call and the other runs outside it. Read the ORM's transaction API, and confirm with a log or a test that both statements share one connection.

## 2. Isolation levels and the anomalies each permits

`postgresql.md` §3 has the engine table. What it means in code:

```sql
-- Read Committed (the default): each statement sees a fresh snapshot.
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT balance FROM accounts WHERE id = 1;   -- 100
-- (another transaction commits +50 here)
SELECT balance FROM accounts WHERE id = 1;   -- 150  ← non-repeatable read, within one transaction
COMMIT;
```

**Non-repeatable read** — the same row read twice in one transaction, different values. Correct for most work (each statement is a fresh decision), wrong when the two reads must agree.

**Phantom** — a `SELECT ... WHERE` run twice returns different row sets, because another transaction inserted a row that now matches. Read Committed permits phantoms. Repeatable Read does **not** in PostgreSQL, because it is snapshot isolation.

**Lost update** — two transactions read the same value, both compute from it, both write; the second write silently overwrites the first.

```sql
-- Bad: read-modify-write, lost update
SELECT stock FROM products WHERE id = 1;          -- 10
UPDATE products SET stock = 10 - 1 WHERE id = 1;  -- computed from the stale read

-- Good: the computation happens in the database, in one statement
UPDATE products SET stock = stock - 1 WHERE id = 1 AND stock >= 1 RETURNING stock;
```

**Write skew** — the anomaly that snapshot isolation does not prevent, and the reason business invariants need explicit handling.

```sql
-- Two doctors, both currently on call (on_call_count = 2). The invariant:
-- at least one doctor must remain on call.
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM staff WHERE on_call = true;   -- both read 2
-- each decides "2 > 1, so I may go off call"
UPDATE staff SET on_call = false WHERE name = 'Alice';
COMMIT;
-- Run concurrently from Alice and Bob: both succeed, and now zero are on call.
```

Each transaction is individually correct under the invariant as it observed it. Together they violate it. Repeatable Read does not stop it, because neither transaction was blocked by the other and neither wrote a row the other read.

Three fixes, in order of preference:

| Fix | Mechanism | Cost |
|---|---|---|
| **Make one row the arbitration point** | `SELECT ... FOR UPDATE` on a row both transactions must read (§3) | A serialization point; contention on hot rows |
| **Materialize the invariant into a row** | A counter row (`on_call_count`) decremented with `WHERE count > 0 RETURNING` | One extra row and write per operation |
| **Serializable** | PostgreSQL detects the conflict and aborts one transaction with SQLSTATE `40001` | Retry logic required; throughput cost |

**Lost update and write skew are prevented by `SELECT ... FOR UPDATE`, by a constraint, or by Serializable — never by application code's belief that the check was sufficient.**

## 3. `SELECT ... FOR UPDATE`

Explicit row locking at read time, turning a read into a decision point.

```sql
BEGIN;
SELECT stock FROM products WHERE id = 1 FOR UPDATE;   -- locks the row until COMMIT
-- A concurrent transaction's FOR UPDATE on the same row now WAITS.
-- When it proceeds, it reads the committed stock, not a stale snapshot.
UPDATE products SET stock = stock - $1 WHERE id = $1;
COMMIT;
```

Rules:

- **Lock the row that encodes the invariant, and lock it in every transaction that touches the invariant.** One code path that forgets the `FOR UPDATE` is the path that violates it.
- **Lock in a consistent order across the codebase** (§4) — two transactions locking A-then-B and B-then-A deadlock.
- **`FOR UPDATE` blocks. `FOR NO KEY UPDATE`, `FOR SHARE`, and `SKIP LOCKED` are the weaker forms**:
  - `NO KEY UPDATE` — what an `UPDATE` of a non-key column takes; weaker, so use it when you only modify non-key columns
  - `SHARE` — allows other `SHARE` locks, blocks writes
  - `SKIP LOCKED` — returns immediately, skipping locked rows. The right tool for a job queue worker (§5), not for correctness checks
- **Prefer a single guarded `UPDATE ... WHERE ... RETURNING` over `FOR UPDATE` + write when the invariant fits in the `WHERE` clause.** It is one statement, one round trip, and the lock's lifetime is implicit.
- **The lock is held until COMMIT or ROLLBACK.** A `FOR UPDATE` inside a long transaction is a long block (§5).

## 4. Deadlocks

A deadlock is two transactions each holding a lock the other needs. PostgreSQL detects it within `deadlock_timeout` (1 second by default) and aborts one with SQLSTATE `40P01`.

```sql
-- Transaction 1:                        -- Transaction 2:
UPDATE accounts SET ... WHERE id = 1;    UPDATE accounts SET ... WHERE id = 2;
UPDATE accounts SET ... WHERE id = 2;    UPDATE accounts SET ... WHERE id = 1;
-- Both now wait on each other. One is aborted.
```

**The cause is almost always inconsistent lock ordering, and the fix is a consistent one.** Sort by primary key, or by a documented order, in every code path:

```ts
// Bad: whatever order the caller happened to supply
async function transfer(a: AccountId, b: AccountId, amount: number) {
  return db.transaction(async (tx) => {
    await debit(tx, a);
    await credit(tx, b);
  });
}

// Good: the lock order is the database's order, not the caller's
async function transfer(x: AccountId, y: AccountId, amount: number) {
  const [first, second] = [x, y].sort();           // one rule, everywhere
  return db.transaction(async (tx) => {
    await lock(tx, first);                         // always locked first
    await debit(tx, first);
    await lock(tx, second);
    await credit(tx, second);
  });
}
```

Other causes worth checking: a table-level operation (an `ALTER`, a `TRUNCATE`, a `VACUUM FULL`) conflicting with row locks, and a trigger or cascade that touches a table the transaction does not expect.

**Deadlocks are a design defect, not an operating condition.** A transaction that must be retried after `40P01` is a transaction whose lock order nobody determined. Handle the code (retry with the same idempotency key) — but the fix is the ordering, and the retry is what keeps it from becoming an outage while you fix it.

## 5. Keep it short, and no I/O inside

Two rules, one reason: **a lock held is a queue of blocked requests.**

> **Keep transactions short. Put no network, HTTP, or filesystem call inside one.**

```ts
// Bad: a 3-second provider call holding a row lock, inside a transaction.
await db.transaction(async (tx) => {
  await tx.none("UPDATE orders SET status = 'charging' WHERE id = $1", [id]);
  const result = await stripe.charges.create({ amount, currency });   // 3 seconds of holding
  await tx.none("UPDATE orders SET status = $1 WHERE id = $2", [result.paid ? "paid" : "failed", id]);
});
// Every other writer to this order — and anything cascading from it — waits 3 seconds.

// Good: the external call happens before the transaction; the transaction is the decision.
const result = await stripe.charges.create({ amount, currency, idempotencyKey });

await db.transaction(async (tx) => {
  await tx.none("UPDATE orders SET status = $1 WHERE id = $2", [result.paid ? "paid" : "failed", id]);
  await tx.none("INSERT INTO charges (order_id, provider_ref, amount) VALUES ($1, $2, $3)",
    [id, result.id, amount]);
});
```

The ordering problem in the bad version is not only latency. If the provider call fails *after* the database has begun work, the transaction cannot commit and cannot cleanly roll back the provider's side — you now have a charge with no record, or a record with no charge. The outbox pattern (§7) exists precisely to resolve this.

What "short" means in numbers: **a transaction should complete in the low milliseconds on a hot table.** A transaction that routinely takes hundreds of milliseconds is a lock-ordering incident waiting for a peak.

Also:

- **No user interaction inside a transaction.** No waiting on a client response, no retry loop against a flaky provider.
- **Compute outside.** A CPU-bound calculation between statements extends the transaction by its duration.
- **One transaction per unit of work, not one per request.** Nesting them by accident (an outer transaction plus an inner one opened by a helper) is how lock chains form.

## 6. Savepoints and nested transactions

A savepoint is a named point inside a transaction you can roll back to without abandoning the whole transaction.

```sql
BEGIN;
UPDATE accounts SET balance = balance - 100 WHERE id = 1;
SAVEPOINT attempt_credit;
UPDATE accounts SET balance = balance + 100 WHERE id = 2;   -- suppose this is refused
ROLLBACK TO SAVEPOINT attempt_credit;      -- the debit survives; the failed credit does not
UPDATE accounts SET balance = balance + 100 WHERE id = 3;   -- retry against a different row
COMMIT;
```

- **Releasing the savepoint keeps the work.** `RELEASE SAVEPOINT` merges it into the enclosing transaction.
- **The savepoint and everything after it is gone.** Rolling back to a savepoint does not roll back statements that preceded it.
- **A savepoint is not a nested transaction.** There is one transaction, one `BEGIN`/`COMMIT`, and one atomic outcome: if the outer transaction rolls back, everything inside it rolls back regardless of savepoints.

The ORM exposure is worth verifying explicitly: several ORMs offer a "nested transaction" API that either uses a real savepoint or silently opens a second connection. One of those is a nested transaction and the other is not. Read the documentation for the version in use, and confirm with a test — **version-dependent across ORM major versions.**

The right use of a savepoint is narrow: "one unit failed in a way I can specifically recover from, and the rest of the unit is still valid." For background work with many units, the correct pattern is checkpoint-per-unit in separate transactions (`background-jobs.md` §7), not one giant transaction with savepoints.

## 7. The outbox pattern

The outbox resolves the dual-write problem: you cannot atomically commit to your database and publish to a broker, so you write both in one database transaction and publish later.

```sql
-- Migration: the outbox table
CREATE TABLE outbox (
  id            bigserial PRIMARY KEY,
  aggregate_id  uuid        NOT NULL,
  event_type    text        NOT NULL,
  payload       jsonb       NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  published_at  timestamptz
);
CREATE INDEX idx_outbox_unpublished ON outbox (created_at) WHERE published_at IS NULL;
```

```ts
// The event and the business write commit together — one transaction, one connection.
await db.transaction(async (tx) => {
  await tx.none("UPDATE orders SET status = 'paid' WHERE id = $1", [orderId]);

  await tx.none(
    `INSERT INTO outbox (aggregate_id, event_type, payload)
     VALUES ($1, $2, $3)`,
    [orderId, "order.paid", { orderId, total, paidAt: new Date().toISOString() }],
  );
});

// A separate publisher reads unpublished rows, publishes, then marks them published.
```

The invariants that make it correct, and the ways it is usually broken:

| Requirement | Failure |
|---|---|
| The publisher marks rows published **after** the broker acknowledges | Marking before publishing loses events on a publisher crash |
| Publishing is **idempotent** (a consumer-event-id key) | At-least-once delivery means a consumer sees the event twice |
| Old unpublished rows are **alerted on** | A stuck publisher is silent data loss with a complete audit trail |
| The outbox is **trimmed** | It grows forever and becomes the largest table in the database |
| The event's payload is **immutable and versioned** | A schema change to `payload` silently breaks old consumers |

Related patterns, each for a different guarantee: **transactional outbox** (the above — at-least-once with durability), **inbox/dedup table** (a consumer's idempotency, `background-jobs.md` §3), and **change data capture / logical decoding** (reads the WAL directly, for when you cannot add the outbox write to the application). Choose one and write down which, because mixing outbox and CDC for the same event produces duplicate streams.

## 8. Review checklist

- [ ] Every unit of work uses one connection for its whole transaction; no helper opens a second one.
- [ ] The isolation level is chosen and stated per transaction, not inherited.
- [ ] Any invariant concurrent transactions could violate is protected by `FOR UPDATE`, a guarded `UPDATE ... RETURNING`, a constraint, or Serializable.
- [ ] `FOR UPDATE` locks are taken in a consistent, documented order across all code paths.
- [ ] No HTTP, provider, queue, or filesystem call inside a transaction.
- [ ] Transactions complete in the low milliseconds on hot tables; long ones are a finding.
- [ ] Deadlock (`40P01`) and serialization (`40001`) failures are retried with the **same idempotency key**, and the lock order causing them is fixed.
- [ ] Savepoints are used for a specific recoverable failure, and the ORM's "nested transaction" API was verified to be a real savepoint.
- [ ] Dual writes go through the outbox, and the publisher marks rows published only after acknowledgement.
- [ ] Event consumption is idempotent by a consumer-side event id.
- [ ] `synchronous_commit` (if relaxed) has a written durability statement, and the risk was accepted by the Owner.

## Related documents

| Document | Relationship |
|---|---|
| `skills/database-engineering/references/postgresql.md` | §3 the isolation table and what the engine guarantees; §2 bloat from long transactions |
| `skills/database-engineering/references/schema-design.md` | §4 constraints as the schema's assertions — the cheapest anomaly prevention |
| `skills/database-engineering/references/orm-patterns.md` | §4 transactions through the ORM, and verifying the savepoint semantics |
| `skills/database-engineering/references/redis.md` | §7 distributed locks — the same arbitration problem outside the database |
| `skills/backend/references/error-handling.md` | §4.5 multi-write operations are transactional or explicitly resumable |
| `skills/backend/references/api-design.md` | §6 idempotency — the key a retried transaction reuses |
| `skills/backend/references/background-jobs.md` | §3 idempotency, §7 partial failure and resumability |
| `skills/system-design/references/event-driven-architecture.md` | The outbox, CDC, and delivery guarantees in a wider topology |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.10 reliability — make operations idempotent where repeating them would be harmful |

## Failure modes

- **Two connections inside one "transaction"**, so the atomicity is a comment and the debit commits without the credit.
- **A helper that opens a second ORM session**, silently splitting the transaction in half.
- **Read Committed assumed to prevent phantoms**, so an invariant is broken by a concurrent insert.
- **Repeatable Read assumed to prevent write skew** — it is snapshot isolation, and snapshot isolation permits it.
- **A read-modify-write with a stale read**, so the lost update is silent and the invariant is gone.
- **`FOR UPDATE` in one of two code paths** that touch the same invariant, so the path without it violates it.
- **Locks taken in caller-supplied order**, so a deadlock is a matter of which request arrives first.
- **A deadlock treated as an operational event** and retried forever, with the lock order never fixed.
- **A 3-second provider call inside a transaction**, holding row locks and blocking every other writer.
- **A transaction spanning a user interaction**, so a browser tab open for an hour holds the lock.
- **An ORM "nested transaction" that silently opened a second connection**, so the rollback did not roll back.
- **A savepoint treated as isolation** — a rollback to it happens inside a transaction that can still be rolled back entirely.
- **A dual write** to the database and the broker, with the publisher marking rows published before the broker acknowledged.
- **An event consumed twice** because the consumer had no deduplication key.
- **`synchronous_commit = off` for throughput**, with no statement of what a crash loses and no Owner approval.