# Scalability

Scalability is not a property of a system. It is a property of a system **relative to a load**. This document covers where the cost actually is, what changes when it arrives, and the default answer to every capacity question: measure, find the bottleneck, and change that one thing.

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.11 frames the obligation: know where the cost is, do not optimize what is not hot, do not ignore what is.

## 1. Where the cost is

Before any scaling work, answer three questions with numbers:

1. **What is the unit of load?** Requests per second, jobs per minute, bytes per second, concurrent users — they are different problems and the highest-numbered one is usually not the binding constraint.
2. **Where does the time go?** Profile a real request end to end. The answer is almost never evenly distributed; it is one database query, one unbounded join, one synchronous external call, or one N+1 loop.
3. **What is the bottleneck?** A resource at 100% utilization while others idle. Everything else is upstream noise.

```text
Typical request timeline, measured:
  total 340 ms
    ├─ 4 ms    framework parse/validate
    ├─ 280 ms  SELECT orders JOIN items JOIN users JOIN addresses     ← the cost
    ├─ 30 ms   payment provider HTTPS call                             ← the risk
    ├─ 20 ms   serialization
    └─ 6 ms    everything else

The fix is the query, not the framework. Cache nothing until #2 changes.
```

**A profile is not optional.** Adding a cache to a system whose cost is an unindexed join produces a cache that holds stale copies of the wrong data, and the join is still there when the cache misses.

## 2. Horizontal versus vertical

| | Vertical (bigger machine) | Horizontal (more instances) |
|---|---|---|
| **Solves** | CPU, memory, single-process ceiling | Request throughput and availability |
| **Requires** | Nothing about the code | **Statelessness** — no instance holds the truth |
| **Fails at** | The biggest box money can buy | Shared state: local sessions, in-memory caches, single-writer assumptions |
| **Cheapest first step** | Yes — it is one change and one deploy | No — it is an architectural commitment |

**Vertical first, whenever it buys you the time you need.** Doubling a box is one change. Splitting a service is a topology you now operate forever (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.4).

**Horizontal scaling has one prerequisite: statelessness.** The moment one instance holds the truth — a session in memory, a local lock, a counter that must agree — adding instances creates a correctness problem rather than capacity.

## 3. Stateless services and session externalization

```ts
// Bad: the session lives in the process. Instance 2 cannot see it.
const sessions = new Map<string, Session>();        // restarts lose every login

// Good: the session lives in a store every instance can reach.
async function loadSession(token: string): Promise<Session | null> {
  const row = await sessionStore.get(sha256(token));   // Redis or Postgres
  if (!row || row.expiresAt < new Date()) return null;
  await sessionStore.refresh(sha256(token), IDLE_TIMEOUT);   // sliding window
  return row;
}
```

Externalize everything that must survive an instance boundary:

| Thing | Wrong place | Right place |
|---|---|---|
| Sessions | Process memory | Redis or Postgres, keyed by a hashed token (`authentication.md` §4) |
| Rate-limit counters | Process memory | A shared store, or per-instance with a stated, weaker guarantee |
| Scheduled work | `setInterval` in the web process | A single-instance scheduler or a durable queue (`background-jobs.md` §2) |
| Caches | Per-instance memory (unless stated) | Shared, or per-instance with the miss cost known |
| Distributed locks | A local mutex | A lock with a lease and a real TTL (`redis.md` §7) |

The corollary that catches people: **a "shared" cache that is actually per-instance is worse than no cache**, because the hit rate is divided by the instance count and the staleness window is the longest-lived copy's.

## 4. Connection pooling is the multiplier problem

The constraint nobody budgets for until it is 3am:

```text
8 instances × pool max 10 = 80 connections
+ 2 job workers × pool max 10 = 20
+ 1 migration runner × 1        = 1
+ 2 replicas of the reporting tool = 6
= 107 connections to a server whose max_connections is 100
```

The first 100 requests per instance are fine. Then the database starts refusing connections, the pool starts erroring, and the service looks like a database outage while the database looks healthy.

Four rules:

