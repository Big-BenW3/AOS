# Caching

A cache is a copy of your data that can be stale. Every caching layer therefore trades correctness for speed, and the trade is only sound when the correctness bought back is worth less than the speed.

This reference states the invalidation problem honestly, then covers each cache level, each invalidation strategy and its correctness cost, and the rule that decides when a cache is justified at all.

## 1. The invalidation problem, stated honestly

The famous formulation is that cache invalidation is hard. The precise version is more useful:

> **A cache is a second copy of the truth. Every write must either update both or accept that one is stale — and determining which writes must update which copies is a design problem, not a library problem.**

Every cache in a system answers four questions. If any answer is "we'll work it out", the cache is a bug with a latency benefit.

| Question | The defect when unanswered |
|---|---|
| **What is cached?** | A key design that collides, so two different things share an entry |
| **How stale may it be?** | A user sees a deleted record, an old price, or a revoked permission |
| **How is it invalidated?** | Stale data with no bound and no trigger |
| **How is staleness detected?** | "Eventually" with no end, so nobody knows when it is current |

**The four questions are the design artifact.** Write them down next to the cache, in the code, before the first entry is stored.

## 2. Cache levels, and what each caches

| Level | What it caches | Serves | Invalidation |
|---|---|---|---|
| **Client / browser** | Responses, assets, computed values | One user | HTTP response headers, or a client store's eviction |
| **CDN / edge** | Static assets, cacheable API responses | Many users | `Cache-Control`, purge, or TTL |
| **Application / in-process** | Query results, computed values, external API responses | All users of one instance | TTL, explicit eviction, or a version key |
| **Distributed cache** (Redis, Memcached) | Query results, sessions, counters | All instances | TTL, explicit eviction, or a pub/sub invalidation |
| **Database** | Query plans, buffer pages, materialised views | All queries | The database's own, plus your explicit invalidation |

**The database is already a cache.** Its buffer pool, its query planner, and its own materialised views are caches that reduce work without adding an invalidation problem for you to solve. Most "we need Redis" conclusions are answered by an index, a materialised view, or a bounded query. **Try the database first.**

**A distributed cache also copies your data into a second system**, with its own access-control surface, its own eviction memory pressure, and its own failure mode (`distributed-systems.md` §1). An in-process cache has none of that, and none of the sharing benefit.

## 3. Invalidation strategies, and their correctness cost

| Strategy | Mechanism | Correctness cost | Operational cost |
|---|---|---|---|
| **TTL** | Entries expire after a fixed time | Stale for up to the TTL. A user may see an old value after a write | Lowest — nothing to invalidate |
| **Write-through** | Every write updates the cache in the same operation | Consistent if the update never fails. A failed cache write becomes an inconsistency | Low, but adds a write to every path |
| **Write-behind** | Writes go to the cache, which persists asynchronously | **Data loss on crash.** The cache is now the source of truth | High — the cache is a durability component |
| **Explicit invalidation** | The write deletes or updates the specific entry | Correct if every write invalidates the right key. Missed one path = stale forever | Highest — a correctness obligation on every write path |
| **Versioned / keyed cache** | Include a version or generation in the key | Correct and self-invalidating — old versions simply stop being read | Low, and it composes with TTL |

**Write-behind is not a caching strategy.** It makes the cache authoritative for durability, which means a cache restart can lose a committed write. Do not use it for anything that must survive a deploy.

**Versioned keys deserve a specific endorsement.** Include a version or a content generation in the key itself:

```
project:v1:42          → the cached entry
project:v2:42          → after the shape changed; the old key stops being read
```

Nothing invalidates anything; the old entries simply become unreachable and expire. This converts an invalidation problem into a key-design problem, which is the cheaper of the two, and it makes a shape change atomic.

**The correctness ordering, cheapest to most correct:** TTL < write-through ≈ versioned keys < explicit invalidation. Pick the cheapest one whose staleness the product tolerates.

