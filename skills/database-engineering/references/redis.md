# Redis

Redis is an in-memory data structure server with optional durability. It is extremely good at a small set of problems and a source of subtle, silent defects when it is used as though it were a database. This document covers what it is for, what it is not for, and the four failure modes that make it dangerous: eviction, expiry, locks, and exposure.

## 1. What it is for, and not for

| Good | Not for |
|---|---|
| Cache for a measured, repeated, expensive read | A source of truth for anything you cannot recompute |
| Session storage keyed by a hashed token | User records, orders, anything relational |
| Rate-limit counters and sliding windows | A queue you cannot afford to lose (`background-jobs.md` §2) |
| Distributed locks with a lease | Your only lock, with no expiration and no owner verification |
| Counters, leaderboards, sets, sorted sets | Data requiring foreign keys, joins, or constraints |
| Pub/sub fan-out to live subscribers | Durable messaging — pub/sub is fire-and-forget |

**The one rule behind the table: if losing every key in Redis right now would break the system, Redis is holding something it should not.** Its default configuration does not persist, and its normal steady-state behaviour is to evict.

Two specific misuses worth naming, because both are common and both are wrong:

- **Redis as the primary database for user data.** Without persistence it is a cache that forgot; with `appendonly yes` it is a slower single-node database with no joins, no constraints, and no transactions across keys. Use it for the derived, recomputable layer.
- **`pub/sub` as a message queue.** Redis pub/sub has no persistence, no acknowledgement, no replay, and no delivery guarantee. A subscriber that disconnects misses the messages, permanently. Use a durable queue (`background-jobs.md` §2).

## 2. Persistence and durability

Three configurations, and every choice is a durability statement the Owner should have accepted in writing.

| Mode | Mechanism | Durability |
|---|---|---|
| **None** (default) | Memory only | Nothing survives a restart |
| **RDB** (`save` / `appendonly no`) | Point-in-time snapshots | Everything since the last snapshot is lost; snapshots fork the process |
| **AOF** (`appendonly yes`) | Every write appended to a log, replayed on restart | Configurable window: every second (`appendfsync everysec`) loses up to ~1s; `always` fsyncs each write and costs throughput |
| **AOF + RDB** (AOF rewrite producing an RDB preamble) | Both | The normal production answer when you need durability |

```conf
# redis.conf — the durability decision, stated
appendonly yes
appendfsync everysec              # ~1s of writes at risk; 'always' costs ~an order of magnitude
no-appendfsync-on-rewrite yes     # do not block writes during compaction; accepts a longer risk window
auto-aof-rewrite-percentage 100
auto-aof-rewrite-min-size 64mb
```

Rules:

- **A restart is the test.** Reboot an instance and count the writes lost. That number is the durability, and it is the number to report.
- **`everysec` is the normal production choice.** `always` is for the case where a lost write is a lost transaction, and it costs real throughput — measure the difference before choosing it.
- **A replica is not a backup.** A replica of a key you deleted is a deleted key. A replica that inherits a corrupted dataset has two corrupted datasets.
- **A standalone Redis with AOF and no backups is still not a backup.** `BGSAVE` to durable storage, or a managed snapshot, on a schedule — with the same tested-restore requirement as any other backup (`postgresql.md` §9).

## 3. Eviction policies and why `allkeys-lru` silently drops data

When memory reaches `maxmemory`, Redis does something to every write. What it does is `maxmemory-policy`, and most policies destroy data without telling you.

```conf
maxmemory 2gb
maxmemory-policy allkeys-lru      # ← the default of most tutorials, and the wrong one for a cache
```

| Policy | Behaviour at the limit | Use when |
|---|---|---|
| `noeviction` | **Writes fail with an OOM error** | The data is not a cache. Fail loudly |
| `allkeys-lru` | Evicts the least-recently-used key, **any** key | A pure cache where a miss is cheap |
| `volatile-lru` | Evicts LRU *among keys with a TTL* | Mixed data; keys without a TTL are safe |
| `allkeys-lfu` | Evicts least-frequently-used | Skewed access where frequency beats recency |
| `volatile-lfu` | LFU among keys with a TTL | The normal production cache choice |
| `allkeys-random` / `volatile-random` | Evicts a random key | Almost never |

**Why `allkeys-lru` is the dangerous default:** it has no concept of "this key matters". With `allkeys-lru`, a session key, a rate-limit counter, a lock, and a cached avatar are all equally evictable. The failure is silent — the client sees a miss, retries, re-computes, and the system appears to work while it is constantly rebuilding. Until the evicted key was a lock, a counter whose count now restarts at zero, or a session whose user is now logged out mid-request.

**The rules:**

