# Offline-First

The design rule of this reference:

> **The app must be usable without connectivity. The network is a slow cache, not a prerequisite.**

This is not resilience bolted onto a happy path. It is the architecture. A phone is in a lift, a basement, a train, and a foreign country far more often than it is on a fast Wi-Fi network, and the OS will kill the process while a request is in flight. An app that shows a spinner and an error when the network is gone is broken, not unlucky.

Cross-reference `skills/frontend/references/state-management.md` Â§3.1 â€” server state is not app state â€” because an offline cache is exactly where that confusion becomes expensive.

## 1. The design rule, made concrete

For every screen, answer: **what does the user see, and what can they do, with the radio off?**

- **Read path:** the last good data, served locally, with a visible indicator of its age. Never a blank screen and never a blocking spinner.
- **Write path:** the action is captured locally, acknowledged to the user immediately, and queued. It is not lost, and it is not silently dropped.

```tsx
// Bad: a screen that renders nothing useful offline.
function JobsScreen() {
  const { data, isLoading, isError } = useJobs();
  if (isLoading) return <Spinner />;
  if (isError) return <ErrorState />;              // the network being down is "error"
  return <JobList jobs={data} />;
}
```

```tsx
// Good: local is the source of truth for rendering; the network refreshes it.
function JobsScreen() {
  const { jobs, fetchedAt, isStale, refresh } = useLocalJobs();

  return (
    <>
      <SyncBanner lastSynced={fetchedAt} isStale={isStale} onRetry={refresh} />
      <JobList
        jobs={jobs}
        ListEmptyComponent={<JobsEmptyState />}
        refreshing={isStale}
        onRefresh={refresh}
      />
    </>
  );
}
```

The local store is a real store, not a mirror. It holds the entities the app works on, it is the source the UI reads, and the network is how it is updated.

## 2. Local persistence choices

| Store | Model | Choose when | Cost |
|---|---|---|---|
| **AsyncStorage** (`@react-native-async-storage/async-storage`) | An async key-value blob store | Small, non-relational preferences and flags | No queries, no transactions, no indexes; unencrypted |
| **MMKV** (`react-native-mmkv`) | A synchronous memory-mapped key-value store | Fast, small reads on the render path; a cache or a flag store | Still key-value; **not a security boundary** |
| **SQLite** (`expo-sqlite`, `op-sqlite`) | A relational database with indexes and transactions | Entities with relationships, queryable, and a durable outbox | You own the schema and the migrations |
| **Realm / WatermelonDB** | An object database with sync-aware models | Large datasets with reactive queries | Another dependency, another model layer, its own upgrade path |
| **Files** | Documents, images, and blobs | Media and large payloads | Path management, cleanup, and no query ability |

Two rules that are not negotiable:

- **Never store credentials in AsyncStorage or MMKV.** They are plaintext files on a shared device. Tokens belong in Keychain/Keystore (`native-capabilities.md` Â§5).
- **A key-value store is not a database.** If you are serialising a JSON array to a key and rewriting the whole array to change one item, you have built a write-amplifying store that will not survive a schema change. Use SQLite when the data has shape.

