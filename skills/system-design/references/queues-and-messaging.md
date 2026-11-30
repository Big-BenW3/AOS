# Queues and Messaging

A queue is a dependency that must justify itself. It buys asynchrony and decoupling at the price of a broker to operate, a consistency question, and a delivery guarantee that is weaker than it appears.

This reference covers what each delivery guarantee actually means, why ordering is rarely preserved, consumer groups, poison messages and dead-lettering, visibility timeouts, the outbox, backpressure, and the broker choice as an operational commitment.

## 1. A queue is a dependency that must justify itself

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 is explicit: do not add a queue, event bus, or background job unless **the work is genuinely asynchronous, or the caller cannot tolerate the latency or failure.**

| The reason is real when | The reason is not real when |
|---|---|
| The work does not need to happen before the response returns | The caller is actually waiting for the result |
| The work is slow and the caller has a latency budget | The work is slow and should be fixed |
| The work fails and the caller must not fail with it | The caller can handle the failure directly |
| The work is spiky and must be smoothed | The volume is steady and small |
| Multiple unrelated consumers react | There is exactly one consumer |

**The first test, before any broker question:** can a database-backed job table and a scheduled worker do this? For the overwhelming majority of asynchronous work the answer is yes, and it requires nothing you do not already operate (`event-driven-architecture.md` §2, `§8`).

## 2. Delivery guarantees, and the consequence

Three guarantees, and each has a consequence you must design for.

| Guarantee | What it means | Consequence |
|---|---|---|
| **At-most-once** | A message is delivered once, or never. No redelivery on failure | Loss is possible. Only acceptable for work where losing one item is tolerable |
| **At-least-once** | A message is delivered at least once. Redelivery on failure, timeout, or restart | **Duplicates are guaranteed.** The consumer must be idempotent |
| **Exactly-once** | Each message takes effect exactly once | Effectively implementable only as at-least-once delivery plus idempotent **processing**. The message is still delivered twice |

**The practical reality: every serious broker offers at-least-once. Therefore every consumer must be idempotent.** That is not a caveat; it is the design.

```ts
// The consumer's idempotency key is the producer's message ID.
async function handle(message: Message) {
  return db.transaction(async (tx) => {
    const seen = await tx.findOne("processed_messages", { message_id: message.id });
    if (seen) return;                            // duplicate: no effect
    await tx.insert("processed_messages", { message_id: message.id });
    await applyEffect(message.payload);          // the actual work
  });
}
```

Two properties: the check and the effect share a transaction, and the key is the producer's so a genuine second message still lands. **A consumer that assumes exactly-once is a consumer that will duplicate effects under the first timeout.**

**Never** build "exactly-once" by suppressing errors. If a consumer fails after applying an effect but before acknowledging, and the broker then redelivers, the effect happens twice — suppressing the error hides the defect rather than preventing it.

## 3. Ordering and partitioning

> **Queues rarely preserve order, and they never preserve it globally.**

| Broker model | What is guaranteed |
|---|---|
| A single-queue, single-consumer FIFO broker (RabbitMQ, SQS FIFO with a message group) | Order is preserved **only** while there is one consumer. A second consumer, or a redelivery, breaks it |
| A partitioned log (Kafka) | Order is preserved **per partition**, and only for messages published with the same partition key |
| Any queue with visibility timeouts and retries | A message can be redelivered after a message published later, so ordering across the retry is broken |

**The design responses, in order of preference:**

1. **Full-state messages, not deltas.** `"quantity is 4"` beats `"increment quantity by 1"`. A redelivery or reordering of the first is harmless; of the second, it is corruption.
2. **Order-independent handlers.** The handler's effect does not depend on which message arrived first.
3. **Partition by entity.** `hash(entity_id)` guarantees per-entity ordering if the broker guarantees per-partition ordering. It guarantees nothing across entities, which is usually fine.
4. **Reject out-of-order explicitly.** Carry a version, check it, reject a stale one. Requires a monotonic sequence, not a wall clock (`distributed-systems.md` §1).