- **If every key in the instance must survive, use `noeviction`.** An OOM error on write is loud, observable, and fixable (raise `maxmemory` or add a replica). Silent eviction of a session is not.
- **If it is a cache, use a `volatile-*` policy** so anything without a TTL — a session, a lock, a counter — is never evicted. That one word is the difference between a cache that degrades and a cache that logs users out.
- **Alert on `evicted_keys`** rising, and on `maxmemory` utilization. Eviction is the symptom; the cause is a working set that does not fit.
- **Instrument the hit rate.** `keyspace_hits / (keyspace_hits + keyspace_misses)` below ~80% on a cache means the cache is not earning its keep (`scalability.md` §6).
- **Never store in Redis something that has no other source.** A cache miss can be recovered; a lost unique record cannot.

## 4. Key design and TTL discipline

```bash
# Bad: no namespace, no version, no TTL, unbounded growth
SET user:42:profile {...}
SET session:abc {...}
SET rate:1.2.3.4 17

# Good: namespaced, versioned, TTL set at write time
SET app:v1:profile:42 '{"displayName":"Ada"}' EX 3600
SET app:v1:session:sha256(token) '{"userId":42}' EX 1800
SET app:v1:ratelimit:1.2.3.4 17 EX 60
```

| Practice | Rule |
|---|---|
| **Namespace** | `app:v1:entity:id`. Prevents collisions and makes a scan/delete pattern possible |
| **Version the prefix** | `v1` → `v2` on a shape change. Old keys expire naturally instead of being parsed by code that changed |
| **TTL on every key you can** | A key with no TTL in a `volatile-*` policy is never eligible for eviction, so it grows until `maxmemory` — and then it is the thing that breaks everyone else |
| **Short-lived per bucket** | A cache key's TTL is the staleness budget you are granting (`scalability.md` §6) |
| **Bounded cardinality** | `ratelimit:<ip>` with a TTL is unbounded in key count. Use a sliding window or a bounded structure instead of `INCR` per IP with no expiry |
| **No key is the only copy** | If recomputing it is impossible, it is not a cache entry |

Watch the cardinality: a rate limiter that creates one key per IP with a 60-second TTL is creating up to 60 seconds' worth of distinct IPs per key space, which under a distributed attack is a memory pressure of its own.

## 5. Cache-aside versus write-through

**Cache-aside (lazy loading)** — the application reads the cache, and on a miss reads the database and populates it.

```ts
async function getProfile(userId: UserId): Promise<Profile> {
  const cached = await redis.get(`app:v1:profile:${userId}`);
  if (cached) return JSON.parse(cached);            // hit: one round trip

  const profile = await db.one("SELECT * FROM profiles WHERE id = $1", [userId]);
  await redis.set(`app:v1:profile:${userId}`, JSON.stringify(profile), "EX", 3600);
  return profile;
}
```

- **Cost:** a miss is two round trips, and concurrent misses of the same key produce concurrent database reads.
- **Consistency:** the cache can be stale until the TTL expires, and nothing invalidates it on write.
- **Right for:** the common case — a read-mostly entity where a bounded staleness is acceptable.

**Write-through** — the application writes the cache and the database together, so the cache is never stale.

- **Cost:** every write pays a cache write, and the two writes are not atomic (a crash between them leaves them disagreeing).
- **Right for:** data that must not be stale, where the write rate is low enough that the extra write is free.

**The stampede problem is the one that takes a service down.** A popular key expires under load, and every concurrent request misses:

```ts
// Bad: 500 concurrent requests, 500 database reads
const v = await redis.get(key);
if (!v) { const fresh = await loadFromDb(key); await redis.set(key, fresh); return fresh; }

// Good: one loader, the rest wait briefly and read the result
async function cachedLoad(key: string, ttlSeconds: number, loader: () => Promise<unknown>) {
  const hit = await redis.get(key);
  if (hit) return JSON.parse(hit);

  const lockKey = `lock:${key}`;
  const acquired = await redis.set(lockKey, "1", "NX", "EX", 5);   // one winner
  if (acquired) {
    try {
      const fresh = await loader();
      await redis.set(key, JSON.stringify(fresh), "EX", ttlSeconds);
      return fresh;
    } finally {
      await redis.del(lockKey);        // careful: only the holder should delete it (§7)
    }
  }
  await sleep(50);
  return cachedLoad(key, ttlSeconds, loader);   // retry the read, not the load
}
```

The three answers: **request coalescing** (above), **early refresh** (refresh before expiry, asynchronously), and **jittered TTLs** so a fleet of keys written together does not expire together.

## 6. Invalidation correctness

Invalidation is the hard part, and the two classic answers both have holes:

