# Distributed Systems

Distribution is not a capability. It is a set of guarantees you give up and a set of costs you accept. This reference states the costs first and the benefits last, because that is the order in which the decision must be made.

The rule that governs everything here: **distribution must be justified by a stated need — scaling, isolation of failure, deployability, or ownership — and none of those are given.** If none can be named, do not distribute.

## 1. What distribution costs, before any benefit

Four facts, each with consequences you pay forever.

### The network is unreliable

A local call either happens or the process crashes. A network call can also be **slow** — slow enough that the caller has already given up — and it can **succeed without a response**, so the caller cannot tell.

Consequences, all of which you now own:

| Consequence | What it costs |
|---|---|
| **Timeouts** | Every call needs one, and a timeout is a decision about what the user sees |
| **Retries** | A retry on a non-idempotent operation is a duplicate. Idempotency must be *designed in*, not assumed |
| **Backpressure** | A caller that retries harder when a callee is failing amplifies the outage |
| **Circuit breakers** | A dependency that is down need not be called, and detecting that is more state |
| **Partial failure detection** | "The API is up" and "the API's dependency is up" are two facts, and neither implies the other |

### Partial failure is normal

In a single process, failure is binary: it crashed or it did not. Across a network, **some things work and others do not, simultaneously and partially.** A service can be up but its database unreachable; a message can be delivered twice; a response can be lost after the write committed.

**The design consequence:** every distributed interaction needs a stated behaviour for the partial case. *What does the caller do when the request never returns but the operation may have happened?* If the answer is not written down, it has not been designed.

### Time is unavailable

There is no global now. Clocks disagree; they drift; they can be set backwards. A `created_at` timestamp from another machine is a **claim**, not a fact.

Consequences:

| You cannot rely on | Because |
|---|---|
| Timestamps to order events across machines | Clock skew makes "later" ambiguous |
| A distributed lock based on wall-clock time | A node whose clock ran fast releases a lock that is still held |
| Monotonic ordering from arrival time | Messages arrive out of order by design |
| A timeout that is reliable | The timeout expires on the caller's clock, which disagrees with the callee's |

**What replaces time:** logical clocks, version numbers, database sequence values, or an explicit ordering decision made by one authority. These are the tools; wall-clock timestamps are for display and for approximate diagnosis.

### Now you have a network to debug

An outage in a monolith has one log. An outage across four services has four logs, four deployment states, and no single place where the request was.

**This is the operational cost that is most often omitted from the decision.** It is paid by whoever is on call, every time. Distributed tracing, correlation IDs, structured logging, and metrics become *requirements* rather than nice-to-haves — and each of those is another system to build and operate.

## 2. The two-generals problem in practice

Two armies must attack simultaneously, and they can only communicate by messenger through a valley held by the enemy. No message is guaranteed to arrive, and no acknowledgement is guaranteed to arrive either.

**The result, which is a proof, not a limitation:** there is no finite sequence of messages that lets both sides be certain. Someone must eventually act on an assumption.

**What it means for a system:**

- Two parties cannot reach guaranteed agreement over a lossy channel. Someone commits to acting on incomplete knowledge.
- **The engineering answer is not to solve it. It is to decide who acts, and make the action idempotent.**
- In practice: the *client* is the general who acts. The client sends, does not wait for certainty, and the operation is designed so that repetition is harmless.

The practical form is a **timeout plus an idempotency key**, not a handshake:

```
Client:  POST /orders  (Idempotency-Key: 8f3a)
         ... 30s ...
         no response → the request timed out; the order may or may not exist
Client:  GET /orders/8f3a        ← does this key have a result?
Server:  200, the order          → done, no duplicate
Client:  re-POST /orders (Idempotency-Key: 8f3a)
Server:  200, the SAME order     → done, no duplicate
```

The key makes the retry safe, which converts an unsolvable problem into a solved one. That is the whole technique: **accept the uncertainty, make the action idempotent, make the queryable result the resolution.**

## 3. Retries, timeouts, and idempotency

Three mechanisms that must be designed together. Each one alone makes things worse.

