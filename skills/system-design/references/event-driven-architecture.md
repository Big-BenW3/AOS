# Event-Driven Architecture

Events are a way to let work that does not need to happen now happen later, and to let components that do not need to know about each other react to what happened.

They are also the fastest way to introduce a consistency problem, an ordering assumption, and a broker you must operate. This reference covers when an event is right, when a synchronous call is simply correct, and how to make an event-driven design actually hold together.

## 1. Events, commands, and messages

Three different things, routinely conflated.

| | Command | Event | Message |
|---|---|---|---|
| **Tense** | Imperative: "do this" | Past: "this happened" | Transport wrapper |
| **Addressed to** | One specific recipient | Anyone interested | One queue or topic |
| **Expected effect** | One, defined | Zero or more, unknown at publish time | Delivery of the enclosed payload |
| **Naming** | `chargeCard`, `sendInvitation` | `CardCharged`, `InvitationSent` | — |
| **Failure of the handler** | The command failed | The handler failed; the event happened | The delivery failed |

The distinction is not pedantry. **An event decouples the publisher from the consequences**, which is its entire value and its entire hazard: the publisher does not know how many consumers exist, whether any are up, or what they will do.

**Name events in the past tense and in the domain's vocabulary.** `OrderSubmitted` is an event; `createOrder` is a command; `order_queue_message` is a message. A command published to a topic is a failure of decoupling — the publisher still assumes a specific recipient.

## 2. The outbox, and atomicity

> **A database write and its event are atomic, or they are not atomic at all.**

The bug this prevents:

```ts
// WRONG: two operations, no atomicity.
await db.insert("orders", order);            // 1. succeeds
await broker.publish("order.created", order); // 2. fails?
// The order exists. The event never happened. The consumer never ran. Nobody knows.
```

And the mirror image, which is worse because it is silent:

```ts
await db.insert("orders", order);
await broker.publish("order.created", order);
// if the process dies between the two, the same inconsistency exists and nothing logged it
```

**The outbox pattern.** The event is written as a row in the same transaction as the business change. A separate process reads the outbox table and publishes.

```sql
BEGIN;
  INSERT INTO orders (id, customer_id, total, status)
    VALUES ($1, $2, $3, 'submitted');
  INSERT INTO outbox (id, aggregate_type, aggregate_id, type, payload)
    VALUES ($4, 'order', $1, 'order.created', $5::jsonb);
COMMIT;
```

The publisher then relays:

```ts
// Reads unpublished rows, publishes them, marks them published. At-least-once.
async function drainOutbox(batch = 100) {
  const rows = await db.query(
    "SELECT id, type, payload FROM outbox WHERE published_at IS NULL ORDER BY id LIMIT $1",
    [batch]);

  for (const row of rows) {
    await broker.publish(row.type, row.payload);
    await db.query("UPDATE outbox SET published_at = now() WHERE id = $1", [row.id]);
  }
}
```

Three properties make this correct:

| Property | Why |
|---|---|
| **The write and the insert are in one transaction** | Either both happen or neither does. No gap |
| **Publishing is idempotent per row** | A crash after `publish` and before the update publishes the same event twice. Consumers must tolerate it |
| **The relay is retried forever** | The outbox is the source of truth for what has been emitted. A broker outage delays delivery; it does not lose it |

**The alternative** — a transaction log tailer (Debezium), or a database trigger — trades the relay process for infrastructure. The outbox is the version that needs nothing but the database you already have.

## 3. Eventual consistency, and what the user sees

`distributed-systems.md` §6 is the authority. The event-specific questions:

| Question | The event-driven answer |
|---|---|
| What does the publisher see immediately? | Its own write, from its own transaction — read-your-writes must be honoured for the author |
| What does a *different* user see? | Whatever the consumer has processed. May be stale. State the staleness tolerance |
| What happens if the consumer is down? | The event waits. The user's view lags. The interface must not imply it is current |
| How is the lag observed? | A timestamp or a "processing" marker — not a silent wait |
| What if the consumer fails permanently? | A dead-letter queue and an alert (`§6`). Otherwise the divergence is permanent and invisible |

