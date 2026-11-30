# On-Chain / Off-Chain Architecture

A blockchain application is at least two systems: the program that enforces, and the client that renders. In practice it is three, because reading history and aggregates out of the chain directly is slow, expensive, and often impossible — so there is an indexer.

The architecture question is therefore not "on-chain or off-chain" as a binary. It is: **which invariants does the network agree on, and which of the rest can be reconstructed on demand.**

> **An indexer's record is never the authority for a decision the chain enforces.**

## What must be on-chain

Put a piece of state on-chain only when a *stranger* must be able to agree on it without trusting you.

| Belongs on-chain | Why |
|---|---|
| Ownership of an asset | The claim to a token, a name, a position |
| Authority | Who may perform a privileged transition |
| Balances | How much exists and who holds it |
| Invariants the product depends on | Total supply, escrow terms, vote tallies, a validated state machine |
| Anything an unforgiving, adversarial party can reach | If a determined stranger can profit from a wrong value, the network must enforce it |

The test is a question: **if your entire off-chain stack were replaced by an adversary's, would this state still be correct?** If yes, on-chain. If no, it does not need to be on-chain — it needs to be *reconstructible* from what is.

On-chain state is expensive, permanently public, slow to query, and immutable once wrong. Everything else is off-chain by default (`ENGINEERING-PHILOSOPHY.md` §2.1 — complexity is paid repeatedly; every byte of account data is paid by every validator, forever).

## What must be off-chain

| Belongs off-chain | Why |
|---|---|
| Anything derived | A balance is a fact; a portfolio total is a computation |
| History and aggregates | "All transfers by this user, sorted" is a query, not a state |
| Search and filtering | The chain has no index |
| Display data | A name, a logo, a formatted amount |
| Anything reconstructible from the event log | If it can be rebuilt from logs, storing it is a second source of truth that can drift |
| Private data | **Everything on-chain is public.** Do not store user data on-chain that you would not publish in a newspaper |

That last row is the one teams get wrong most expensively. A chain is a public, permanent, append-only database readable by anyone, forever. Personal data, business aggregates you consider sensitive, and anything a competitor would want do not go on-chain, and they do not go into an event's arguments either — **events are as public as storage**.

## The architecture

```mermaid
graph LR
    subgraph "On-chain — the only place an invariant is enforced"
        P[Program / Contract]
        S[On-chain state:<br/>ownership, balances, authority]
        P -->|owns and validates| S
    end

    C[Client / Wallet] -->|signed transaction| R[RPC / Validator]
    R -->|executes| P
    P -->|account data + logs| R

    R -->|websocket / polling logs| I[Indexer]
    I -->|materialised views| DB[(Off-chain DB:<br/>history, aggregates, search)]
    DB -->|fast reads| C
    I -->|webhook / queue| APP[Off-chain services:<br/>notifications, settlement]

    S -->|authoritative| A[Invariants enforced here]
    DB -->|eventually consistent| V[What the user sees]
    R -.->|direct reads for<br/>authoritative answers| C
```

The rule the diagram encodes:

- **Invariants are enforced on-chain, and only on-chain.** If the indexer is the only place a rule holds, the rule does not hold.
- **Queries are fast off-chain, and only off-chain.** Reading the chain for a list is slow, rate-limited, and often impossible.
- **The client asks the indexer for reads and the chain for decisions.** Any answer that gates an action — "do I own this?", "is this settled?", "am I authorised?" — comes from the chain, or from an off-chain record the chain's own finalised event is what you are trusting, which is a different and stated trust assumption.

## Event design as the off-chain data source

Events are the indexer's input and, on the EVM, the only efficient way to read historical state without replaying every block. Design them deliberately.

**Emit everything you will need to reconstruct state.** You cannot add a retroactive event to a contract that is already live, and you cannot reconstruct later what you did not record now. When in doubt, emit more: event arguments are cheap compared to a live contract that cannot answer a question.

**Emit only what is needed and public.** Arguments are stored in logs and readable by anyone forever (see above). Emit identifiers and quantities; emit *not* the sensitive payload.

**Make each event self-describing and stable.** A versioned, typed event with a clear schema survives an indexer rewrite; a positional event whose meaning depends on knowing the contract's current layout does not. On the EVM, indexed parameters become filterable topics — index the fields you will query by, and remember that indexed dynamic types are hashed rather than stored, so they filter by hash only.

**Events are not a substitute for state that must be enforced.** An event says "this happened"; a storage write says "this is true." An indexer that treats an emitted event as the fact has simply moved the trust boundary.

## RPC versus indexer

| | RPC (direct) | Indexer |
|---|---|---|
| Latency | Round trip per call | Precomputed |
| Cost | Per call, heavily rate-limited | Your own cost, your own infrastructure |
| Freshness | Current cluster state | Lagging by ingestion latency |
| Completeness | What the query API exposes | Whatever you ingested |
| Trust | None — it is the chain | The indexer's implementation |
| Failure mode | Rate limit, timeout, incomplete pagination | Reorg, missed event, silently stale |