```ts
// Bad: delete-then-write. Between the two lines a concurrent reader misses,
// reads the database, and caches the OLD value — which now outlives the new write.
await redis.del(key);
await db.query("UPDATE ...", ...);

// Bad: write-then-delete. The window is smaller but still exists, and it
// also means the cache holds the old value until a reader misses.
await db.query("UPDATE ...", ...);
await redis.del(key);
```

The correct-by-construction option is **a versioned key** — the cache entry embeds a version that changes on write, so an old entry can never be confused with a new one:

```ts
const version = await redis.incr(`app:v1:profile:${userId}:version`);   // 41
await redis.set(`app:v1:profile:${userId}:v${version}`, JSON.stringify(profile), "EX", 3600);
// Readers store the version they saw; a stale write goes to a key nobody reads again.
```

That trades an extra round trip for the elimination of the race. Version-dependent and heavier; use it when the data must not be stale and write-through is not available.

Rules that hold regardless of the pattern:

- **Invalidate on the write path, in the same code path.** An invalidation in a background job is a delay you are granting.
- **Delete the key, do not update it in place** — unless the writer is the only writer and you accept the TOCTOU.
- **Prefer a short TTL over an invalidation you cannot guarantee.** A 30-second TTL with no invalidation is a defined staleness budget; an invalidation that races is an undefined one.
- **A cache in another process cannot be transactionally updated with the database.** No pattern fixes that; the choice is between a bounded window (TTL, delete) and a versioned key.

## 7. Distributed locks

A lock in Redis is a key with a TTL that a holder must still own to release.

```ts
// Acquire: SET NX PX — atomic, and the only correct construction
const token = randomUUID();                                  // the owner's identity
const ok = await redis.set(lockKey, token, "NX", "PX", 10_000);
if (!ok) return null;                                        // someone else holds it

// Release: compare-and-delete in a Lua script, so only the holder releases it
const releaseScript = `
  if redis.call("GET", KEYS[1]) == ARGV[1] then
    return redis.call("DEL", KEYS[1])
  else
    return 0
  end`;
await redis.eval(releaseScript, 1, lockKey, token);
```

**Why each part is required:**

| Part | What breaks without it |
|---|---|
| `SET ... NX` (not `SETNX` then `EXPIRE`) | A crash between the two leaves a lock with no TTL — a permanent one |
| The TTL | A holder that dies holds the lock forever |
| **A random owner token** | Any process that can guess the key deletes anyone's lock |
| **The Lua compare-and-delete** | A holder whose TTL expired and which then "releases" deletes the *next* holder's lock |
| **A fence token / monotonic check** | The holder can be paused past its TTL, resume, and act on stale authority |

**The Redlock question.** Redis's own documentation is explicit: a single Redis instance is a best-effort lock, and the Redlock algorithm it describes provides *only* a weaker guarantee than a consensus system, because it relies on wall-clock time and has real failure modes. The position to take:

- **For mutual exclusion of *workers* (one job, one runner) with a bounded consequence, a single-instance lock with a TTL and an owner token is fine.** It is what most queue workers need.
- **For mutual exclusion where acting twice causes irreversible harm — billing, provisioning, credential rotation — do not use Redis as the authority.** Use a database row lock (`SELECT ... FOR UPDATE`, `transactions.md` §3), which the database arbitrates, or a consensus-backed lock. The Redlock debate's practical answer is exactly this: the database is the authority.
- **Never use a lock without a TTL.** An expired-but-not-released lock and a never-released lock are both permanent.
- **Renewal must be by the owner**, with the same compare-and-release script, and the fence must be checked on the protected resource.

## 8. Pooling and connection cost

Redis connections are cheap relative to database connections, but not free, and a Node or Python service's default pool multiplies exactly as a database pool does (`scalability.md` §4).

- **One pool per process, sized from the instances**, not from the request rate. A single Redis instance handles tens of thousands of connections; a pool of 50 × 8 instances is 400, which is still fine — but count it, because the failure is `maxclients`.
- **Use a pooled client with `maxRetriesPerRequest` bounded and a connect timeout set.** Without them, a Redis outage presents as requests that hang forever and a log that says nothing (`typescript-backends.md` §3.1 — the same rule as `connectionTimeoutMillis`).
- **Every `GET`/`SET` is a round trip.** A request that does six of them has added six network hops; batch with `MGET`/`MSET` or a pipeline where the keys are known together.
- **Do not make the request path depend on Redis.** If the cache being down is a 500, the cache is not a cache. Fail open to the database on a cache error, and log the degradation.

## 9. Security posture

Redis has no authentication in its default configuration and is a well-known target for opportunistic scanning.