**The design rule:** for each projection a consumer maintains, state how stale it may be and what the user sees at that staleness. A notification badge that is 30 seconds behind is fine; a notification badge with no bound is a lie.

## 4. Idempotency and ordering

### Idempotency

Delivery is **at-least-once** in every real broker. Duplicates are not an error condition; they are a normal Tuesday.

```ts
// The consumer's idempotency key is the event's, not its own.
async function handleOrderCreated(event: OrderCreatedEvent) {
  return db.transaction(async (tx) => {
    const seen = await tx.findOne("processed_events", { event_id: event.id });
    if (seen) return;                       // duplicate: no effect
    await tx.insert("processed_events", { event_id: event.id });
    await tx.insert("notifications", { ... });
  });
}
```

Two properties: **the check and the effect share a transaction** (otherwise a redelivery racing with itself produces two), and **the key is the publisher's event ID** (so a legitimate second event with a different ID still lands).

### Ordering

> **Queues rarely preserve order, and they never preserve it globally. Design so you do not depend on it.**

Ordering is guaranteed only per partition in most brokers, and only for messages published to the same key. A consumer group with three consumers will process events in any order.

**The design responses, in order of preference:**

1. **Make the handler order-independent.** Each event carries the full state of what it describes, not a delta. `"quantity changed to 4"` beats `"quantity incremented by 1"` — a redelivery of the first is harmless, a redelivery or reordering of the second is a corruption.
2. **Make the handler convergent.** A projection recomputed from the event log reaches the same state regardless of order.
3. **Partition by entity, and accept per-entity ordering.** `hash(order_id)` guarantees two events for the same order are consumed in order. It guarantees nothing across orders — and that is usually enough.
4. **Carry a version or a timestamp, and reject out-of-order events explicitly.** Requires a monotonic sequence, not a wall clock (`distributed-systems.md` §1).

**The prohibited design:** an event that means "increment", or a handler that assumes the previous event was already applied. Both produce silent data corruption under exactly the conditions the system was built to survive.

## 5. Schema evolution in events

Events are a distributed contract, and a changed event is a deployed change across every consumer at once.

| Rule | Why |
|---|---|
| **Add fields, never remove them** | A consumer on the new schema reading an old message sees the default; a consumer on the old schema reading a new message with a missing field breaks |
| **Never reuse a field with a new meaning** | An old event and a new event with the same field name and different semantics are indistinguishable |
| **Version the event type when the shape changes incompatibly** | `order.created.v2`, with both versions published during the transition |
| **Consumers tolerate unknown fields** | Additive changes happen; a strict consumer turns a compatibility change into an outage |
| **The publisher's payload is the whole state, not a delta** | It removes an entire class of ordering dependency (`§4`) |
| **Validate on both sides** | The publisher validates what it emits; the consumer validates what it receives. Neither trusts the other |

`PROBLEM-SOLVING.md` §5 applies: a claim about a broker's evolution behaviour is verified against the pinned version's documentation or it is labelled an assumption. Broker schemas, registry behaviour, and compatibility modes all vary by version and by configuration.

## 6. Replay, reprocessing, and dead-letter queues

**Replay** is rebuilding a projection by re-reading the event log. It is the single strongest argument for an event-driven design: a bug in a consumer is fixed by fixing the code and replaying, rather than by hand-repairing data.

**Requirements for replay to work:**

| Requirement | Why |
|---|---|
| The event log is retained, not just the current projection | Without the log there is nothing to replay |
| Events carry the full state, not deltas | Replaying a delta stream against a fresh projection does not converge |
| Consumers are idempotent | Replaying re-delivers everything |
| The projection can be rebuilt in place or in parallel | A rebuild that blocks reads is not a replay, it is an outage |

**Dead-letter queues.** A message that cannot be processed must not be dropped and must not block the queue.