## 4. The staleness tolerance decision

> **The staleness tolerance is a product decision, and it must be stated before the cache is built.**

Whatever the product may tolerate is different for each read, and the answer is usually already implied by the requirement.

| Read | Tolerable staleness | Why |
|---|---|---|
| A user reading their own recent write | **Zero** | A user who saves and reloads will not accept their own data disappearing |
| A list a user is actively editing | Seconds | A conflict is confusing; a lag is tolerable if visible |
| A reference dataset a user browses | Minutes | The user's mental model is "the current list", and minutes is invisible |
| A count on a dashboard | Minutes | The number moves constantly anyway |
| An API response with a `Cache-Control` of `max-age=60` | 60s | The client has been told |
| A permission or role check | **Zero. Do not cache it** | A stale authorization decision is a security defect (`RULEBOOK/SECURITY.md` §3) |

**Three rules follow from that table:**

1. **Never cache an authorization decision.** Not in the application, not in a distributed cache, not for a minute. A stale permission check is the exact defect `RULEBOOK/SECURITY.md` §3.2 exists to prevent.
2. **Never cache a read whose staleness the product has not stated.** That is not a cache; it is a guess with a TTL attached.
3. **Read-your-writes is a requirement, not an optimisation.** If a user's write must be visible on their next read, the read path must be designed to guarantee it — reading from the source, or a session-scoped ordering rule.

## 5. Thundering herd and single-flight

A cache miss on a hot key is a *load* event, not a recovery event.

**The thundering herd:** a hot key expires. A thousand requests arrive in the next millisecond. All one thousand miss, all one thousand run the expensive query, and the database receives the load it was cached to avoid — at the moment it was already struggling.

| Mitigation | What it does |
|---|---|
| **Single-flight** | The first request computes; the others for the same key wait for its result instead of each computing. Almost every runtime has a primitive for this or it is twenty lines |
| **Stale-while-revalidate** | Serve the stale entry immediately and refresh it in the background. Correct only if the product tolerates the staleness |
| **Jittered TTL** | `ttl + random(0, ttl * 0.1)`. Entries do not all expire at once, which removes the herd for TTL-driven expiries |
| **Negative caching** | Cache a "not found" briefly, so a miss on a nonexistent key does not become a query |
| **Never a cold-start stampede** | On process start, do not have every instance compute the same values simultaneously |

**Single-flight is the one that matters**, because it turns a herd into one computation. Without it, every hot-key expiry is a self-inflicted load test at the worst possible moment.

## 6. Cache-key design, and the collision hazard

> **A cache key must identify exactly the thing being cached, including everything that affects its value.**

The collision case, and it is the common one:

```
project:42                        → the project's data
project:42:viewer:99             → includes who is looking
project:42:locale:en:variant:a   → includes the rendering variant
```

**What must be in the key:**

| Factor | Why |
|---|---|
| Every identifier that selects the value | The primary keys |
| Every filter, sort, and pagination parameter | Two different queries must not share a key |
| Every tenant, actor, or scope that changes the answer | A cross-tenant cache key is a data leak waiting to be found |
| A version or generation when the shape changes | Overturns the invalidation problem into a key problem (`§3`) |
| The locale, currency, or format, if the output includes it | Otherwise a French user gets English |

**The collision hazard, stated as the security case:** a key that omits the actor or the tenant serves one user another user's data from the cache. This is an authorization defect produced by a cache-key omission, and it bypasses the authorization check entirely because the check never ran on the cached path. **`RULEBOOK/SECURITY.md` §3.2 — check the object, not just the route — applies to the cache key too.**

A cache without a key design is a cache that will serve the wrong thing, and it will do so under exactly the load it was added to handle.

## 7. The CDN case

The CDN is the cache with the best justification, because its content is genuinely immutable.