**The prohibited design:** a delta message, or a handler that assumes the previous message was applied. Both silently corrupt data under the conditions the queue exists to handle.

## 4. Consumer groups and scaling

A consumer group is a set of consumers sharing a queue's work.

| Property | Mechanism |
|---|---|
| **Work distribution** | Each message goes to exactly one consumer in the group |
| **Rebalancing** | Adding or removing a consumer reassigns ownership. During a rebalance, messages may be redelivered — another reason consumers must be idempotent |
| **Throughput scaling** | Concurrency is limited by the partition count in a partitioned model. Beyond the partition count, extra consumers idle |
| **Ordering** | Per-partition (or per-message-group) ordering is only maintained within a single consumer's ownership |
| **Failure detection** | A dead consumer is detected by heartbeat or lease expiry, and its messages are reassigned |

**Two consequences:** adding consumers past the partition count buys nothing, and every rebalance is a duplicate-delivery event. Both are reasons to size the partition count deliberately rather than discover it.

## 5. Poison messages and dead-lettering

A **poison message** is one that can never be processed successfully — a malformed payload, a value that fails an invariant, a bug in the handler that a retry cannot fix.

**Without a dead-letter queue, a poison message is a dead consumer.** The message redelivers forever, the consumer never acknowledges, and the queue stops moving. Nothing alerts.

| Requirement | Why |
|---|---|
| **A retry limit with a DLQ** | After N attempts, the message is moved to the DLQ instead of retried forever |
| **The DLQ entry carries the original message and the failure reason** | Otherwise the message cannot be diagnosed |
| **The DLQ is durable and inspectable** | It is a work item, not a log |
| **DLQ depth is monitored** | A growing DLQ is a bug that has been made invisible |
| **Reprocessing is an explicit, tested operation** | Not an ad-hoc script at 2am |
| **The main queue is unblocked** | The whole point |

**The retry policy itself is a decision:** retry a transient failure (a timeout, a 503) immediately or with backoff; retry a permanent failure (a validation error) not at all. Retrying a deterministic failure forever converts a bug into an outage.

## 6. Visibility timeouts and duplicate processing

**The visibility timeout** (SQS, and conceptually present in other brokers) is the period after delivery in which a message is invisible to other consumers. It is the mechanism by which a consumer that crashes without acknowledging gets its message redelivered.

| Failure mode | Mechanism |
|---|---|
| **A duplicate** | The consumer processes the message but crashes before acknowledging. After the timeout the message is redelivered. Idempotency handles it |
| **A second duplicate** | The processing takes longer than the timeout. Another consumer takes the same message while the first is still working. Idempotency handles it — and the two concurrent attempts must not corrupt each other, which the transaction in `§2` guarantees |
| **A lost message** | The consumer acknowledges before processing, or the visibility timeout is longer than the outage the consumer experiences. Then the message is neither processed nor redelivered |

**The rule:** set the timeout to longer than the worst-case processing time, and **acknowledge only after the effect is committed** — never before, and never in a `finally` that runs on error.

```ts
// WRONG: acknowledged regardless of outcome
try {
  await process(message);
  await ack(message);
} catch (err) {
  log(err);                       // message acknowledged, effect lost, nothing retries
}

// RIGHT: acknowledged only after the effect is durable
await process(message);           // commits, or throws
await ack(message);               // only reached on success
```

## 7. The outbox pattern

Covered in detail in `event-driven-architecture.md` §2. The queue-specific statement:

> **Publish to the queue from the same transaction as the database write, or the write and the message can disagree.**

The outbox table is written inside the business transaction. A relay process reads it and publishes. This is the only structure that avoids both "the write happened and the message did not" and "the message happened and the write did not", and it requires no infrastructure beyond the database already in use.

## 8. Backpressure

A queue with no backpressure grows until the disk fills. **The queue's behaviour when the consumer cannot keep up is a design decision.**