Use the RPC for **authoritative answers and single-object reads**: "does this account exist," "has this transaction confirmed," "what is the current authority." Use the indexer for **everything the UI shows as a list or an aggregate.**

`getSignaturesForAddress`, `getTransaction`, `getProgramAccounts` with pagination, and `eth_getLogs` with block ranges are the primitives. They all have page limits and all have gaps the naive caller does not notice: a paginated walk that misses a page, a range query bounded by the node's retention window, a `getProgramAccounts` filter that is advisory rather than guaranteed.

**Never let the UI's correctness depend on a complete RPC walk that you have not verified is complete.**

## Caching and rate limits

RPC providers rate-limit by request, by method, and sometimes by cost, and a public endpoint will fail you at exactly the moment the product is working.

- **Cache what you can afford to be stale, and say how stale.** A price can be 30 seconds old; an ownership check cannot be.
- **Rate-limit your own callers** before your provider does it for you, and back off exponentially against the provider (`RULEBOOK/SECURITY.md` §10).
- **Batch and dedupe.** Many small reads are one large read; repeated identical reads in a render path are a cache hit.
- **Treat "the RPC returned nothing" and "the RPC failed" as different states.** The first is an answer; the second is an outage. Conflating them produces a UI that shows "not found" during an outage.

## The consistency question and what the user sees

The indexer is eventually consistent, and the chain is not fast. The user therefore sees three different answers to the same question depending on where it was asked:

1. **The chain's answer**, which arrives seconds after confirmation and is authoritative.
2. **The indexer's answer**, which arrives after ingestion and is fast.
3. **The optimistically-updated client**, which has already drawn the result.

Your job is to make the transition from 3 to 1 legible, and to make sure the gap cannot produce a wrong decision.

- **Confirm at the commitment level the consequence requires** (`transaction-design.md`) before you let an optimistic update become a displayed fact.
- **Define the reconciliation.** Every entity the indexer serves must be rebuildable from the chain, and the rebuild must be runnable on demand. An indexer with no verified rebuild path is a database nobody can repair.
- **Never gate an action on an indexer's view alone.** "The user cannot claim because the indexer says they already did" is a decision the chain must be able to make.

## Verifying indexer correctness against the chain

An indexer is a database with an ingestion pipeline, and both have bugs. Verify it.

- **Reconcile on a schedule.** Pick a random recent block range, replay it through your ingestion logic, and assert the rows are identical to what the indexer produced. Run this continuously, not once at launch.
- **Assert invariants, not just counts.** Total supply in the indexer equals the mint's supply; the sum of all indexer balances equals the contract's token balance; every confirmed transaction in a range has exactly one corresponding row.
- **Test the reorg path.** Force a fork, ingest both branches, and assert the indexer's state follows the canonical chain. A reorg that leaves stale rows is a silent corruption that surfaces as a wrong balance weeks later.
- **Test the gap path.** Kill the ingestion process mid-block, restart, and assert nothing was skipped or duplicated. Missed-event detection must be an alarm, not a surprise.
- **Treat a reconciliation failure as a production incident**, not a backlog item. The indexer is what the user is shown.

```ts
// A reconciliation invariant: the indexer must never disagree with the chain
// about a settled amount. Run on a schedule; alert on any non-zero drift.
async function reconcileAirdrop(programId: PublicKey, fromSlot: number, toSlot: number) {
  const signatures = await connection.getSignaturesForAddress(programId, { limit: 1000 });
  const onchainTotals = new Map<string, bigint>();

  for (const sig of signatures) {
    const tx = await connection.getTransaction(sig.signature, { maxSupportedTransactionVersion: true });
    if (!tx) continue;                                    // retention window or reorg: flag it
    for (const event of decodeClaimEvents(tx)) {
      onchainTotals.set(event.claimer, (onchainTotals.get(event.claimer) ?? 0n) + event.amount);
    }
  }

  for (const [claimer, onchain] of onchainTotals) {
    const indexed = await db.claims.sumFor(claimer);
    if (indexed !== onchain) {
      throw new ReconciliationError(claimer, { onchain, indexed });   // page someone
    }
  }
}
```

The point of the example is the shape, not the code: an independent read of the chain, compared against the materialised view, with a failure that raises rather than logs.

## Failure modes

- **A rule enforced only in the indexer.** An attacker submits a transaction that satisfies the program and violates the rule. There is no defence.
- **A business decision served from a stale view.** "Already claimed" per the indexer, while the chain says otherwise.
- **No retroactive event.** A contract is live and cannot answer a question about its own history.
- **Sensitive data on-chain, or in an event's arguments.** Both are permanently public.
- **A complete-walk assumption.** Pagination gaps, node retention windows, and advisory filters.
- **"Not found" during an outage.** Conflating an empty answer with a failed call.
- **An indexer with no verified rebuild path.** A database nobody can repair.
- **No reorg test.** Stale rows surfacing as wrong balances weeks later.
- **Derived state stored on-chain.** A second source of truth, paid for by every validator forever.
- **The client showing the chain's state before the chain has confirmed it.** An optimistic update with no reconciliation.