| Mechanism | Rule |
|---|---|
| **Timeout** | Every outbound call has one, set from the caller's own latency budget, not from the callee's default. A call with no timeout is a call that hangs forever |
| **Retry** | Only on a **retryable** failure — a network error, a timeout, a 5xx, a 429. Never on a 4xx that indicates a rejected request, and never on an operation that has already had an effect |
| **Idempotency** | A repeated operation produces the same result as a single one. This is what makes a retry safe, and it must be *designed in* |

**Idempotency, mechanically:**

```ts
// The key is the caller's, not the server's. The check and the write are atomic.
async function createOrder(key: string, input: OrderInput) {
  return db.transaction(async (tx) => {
    const existing = await tx.findOne("orders", { idempotency_key: key });
    if (existing) return existing;             // replay: same result, no duplicate

    const order = await tx.insert("orders", { ...input, idempotency_key: key });
    await tx.insert("outbox", { event: "order.created", order_id: order.id });
    return order;
  });
}
```

Two properties make this correct: **the check and the insert share a transaction** (otherwise a race produces two orders), and **the key comes from the caller** (otherwise a genuine second order looks like a retry).

**Retries make an outage worse without backoff.** N clients each retrying at 1s intervals against a struggling service is N requests a second added to a service that cannot keep up. Use exponential backoff with jitter, and cap the attempts.

**Retries without a budget amplify.** A caller that retries harder when a callee is slow is the mechanism by which a small failure becomes an outage. Bound the total retry work.

## 4. Backpressure

> **Backpressure is the mechanism by which a system refuses work it cannot do, instead of accepting it and failing later.**

A queue with no backpressure grows until the disk fills. An HTTP server with no concurrency limit accepts every connection and dies when the process runs out of memory. A request path with no timeout blocks until every downstream call times out.

| Level | The mechanism |
|---|---|
| **In-process** | A bounded worker pool; a semaphore around the operation |
| **Queue** | A bounded queue that rejects or blocks on a full producer, rather than growing |
| **Database** | A connection pool with a timeout; a bounded transaction scope |
| **Client-facing** | A 429 or a 503 with a `Retry-After`, which tells the caller to back off rather than to hammer |

**The design rule:** every asynchronous step has a stated behaviour for "the consumer cannot keep up". Reject, block, or shed load — chosen, not defaulted. An unbounded queue is a deferred outage.

## 5. Circuit breakers

A circuit breaker stops calling a dependency that has been failing, so that:

- The caller fails fast instead of holding a request open for the timeout.
- The failing dependency is not further loaded by retries.
- The rest of the system keeps working.

| State | Behaviour |
|---|---|
| **Closed** | Calls pass through. Failures are counted |
| **Open** | Calls fail immediately, without trying. After a cooldown, one call is let through |
| **Half-open** | A single trial call. Success → closed. Failure → open, cooldown extended |

**When it earns its keep:** a dependency that fails, a caller whose latency budget is real, and a system whose continued operation does not require the dependency. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 is explicit: do not add retry, fallback, or circuit-breaker logic unless the dependency is one that fails **and** you have defined the failure behaviour. A breaker around a dependency that has never failed is a circuit that never opens and code nobody has tested.

## 6. Consistency models, and what "eventual" requires

| Model | What a read returns | Cost |
|---|---|---|
| **Strong / linearizable** | The latest committed write, always | Coordination cost; every write is a consensus step |
| **Sequential** | Writes appear in an order consistent with some real order; concurrent reads may differ | Weaker than linearizable, still costly |
| **Causal** | Reads respect causality; concurrent events may be seen in any order | Cheaper; requires tracking causality |
| **Eventual** | Reads may return an older value until convergence | Cheapest; requires a decision about what the user sees |

> **"Eventual" is not a description of a system. It is a decision about what the user sees while it converges.**

The questions that decision requires answers to:

| Question | Why it matters |
|---|---|
| Which reads may be stale, and by how long? | A user reading their own write must not see the old value |
| Does a user's read see their own write? | "Read-your-writes" is the one property users notice, and the one they refuse to accept the absence of |
| What does the interface show during convergence? | A spinner, a stale badge, a "saving..." label — chosen, not defaulted |
| How is convergence detected? | Without a check, "eventually" has no end |
| What happens on conflict? | Two writers, one record, one winner — chosen now, not discovered |