| Response | Mechanism | Use when |
|---|---|---|
| **Reject** | The producer gets a 429/503 and must back off | The work is droppable or retryable, and latency matters |
| **Block** | The producer waits for capacity | The work must not be lost, and the caller can wait |
| **Shed load** | Drop low-priority messages, keep high-priority | There is a priority dimension |
| **Unbounded queue** | Grow indefinitely | **Never.** It is a deferred outage |
| **Scale consumers** | More consumers, within the partition limit | The throughput requirement is real |

**Every asynchronous step needs a stated behaviour for "the consumer cannot keep up."** Chosen, not defaulted. An unbounded queue is a deferred outage that will surface as a full disk at 3am.

## 9. The broker choice is an operational commitment

| Broker class | What it is really good at | What running it costs |
|---|---|---|
| **A database job table** | Moderate volume, no extra system, transactional correctness with the outbox | Polling, and no native fan-out to multiple consumers |
| **Redis (as a queue)** | Simple, fast, low latency | Persistence is a configuration decision; the queue is ephemeral by default. Redis is not a queue by design |
| **RabbitMQ** | Flexible routing, per-message acknowledgements, mature operational tooling | A broker to run, with queues, exchanges, and bindings to reason about |
| **SQS / a managed queue** | No broker to operate, visibility timeouts built in | A vendor dependency, per-message cost, and the visibility-timeout semantics above |
| **Kafka** | High-volume, durable, replayable, multi-consumer event streaming | **A database class of operational burden.** Partition management, retention, lag monitoring, and a JVM/pod footprint |

**The rule:** the broker is a level 3 decision — "a new operational dependency the team must run" (`RULEBOOK/CORE.md` §4.2). **Running Kafka is a job.** It is not a library you depend on; it is a system you operate, with an on-call obligation attached.

**And the ordering of consideration, which is the whole point of this reference:**

1. Does the caller actually need to not wait? If no, do the work synchronously.
2. Can a job table and a scheduled worker do it? If yes, do that.
3. Does it need durable, multi-consumer, replayable event streaming at volume? Then evaluate a broker — as a Level 3 decision, with the operational cost stated.

Most requirements stop at step 2. A team that reaches step 3 has usually already accepted an operational commitment it did not need to accept.

## 10. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 | "A queue, event bus, or background job — unless the work is genuinely asynchronous, or the caller cannot tolerate the latency or failure" |
| `references/event-driven-architecture.md` §2 | The outbox in full; schema evolution; replay and DLQs |
| `references/distributed-systems.md` §1–3 | The costs every hop introduces; the two-generals problem; idempotency |
| `references/caching.md` | A queue and a cache are different answers to the same "expensive repeated read" |
| `references/database-design.md` §3 | Source of truth versus projection; a job table is state, and state needs a schema |
| `skills/backend/references/background-jobs.md` | The job-runner mechanics: in-process schedulers, cron, retry policies, concurrency bounds — the implementation of the "job table first" path in §1 |
| `skills/database-engineering/references/redis.md` | What Redis is for and not for: persistence, durability, and why it is a cache, a rate limiter, and a short-lived lock rather than a queue |
| `RULEBOOK/DECISION-MAKING.md` §5 | Record the delivery guarantee, the retry policy, and the broker choice |

## Failure modes

- **A queue added because an endpoint is slow**, adding a queue without adding asynchrony.
- **A consumer that assumes exactly-once**, so the first timeout duplicates an effect.
- **A delta message** that corrupts under reordering or redelivery.
- **A visibility timeout shorter than the worst-case processing time**, producing concurrent duplicates.
- **An acknowledgement in a `finally`**, so a failed message is dropped silently.
- **No dead-letter queue**, so one bad message stops all traffic.
- **No DLQ monitoring**, so the divergence is invisible.
- **An unbounded queue**, deferred as a full-disk outage.
- **A retry policy that retries a deterministic failure forever.**
- **Publish-after-commit**, so a write and its message can disagree.
- **Kafka adopted before a job table was evaluated.**
- **More consumers past the partition count**, buying nothing.
- **Redis used as a durable queue**, and the first restart proves it.