```ts
// SQLite with a migration path, and a query the UI actually uses.
export async function migrate(db: SQLiteDatabase) {
  await db.execAsync(`
    PRAGMA journal_mode = WAL;
    CREATE TABLE IF NOT EXISTS schema_version (version INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS job (
      id TEXT PRIMARY KEY NOT NULL,
      title TEXT NOT NULL,
      status TEXT NOT NULL,
      updated_at INTEGER NOT NULL,
      dirty INTEGER NOT NULL DEFAULT 0
    );
    CREATE INDEX IF NOT EXISTS job_status_idx ON job (status, updated_at DESC);
  `);
}
```

The `dirty` flag matters: it marks a row with a local change not yet acknowledged by the server. That flag is how the outbox knows what to send.

## 3. Sync strategies

The question every sync algorithm answers is: **when two devices changed the same record, which one wins, and does the loser know?**

| Strategy | Mechanism | Warranted when | Hazard |
|---|---|---|---|
| **Last-write-wins (LWW)** | The newest `updated_at` timestamp wins | Single-user, single-device, or genuinely non-conflicting edits | Clocks skew; a delayed write overwrites a newer one and the user's change vanishes |
| **Server-authoritative + version** | The client sends the version it edited from; the server rejects a stale version | Any multi-device or multi-user app | The rejected write needs a UX: merge, force, or discard |
| **Version vectors** | Per-replica counters that encode causality, so concurrent edits are *detected* rather than guessed | Concurrent offline edits on the same record are expected | Complex to implement and to reason about; usually overkill |
| **CRDTs** (`Yjs`, `Automerge`) | Data structures that merge deterministically without a central order | Genuinely collaborative concurrent editing | Significant complexity; only warranted when the conflict rate is real |

**Be honest about the requirement.** A field-notes app where one engineer owns one record needs LWW plus a visible sync log. A collaborative document editor needs a CRDT. Do not add a CRDT to the first because the third uses one (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` Â§2.4, Â§3).

```ts
// Optimistic concurrency: the client states the version it edited from.
async function updateJob(draft: JobDraft) {
  const current = await local.job(draft.id);
  return api.patch(`/jobs/${draft.id}`, {
    ...draft,
    baseVersion: current.version,      // server rejects if the row moved on
  });
}
```

## 4. Conflict resolution is a UX problem

The rule: **the user must be able to resolve a conflict, not silently lose data.**

When a server rejects a stale write, the options are to merge, to overwrite, or to discard. All three are legitimate. Silently applying the server version and dropping the user's edit is the fourth option and it is not.

```tsx
type Conflict<T> = { kind: 'conflict'; mine: T; theirs: T };

function resolveConflict(conflict: Conflict<Job>) {
  return prompt({
    title: 'This job changed on another device',
    body: 'Your edit and the newer version differ. Choose which to keep.',
    actions: [
      { label: 'Keep mine', onPress: () => forcePush(conflict.mine) },
      { label: 'Keep theirs', onPress: () => acceptRemote(conflict.theirs) },
      { label: 'Compare', onPress: () => openDiff(conflict.mine, conflict.theirs) },
    ],
  });
}
```

- **Never auto-resolve a conflict the user cannot see.** A resolved conflict that nobody was told about is data loss with good manners.
- **Keep the rejected value.** Do not drop it on rejection; hold it until the user decides.
- **Make the conflict inspectable.** A field-level diff beats "a conflict occurred."

## 5. The outbox pattern

Every write goes to a local table first and to the network second. The outbox is the queue of unacknowledged writes.

```ts
interface OutboxEntry {
  id: string;              // the client-generated idempotency key
  entity: 'job' | 'note';
  entityId: string;
  operation: 'create' | 'update' | 'delete';
  payload: unknown;
  createdAt: number;
  attempts: number;
  lastError?: string;
}

async function enqueue(entry: OutboxEntry) {
  await db.runAsync(
    `INSERT INTO outbox (id, entity, entity_id, operation, payload, created_at, attempts)
     VALUES (?, ?, ?, ?, ?, ?, 0)`,
    [entry.id, entry.entity, entry.entityId, entry.operation, JSON.stringify(entry.payload), entry.createdAt],
  );
}
```

Rules:

- **The client generates the id, and it is the idempotency key.** A retry must be safe, so the server must be able to recognise a duplicate send. Without this, a flaky network double-creates records.
- **Ordering matters within an entity.** Two edits to the same record must apply in order, or the last read is not the last write. Serialise per entity.
- **Back off and cap the attempts.** An entry that fails five times needs a visible state, not an infinite silent retry loop draining the battery.
- **Drain on a real signal, not on a timer.** A connectivity change, a foreground event, and a successful response each trigger a drain. A fixed 30-second poll is a battery cost with no correctness benefit.
- **Deletes are queued too.** A soft delete (a `deleted_at` or a tombstone) survives the round trip; a hard local delete that never reached the server is a resurrection.

## 6. Optimistic UI and its rollback

Optimistic UI is correct only if you can undo it.

```tsx
async function markComplete(job: Job) {
  const previous = job.status;
  applyOptimistically({ ...job, status: 'complete' });   // the user sees it immediately

  try {
    await api.patch(`/jobs/${job.id}`, { status: 'complete' });
    await outbox.remove(job.id);
  } catch (err) {
    applyOptimistically(previous);                        // restore, do not guess
    showSyncBanner('Could not save. We kept the change on this device.');
  }
}
```

- **Keep the previous value, not a default.** Rollback restores what was there.
- **A failed write is not a failed action.** The user's intent is captured locally; the banner says so.
- **Never let an optimistic value become the source of truth** before the server acknowledges it â€” that is how the local store diverges permanently.

## 7. Connectivity detection and its unreliability

`NetInfo` tells you the interface state, not whether the internet works.

```ts
import NetInfo from '@react-native-community/netinfo';

// A captive portal, a VPN, and a dead-but-connected Wi-Fi all report "connected".
NetInfo.addEventListener((state) => {
  void state.isConnected;                 // deprecated in current versions
  void state.isInternetReachable;         // the honest answer, and it can be null
});
```

- **`isConnected` is not `isInternetReachable`.** A hotel Wi-Fi with a captive portal is connected and useless. Treat `null` as unknown, not as offline.
- **The authoritative test is a request.** Attempt the write, apply the timeout, and treat the result as the truth. A connectivity flag is a hint for prioritising, never a gate for correctness.
- **Retries need a backoff and a jitter.** Ten thousand clients reconnecting after a cell-tower blip is a thundering herd against your API.
- **Never block the UI on a connectivity check.** The user taps a button and something must happen now.

## 8. The test requirement

Offline behaviour is tested, or it does not exist.

| Test | What it proves |
|---|---|
| **Cold launch offline** | The app renders real content with no network |
| **Flaky network** | Timeouts, retries with backoff, and partial responses do not corrupt local state |
| **Reconnect with queued writes** | The outbox drains, in order, exactly once |
| **Duplicate send** | A retried request with the same idempotency key does not double-apply |
| **Conflict path** | A stale write is rejected and the user is asked, with the value preserved |
| **Process death mid-drain** | A kill during sync does not lose a queued entry or double-send it |
| **Storage-full / migration** | A schema change on a populated database migrates forward without loss |

Testing hooks are legitimate and recommended: a network-condition simulator (airplane mode, a throttled profile, a proxy that fails every Nth request) plus a seeded local database. Assert through the user-visible outcome â€” the screen renders, the banner appears, the row appears once â€” not through internal store calls (`skills/testing/references/unit-testing.md`).

## 9. Failure modes

- **A spinner where the cached data should be.**
- **A network error shown as the empty state**, so the user cannot tell "nothing here" from "cannot reach the server."
- **Writes held in memory and sent on demand**, so a process kill loses them.
- **A retry without an idempotency key**, double-creating records on a flaky network.
- **A hard delete that never reaches the server**, resurrecting a deleted record on the next sync.
- **A `JSON.stringify` of an array into one key**, so every item change rewrites the whole blob.
- **Credentials in AsyncStorage or MMKV.**
- **LWW with a client clock**, so a delayed write silently overwrites a newer one.
- **A conflict resolved automatically** with no user visibility and no preserved value.
- **`isConnected` used as the gate**, so a captive portal passes as online.
- **A fixed-interval sync poll** with no connectivity trigger, draining battery.
- **Sync logic untested**, because "it works on the office Wi-Fi."