```conf
# redis.conf — the minimum production posture
bind 127.0.0.1                      # or the private interface only; never 0.0.0.0
protected-mode yes                  # refuse connections from non-loopback without auth
requirepass <long-random-secret>    # from the secret store, never the repo (RULEBOOK/SECURITY §7)
port 6379
```

Rules:

- **Never expose Redis to the public internet.** Not filtered by a security group, not "temporarily", not with a password as the only control. An exposed Redis with no auth is a remote shell via `CONFIG SET dir` + `MODULE LOAD`, and the scanning for it is constant.
- **Transport encryption is the exception, not the rule.** Redis has TLS support (version-dependent — verify the version and the client's TLS mode), and it is commonly not enabled because the traffic is inside a trusted network. If your network is not fully trusted, that is the case where `RULEBOOK/SECURITY.md` §8 requires it.
- **No `CONFIG`, `EVAL`, `MODULE`, `DEBUG`, or `FLUSHALL` for the application role.** Use ACLs (`user app on >password ~app:* +get +set +del +incr +expire`) if the version supports them, or a managed instance that enforces it.
- **Rename or disable `EVAL` only if you can also drop keys' script requirement** — otherwise your own release script fails.
- **`FLUSHALL` has no undo.** One environment variable, one `yes`, every key gone. Treat any code path that can reach it as a destructive operation.
- **Credentials from the secret store, never in the repo, never logged, rotated on exposure** (`RULEBOOK/SECURITY.md` §7).

## 10. Review checklist

- [ ] Every key held in Redis is recomputable from another source; nothing is a unique record.
- [ ] `maxmemory-policy` is `noeviction` for non-cache data, or a `volatile-*` policy for a cache.
- [ ] `evicted_keys`, `maxmemory` utilization, and the hit rate are monitored.
- [ ] Persistence mode is a written decision, with the restart-loss number measured.
- [ ] AOF (and RDB) persistence exists with a tested restore; no assumption that a replica is a backup.
- [ ] Every key has a namespace, a version prefix, and a TTL where possible.
- [ ] The stampede question has an answer (coalescing, early refresh, or jittered TTLs).
- [ ] Invalidation happens on the write path, and a versioned key is used where staleness is unacceptable.
- [ ] Locks use `SET NX PX`, an owner token, and a Lua compare-and-release.
- [ ] No lock where acting twice is irreversible — the database arbitrates instead.
- [ ] Redis is bound to a private interface, has auth, and the application has no admin commands.
- [ ] A Redis outage degrades the service rather than failing it.

## Related documents

| Document | Relationship |
|---|---|
| `skills/database-engineering/references/transactions.md` | §3 `SELECT ... FOR UPDATE` — the arbitration Redis cannot provide |
| `skills/database-engineering/references/postgresql.md` | §9 the same tested-restore requirement; §8 pooling arithmetic |
| `skills/backend/references/scalability.md` | §4 the pool multiplier; §6 caching — the measure-first rule |
| `skills/backend/references/background-jobs.md` | §2 a durable queue rather than pub/sub or a Redis list |
| `skills/system-design/references/caching.md` | Cache strategy, invalidation, and consistency models in depth |
| `RULEBOOK/SECURITY.md` | §7 secrets and configuration; §8 transport security; §14 network exposure |

## Failure modes

- **Redis as the primary store for user data**, in the default no-persistence configuration.
- **`pub/sub` used as a queue**, where a disconnected subscriber misses messages permanently.
- **`allkeys-lru` on an instance holding sessions and locks**, silently logging users out and resetting counters.
- **`maxmemory-policy` left unset on an instance that is not a cache**, so data disappears instead of writes failing loudly.
- **A key with no TTL in a `volatile-*` policy**, so it can never be evicted and eventually starves everything else.
- **A rate limiter creating one key per IP with no cardinality bound**, turning an attack into a memory emergency.
- **A popular key expiring under load**, so 500 concurrent requests all miss at once.
- **Delete-then-write invalidation**, where a concurrent reader re-caches the old value and it outlives the new write.
- **`SETNX` then a separate `EXPIRE`**, so a crash between them leaves a lock with no TTL, permanently.
- **A lock released with a plain `DEL`**, so an expired holder deletes the next holder's lock.
- **`SETNX`-based release instead of the Lua compare-and-delete**, because the owner token was never generated.
- **A Redis lock guarding billing or provisioning**, where acting twice is irreversible and Redis cannot arbitrate.
- **An exposed Redis instance** reachable from the internet, which is a well-known remote-code-execution target.
- **An application role with `CONFIG`, `MODULE`, or `FLUSHALL`**, so one injection away from a destroyed dataset.
- **A cache error returned as a 500**, so the cache being down takes the service down with it.
- **A replica mistaken for a backup**, discovered when the deleted key is also deleted there.