| Property | Requirement |
|---|---|
| The DLQ is durable and inspectable | It is a work item, not a log |
| Each entry carries the original message and the failure reason | Otherwise it cannot be diagnosed |
| Reprocessing is an explicit, tested operation | Not a script someone wrote at 2am |
| DLQ depth is monitored | A growing DLQ is a bug that has been made invisible |
| A poison message is bounded | A message that fails forever is removed from the main queue after N attempts, not retried forever |

A queue with no DLQ is a queue where one bad message stops all traffic, and the only fix is to stop the consumer and read the logs.

## 7. When a synchronous call is simply correct

An event is not a general-purpose improvement. It is a specific trade.

| Use an event when | Use a synchronous call when |
|---|---|
| The work does not need to happen before the response is returned | The caller needs the result to continue |
| There are, or will be, multiple unrelated consumers | There is exactly one consumer |
| The reaction should survive the publisher's restart | The caller is the only thing that cares |
| Spiky or slow work must not block the request | The work is fast and bounded |
| The publisher should not know who reacts | The reaction is the publisher's own concern |
| You need replayable history of what happened | You need a result now |

**The most common misuse:** turning a synchronous operation into an event because the operation is slow. The user still waits — they now wait for a job queue, a consumer, and a poll, with more failure modes and no latency improvement. **Fix the slow operation.** `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3: do not add a queue or an event bus unless the work is genuinely asynchronous or the caller cannot tolerate the latency or failure. "We want to return a 202 immediately" is a real reason; "the endpoint is slow" is a performance defect.

**The second most common misuse:** an event used as a function call. A publisher that emits `"do this"`, with exactly one consumer, and that knows which consumer it is, is paying the decoupling cost for none of the benefit and gaining none of the resilience.

## 8. The operational cost of a broker

| Cost | Detail |
|---|---|
| **A system to run** | Kafka, RabbitMQ, or SQS — each is a deployment, an upgrade path, a monitoring surface, and an on-call obligation |
| **A security surface** | TLS, authentication, authorization per topic, network policy |
| **A schema registry** (if used) | Another system, another compatibility policy |
| **Retention policy** | Event logs grow forever unless retention is defined and enforced |
| **Consumer group management** | Rebalancing, lag monitoring, and stuck partitions are operational work |
| **Ordering caveats** | Partition-key choice is a design decision with correctness consequences |
| **A new failure mode** | The broker being down is now a failure mode of every publish |

**The rule:** the broker choice is an operational commitment, and it is a Level 3 decision ("a new operational dependency the team must run", `RULEBOOK/CORE.md` §4.2). **Running Kafka is a job.** A database-backed outbox and a job table cover the majority of asynchronous work with none of it.

## 9. Related documents

| Document | Relationship |
|---|---|
| `references/distributed-systems.md` §1–3 | The costs every hop introduces; the two-generals problem; retries and idempotency |
| `references/queues-and-messaging.md` | Delivery guarantees, visibility timeouts, poison messages, backpressure |
| `references/caching.md` | A projection maintained by an event consumer is a derived view with a staleness tolerance |
| `references/database-design.md` §3 | Source of truth versus projection — the consistency question this reference makes concrete |
| `skills/backend/references/background-jobs.md` | The job-runner mechanics the outbox relay and a consumer are built on: in-process schedulers, cron, retry policies, concurrency bounds |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 | "A queue, event bus, or background job — unless the work is genuinely asynchronous" |
| `RULEBOOK/DECISION-MAKING.md` §5 | Record the consistency model and the broker choice |

## Failure modes

- **Publish-after-commit** — a database write and its event in two transactions.
- **A delta event** (`quantity incremented`) that corrupts under reordering.
- **A consumer that assumes ordering.**
- **A consumer that is not idempotent**, so a redelivery duplicates the effect.
- **A field reused with a new meaning.**
- **An event named as a command**, or published to exactly one consumer.
- **An event added because an endpoint is slow**, adding a queue without adding asynchrony.
- **No dead-letter queue**, so one bad message stops all traffic.
- **No DLQ monitoring**, so the divergence is invisible.
- **Retention undefined**, so the event log fills the disk.
- **A broker adopted before the outbox and job table were tried.**
- **A replay attempted on a delta stream**, producing a different state than the original.