**The rule:** if a write's effect is visible to its own author on the next read, the read path must guarantee it. That usually means reading from the leader for the author's own session, or an explicit session-level ordering rule — a design decision, not a platform default.

## 7. CAP, reframed honestly

The popular summary — "pick two of consistency, availability, partition tolerance" — is wrong in a way that matters. **Partition tolerance is not a choice.** A network partition is a *failure mode*, and any system that runs across a network will experience one. So the real question is only:

> **When the network partitions, do you refuse requests (choose consistency) or do you answer with data that may be stale or contradictory (choose availability)?**

**That is the entire decision, and it is made per operation, not per system.**

| Operation type | The usual answer |
|---|---|
| A read of the author's own recent write | Consistency — refuse, or read from the leader |
| A read of data that is not time-critical | Availability — a stale value is fine |
| A write that must not be duplicated | Consistency — refuse rather than duplicate |
| A write that can be reconciled later | Availability — queue it, converge, decide the winner explicitly |
| Inventory, balances, permissions | Consistency. A wrong answer here is a defect, not a latency |

**The honest reframing:** CAP is a tool for locating the question, not for answering it. Answer it per operation, write the answer down, and design the display for the case where the choice was availability.

## 8. Isolating failure: bulkheads and graceful degradation

| Technique | What it does |
|---|---|
| **Timeout** | Bounds how long one dependency can hold a request |
| **Circuit breaker** | Stops calling a dependency that is already failing |
| **Bulkhead** | Separates resource pools so one dependency's saturation cannot consume another's |
| **Graceful degradation** | A defined reduced-functionality mode, with the degradation visible |
| **Fallback** | A cheaper answer when the primary fails — only when the cheaper answer is genuinely correct |

**Fallbacks are dangerous when silent.** A service that returns cached data when the authoritative source fails has answered with data of unknown age. Show the degradation, or it is a lie told with a 200.

## 9. The operational cost, stated plainly

| You now have | Paid by |
|---|---|
| A network to debug when something fails | Every on-call engineer |
| A correlation-id scheme so a request can be traced | The design, before the first incident |
| Metrics per hop, or a failure that is invisible | Ops, on the first undiagnosed outage |
| A versioned contract per boundary | Every change |
| Two deployment pipelines instead of one | Every release |
| A data-consistency question where a transaction used to be | Every feature touching two services |

**The final rule, and it is the point of this reference:**

> **Distribution is justified by a stated need — scaling, isolation of failure, deployability, or ownership. If none can be named in a sentence that survives scrutiny, the correct architecture is a single process.**

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3's prohibition is exact: do not add a service boundary or a new process *unless there is a stated reason it cannot be a module — deployability, scaling profile, isolation of failure, or team ownership.*

## 10. Related documents

| Document | Relationship |
|---|---|
| `references/modular-monoliths.md` | The default shape, and the extraction path when a need appears |
| `references/microservices.md` | The honest case and the honest cost |
| `references/event-driven-architecture.md` | The outbox, eventual consistency in practice, idempotency, DLQs |
| `references/queues-and-messaging.md` | Delivery guarantees, ordering, visibility timeouts, backpressure |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.10, §3 | Reliability design; the prohibition on speculative boundaries |
| `RULEBOOK/DECISION-MAKING.md` §5 | Record the consistency choice and the rejected alternatives |

## Failure modes

- **A synchronous call with no timeout.**
- **A retry on a non-idempotent operation**, producing duplicates under exactly the failure it was meant to handle.
- **A retry with no backoff**, amplifying an outage.
- **A circuit breaker around a dependency that has never failed.**
- **"It's eventually consistent"** with no answer to "what does the user see while it converges".
- **A user's own write invisible on their next read.**
- **Wall-clock timestamps used to order events across machines.**
- **An unbounded queue**, which is a deferred outage.
- **CAP quoted as "pick two"**, when partition tolerance was never a choice.
- **A silent fallback** that answers with data of unknown age and a 200.
- **Distribution added for a scale that does not exist**, and the network to debug purchased along with it.
- **A design that cannot be explained without the word "eventually".**