- **Size from the server's `max_connections`, not from how many requests the app can serve.** `PG`'s default is 100. A production server is often raised to 200–500. Neither is huge.
- **Count every process.** Web, workers, migrations, the admin tool, the cron job, the local development process.
- **Use `connectionTimeoutMillis`.** An exhausted pool without a timeout presents as requests that hang forever and a log that says nothing (`typescript-backends.md` §3.1).
- **Pool near the server.** `pgbouncer` in transaction mode (or your platform's pooler) turns N instances × M pool into one shared pool, and the application's own pooling becomes per-request churn. Transaction mode means no session state — no prepared statements, no `SET`, no advisory locks held across transactions. Verify against your driver's behaviour.

Details, including roles and least privilege, in `skills/database-engineering/references/postgresql.md` §8.

## 5. Read replicas

A read replica serves the reads that tolerate staleness. It is not a scaling knob so much as a routing decision.

- **Route only genuinely stale-tolerant reads.** Dashboards, search, exports, "list my things". A read-your-own-write — the row the user just saved — must go to the primary, or the user sees the save fail.
- **Replication lag is the whole cost.** Measure it, alert on it, and route by a watermark if you need read-your-writes: send to the primary until `pg_last_xact_replay_timestamp()` catches up.
- **Replicas do not help writes.** Only the primary takes writes. If writes are the bottleneck, a replica is a very expensive way to find that out.
- **Failover is not free.** Promoting a replica changes its identity; your routing needs to follow, and it needs to not promote a stale replica during a network partition.

## 6. Caching

Cache only a read that is **measured, repeated, and expensive**, whose invalidation you can reason about correctly (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3). The technique — cache-aside versus write-through, key design, invalidation correctness, stampede protection — lives in `skills/system-design/references/caching.md`.

The three questions before a cache:

1. **What is the measured miss cost?** A number, in milliseconds, on a real plan.
2. **What invalidates it?** If you cannot name the event, you have a TTL and that is a staleness budget you are granting silently.
3. **What does the cache do under a stampede?** A popular key expiring under load sends N concurrent requests to the origin. Use a lock, an early refresh, or a probabilistic expiry.

If the answer to #1 is "we think it is slow", measure first. A cache added to an unindexed query is a cache of a bug.

## 7. Partitioning as a last resort

Partitioning splits one table's data across several physical stores. It is the last tool, not the first, because it is irreversible in the way that matters — it changes every query, every join, every backup, and every connection string.

Exhaust in order:

1. **Indexes** — the majority of "we need to shard" cases are an unindexed scan (`skills/database-engineering/references/indexing.md`).
2. **Query shape** — an unbounded query with a missing `LIMIT` and a `COUNT(*)` is a defect, not a scale problem.
3. **Caching** — for measured, repeated, stale-tolerant reads.
4. **Read replicas** — for read throughput.
5. **Vertical scaling** — more memory, faster disks, a bigger box.
6. **Archival** — move cold rows out of the hot table. Most tables are 95% rows nobody reads.
7. **Partitioning** — when a single table is demonstrably too large to index, back up, or vacuum, and only then.

Two forms worth distinguishing: **declarative range or hash partitioning** (PostgreSQL 10+, within one database — same queries, different physical layout) and **application-level sharding** (across databases, chosen by the application, with cross-shard joins now impossible). The first is a physical change; the second is an architectural one and a Level 3 decision (`RULEBOOK/CORE.md` §4).

## 8. Rate limiting and load shedding

When demand exceeds capacity, something must refuse work. Decide what, deliberately, rather than letting it be decided by timeouts.

**Rate limiting** — per client, per endpoint, sized to the threat model (`RULEBOOK/SECURITY.md` §10). Authentication, expensive operations, and public endpoints. Return 429 with `Retry-After`, not a 503 with a stack trace.

**Load shedding** — when every resource is saturated, drop the cheap work to protect the expensive:

```ts
// Priority queue: shed the low-priority work when saturated
async function handleRequest(req: Request, priority: Priority) {
  if (priority === "low" && pool.isSaturated(0.9)) {
    metrics.increment("load_shed");
    return reply.code(503).send({
      code: "overloaded",
      message: "Service is busy. Retry shortly.",
      retryAfter: 30,
    });
  }
  return handle(req);
}
```

Rules:

- **Shed by priority, not by arrival order.** A health check and a login must outlive a background export.
- **Shed with a retryable status and a `Retry-After`**, so the client can back off rather than hammering.
- **Never shed the health check.** The load balancer needs it to decide whether you are alive, and a shed health check triggers a restart cascade.
- **A queue is not load shedding.** A queue accepts work faster than it completes and then falls behind. Watch its depth and age, and shed at the producer when depth crosses a threshold (`background-jobs.md` §6).

**Backpressure** — propagate congestion upstream instead of buffering it:

- Bound every queue and buffer. An unbounded queue is a memory leak with a name.
- Stop reading from the source when the consumer is full — let the client's TCP window close and let the upstream retry.
- For a stream, respect `drain`; for an async pipeline, use bounded channels and let the producer block (`typescript-backends.md` §4).
- Return 503 rather than accepting a request you will time out on. A timeout is worse than a refusal: the client does not know whether it happened.

## 9. Capacity measurement

State the capacity you have, or you cannot state the capacity you need.

```text
Current measured capacity:
  500 req/s at p99 < 200 ms, CPU 55%, DB pool 40% utilized
  Bottleneck: none — all resources idle at current load

Headroom first-binding resource: the connection pool at ~1250 req/s
Next: CPU at ~2000 req/s

Cost of the next unit of load: nothing until 1250 req/s, then 8 more instances
  × pool 10 = 80 more connections, or pgbouncer.
```

The measurements that matter, and the ones to record:

| Metric | Why |
|---|---|
| Requests/sec and p99 latency | The headline; p99 is what users feel, not the average |
| Resource utilization at that load | CPU, memory, pool, disk, network — the first one to hit 100% is the bottleneck |
| Timeout and 5xx rate | The front-line symptom of saturation |
| Queue depth and age | Work arriving faster than it completes (`background-jobs.md`) |
| Replication lag | What a read replica is actually costing |
| Error budget burn | Saturation is a reliability question, not just a throughput one |

Load-test with a realistic **shape**, not just a rate: the read/write mix, the concurrency, the payload sizes, the burst profile. A uniform load test that finds nothing while production bursts every hour has tested the wrong system.

## 10. The anti-pattern

> **Never add Redis, Kafka, a microservice, or a cache before you can name the bottleneck it addresses.**

```text
Symptoms presented: "the site is slow."

The pattern:
  1. Add Redis                            → no change (the cost was an N+1 in a query)
  2. Move the search to Elasticsearch     → no change
  3. Split the monolith into 6 services   → 6× the deploys, 6× the failure modes, still slow
  4. Someone runs EXPLAIN ANALYZE          → the join had no index; the query took 280 ms

The correct order:
  1. Measure. Profile one slow request.
  2. Fix the query. Add the index.
  3. Re-measure. If the p99 is now fine, stop — and write down what it was.
```

Every item on that list has a permanent cost: a cache has an invalidation story you now maintain, a broker has an operational surface and a DLQ, a microservice has a network boundary, a deploy pipeline, and a new failure mode. Add the one whose cost you have measured outweighing the benefit you have measured — and state both numbers in the decision (`RULEBOOK/DECISION-MAKING.md`).

## 11. Review checklist

- [ ] The load unit, the time distribution, and the binding resource are all stated as numbers.
- [ ] Vertical scaling was considered, and the answer is written down.
- [ ] Horizontal scaling has statelessness — no instance holds the truth.
- [ ] Sessions, counters, locks, and schedulers are externalized or explicitly bounded.
- [ ] The connection count across every process fits inside `max_connections`, with a pooler if not.
- [ ] Read replicas serve only stale-tolerant reads; read-your-writes routes to the primary.
- [ ] Every cache has a measured miss cost, a named invalidation, and a stampede answer.
- [ ] Partitioning is step 6, not step 1.
- [ ] Load shedding is by priority, retryable, and never sheds the health check.
- [ ] Every queue and buffer is bounded and has backpressure.
- [ ] Capacity and headroom are recorded as measurements, with the first-binding resource named.
- [ ] Every new component has a stated, measured bottleneck that it alone addresses.

## Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.11 performance awareness; §3 the anti-overengineering rules behind §10 |
| `RULEBOOK/DECISION-MAKING.md` | How the scaling decision gets recorded once it has numbers |
| `skills/backend/references/typescript-backends.md` | §3 pooling and the process lifecycle; §4 streams and backpressure |
| `skills/backend/references/background-jobs.md` | §6 failure notification — what queue depth and age mean |
| `skills/system-design/references/caching.md` | Cache strategy, invalidation, and stampede protection |
| `skills/database-engineering/references/postgresql.md` | §8 connection limits, `pgbouncer`, roles |
| `skills/database-engineering/references/indexing.md` | The first thing to check before anything on this list |
| `skills/system-design/references/modular-monoliths.md`, `microservices.md` | What a service boundary costs, and when it is earned |
| `skills/devops-infrastructure/` | Autoscaling, load balancing, and the operational layer capacity runs on |

## Failure modes

- **A cache added to an unindexed query**, so the cache holds wrong data and the query is still there on every miss.
- **Horizontal scaling with a session in process memory**, so half the logins vanish on every deploy.
- **8 instances × pool 10 = 80 connections**, never counted against `max_connections`.
- **A pooler in session mode used with prepared statements**, so the app fails in a way that only appears under concurrency.
- **A "shared" cache that is per-instance**, so the hit rate divides by the instance count.
- **Replication lag ignored**, so a user saves and then reads their own write from a stale replica and sees nothing.
- **Redis added because the site was slow**, without anyone profiling a request.
- **A microservice split to fix a 280 ms query**, producing six deploys and the same 280 ms query.
- **An unbounded queue**, so the system accepts all the work and then dies with all of it in memory.
- **A timeout instead of a refusal**, so clients retry a request that may have succeeded.
- **Load shedding that sheds the health check**, so the load balancer kills the instances that were protecting themselves.
- **A uniform load test that finds nothing** while production bursts every hour and the system falls over hourly.
- **Capacity claimed with no measurement**, so nobody knows which resource binds first.
- **"We might need it later" as the reason for the queue, the cache, or the broker.**