| Case | Mechanism |
|---|---|
| **Immutable content** — hashed filenames, images, fonts | `Cache-Control: public, max-age=31536000, immutable`. The filename contains the hash, so a content change is a new URL |
| **HTML and API responses** | `Cache-Control: public, max-age=60, stale-while-revalidate=300` — the product-stated staleness |
| **Per-user content** | `Cache-Control: private, no-store`, or a `Vary` that CDNs respect — and never a cacheable key that omits the user |
| **Authenticated responses** | Do not cache at the edge unless the key includes the identity and the content is identical for all users with that identity |

**`stale-while-revalidate` is the mechanism for `§5`'s herd problem at the CDN layer.** The CDN serves the stale entry while it revalidates in the background, so a hot expiry does not reach the origin.

**The rule for the CDN:** the *content* must be immutable by name. A hashed asset filename is immutable by construction; a URL that serves "the current version" is not, and caching it at the edge caches a moving target.

## 8. When a cache is justified

> **A caching layer must be justified by a measured, repeated, expensive read whose invalidation you can reason about correctly.**

`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 states it as a prohibition: do not add a caching layer unless *the measurement shows a real, repeated, expensive read whose invalidation you can reason about correctly*.

The four conditions, all required:

| Condition | The test |
|---|---|
| **Measured** | A real number, from a profile — not an intuition about the query |
| **Repeated** | The same read, at a rate that matters, not a one-off report |
| **Expensive** | A meaningful fraction of the request budget, consistently |
| **Invalidation you can reason about** | You can state the four questions in `§1` and answer all four |

**If any condition fails, the alternatives come first:**

| Instead of a cache | Try |
|---|---|
| An index, or a missing one | Wrong plan before wrong data. `skills/database-engineering/references/indexing.md` |
| A materialised view, refreshed on a schedule | Correctness by construction, no invalidation code |
| A bounded query | An unbounded query is a performance defect, not a caching opportunity |
| A `SELECT` with an unnecessary join | The read is expensive because of the query, not the data |
| The database's own buffer pool | Already a cache, with no invalidation obligation |

**The honest statement of the cost you are accepting:** a second copy of the data, a consistency question on every read, a key-collision hazard that can become a security defect, and a herd problem on every expiry. That is a real price. Pay it when it buys something measured, and not before.

## 9. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 | "A caching layer — unless the measurement shows a real, repeated, expensive read whose invalidation you can reason about correctly" |
| `RULEBOOK/SECURITY.md` §3 | Authorization is never cached; a cache key that omits the actor is an authorization defect |
| `RULEBOOK/DECISION-MAKING.md` §5 | Record the staleness tolerance and the invalidation strategy |
| `references/distributed-systems.md` | A distributed cache is a dependency with a network and a failure mode |
| `references/event-driven-architecture.md` §3 | A projection maintained by a consumer is a derived view with a stated staleness tolerance |
| `references/database-design.md` §3 | Source of truth versus projection; a materialised view as the first answer |
| `skills/database-engineering/references/indexing.md` | The missing index, which is the answer most of the time |
| `skills/database-engineering/references/redis.md` | Redis as a distributed cache: its persistence options, its eviction behaviour, and what it is not for |

## Failure modes

- **A cache added without a measured, repeated, expensive read.**
- **An invalidation strategy nobody has reasoned about** — "we'll delete the key on write" with nineteen write paths and one invalidator.
- **A cached authorization decision.**
- **A cache key that omits the actor or the tenant**, which is a data leak with a latency benefit.
- **Read-your-writes broken** — a user's own write invisible on reload.
- **A thundering herd on a hot-key expiry**, because no single-flight.
- **Write-behind used for durability**, so a cache restart loses a committed write.
- **A cached URL that serves "the current version"**, i.e. a cached moving target.
- **A staleness tolerance nobody stated**, so nobody knows when the value is current.
- **Redis added before an index was checked.**
- **A cache that survives a schema change** — old entries served in a new shape, and the failure looks like a bug in the write path.
- **A CDN purge used as the invalidation strategy**, because it is asynchronous and unverified.