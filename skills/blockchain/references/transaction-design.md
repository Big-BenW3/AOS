# Transaction Design

A transaction is the unit the network actually executes. Its size, its instruction count, its ordering, and the accounts it touches determine what your application can do, what it costs, and what happens when half of it fails.

This document is chain-agnostic where the problem is chain-agnostic, and specific where it is not. The Solana primitives it builds on are in `solana.md` §1–§2; the signing and wallet side is in `wallet-integration.md`.

## What belongs in one atomic transaction

The default: **put everything that must succeed together in one transaction**, because that is what atomicity buys you. Any transaction that can half-complete leaves your state in a shape nothing downstream was designed for.

Split into multiple transactions when one of these is true:

| Split because | Reason |
|---|---|
| The steps exceed the size or compute limits | Forced, not chosen |
| The steps have different authorities that cannot sign together | A cold-signing step, a multisig step, a step that needs a different keyholder |
| The steps are naturally separated in time | A commit now, a reveal next block; a request now, a fulfilment later |
| Human approval must be interleaved | The user must see the result of step 1 before approving step 2 |
| One step is optional and must not block the rest | A logging or reward step that may fail independently |

When you do split, **design the resume path explicitly.** The partial state must be recoverable: a state machine on-chain (or a persisted record off-chain with a defined reconciliation job), a way to query "where did this flow stop," and an idempotent continuation operation. A multi-step flow with no resumability is a flow that gets permanently stuck at step two for some fraction of your users.

```rust
// A two-transaction flow done correctly: the intermediate state is a real,
// queryable state with a defined transition, not a gap.
#[account]
pub struct Escrow { pub state: EscrowState, /* ... */ }

#[state_enum]
pub enum EscrowState { Created, Funded, Settled }

// Tx 1: Created -> Funded. Tx 2: Funded -> Settled (cannot be skipped, cannot
// be applied twice, and Settled -> anything is rejected).
pub fn settle(ctx: Context<Settle>) -> Result<()> {
    let escrow = &mut ctx.accounts.escrow;
    require!(escrow.state == EscrowState::Funded, EscrowError::NotFunded);
    escrow.state = EscrowState::Settled;                  // effect, then CPI
    // ...
}
```

## Instruction ordering and dependencies

Within a transaction, order the instructions so that each one's preconditions are established by the ones before it, and write the effects before the interactions (`smart-contract-security.md`, "Reentrancy").

- **Create before use.** An account must be initialised before an instruction that reads it.
- **Effect before interaction.** Update your own state before any CPI that hands control to another program.
- **Put the dependent instruction after its dependency**, and never rely on an ordering the runtime does not guarantee. On the EVM all calls are ordered and synchronous; on Solana, instructions within a transaction execute serially in order, but *accounts are locked per transaction*, so two transactions touching the same account cannot interleave.
- **Order matters for failure too.** If instruction 3 fails, instructions 1 and 2 have already executed and the whole transaction is rolled back — on the EVM. On Solana, an instruction failure fails the transaction, but **partial effects from earlier instructions can persist in some flows** (`solana.md` §2, "An instruction with a transaction"). Never write a transaction whose correctness depends on assuming full rollback on the EVM, or on assuming nothing persisted on Solana, without checking.

Write the order down as a comment next to the builder. Ordering dependencies are the part of transaction construction that is invisible from the code.

## Account limits and address lookup tables

Transaction size is hard-capped: on Solana a transaction is limited to **1232 bytes** of serialized message, and every account listed consumes 32 bytes of address plus a flag byte, whether or not the instruction touches it.

Address lookup tables exist for exactly this. A lookup table is an on-chain table of account addresses that a transaction can *reference* by 1-byte index instead of inlining the full 32-byte address, which makes it possible to build transactions that touch dozens of accounts.

```ts
// Versioned transaction with a lookup table — the only way to fit a batch that
// touches more accounts than the 1232-byte message limit allows.
import { MessageV0 } from "@solana/web3.js";

const message = MessageV0.compileToV0Message({
  payerKey: wallet.publicKey,
  instructions,                       // many, each listing several accounts
  recentBlockhash,
  addressLookupTableAccounts: await loadLookupTables(lookupTableAddresses),
});

const tx = new VersionedTransaction(message);
tx.sign([wallet.payer]);              // payer signs; other signers added as needed
```

Two rules: a lookup-table address must still be validated by the program on every use (the table is a transport optimisation, not a trust assumption), and a table must be deliberately maintained — adding accounts to it is its own transaction with its own authority.

## Compute-unit budgets and prioritisation fees

Computation is metered, and the limits are real and version-dependent — verify them against the current documentation for the cluster you target.

On Solana, a transaction has a compute-unit ceiling, each instruction has its own default request, and a transaction that exceeds the ceiling fails. Prioritisation fees are quoted in **micro-lamports per compute unit** and are set through the Compute Budget program's `setComputeUnitLimit` and `setComputeUnitPrice` instructions, which are themselves instructions in the transaction.

On the EVM, the equivalent knob is the gas limit plus the EIP-1559 max-fee-per-gas / max-priority-fee-per-gas pair.

The design rule that follows is the same on both: **set the budget from a measurement, not from a guess.** Underestimate and the transaction fails with an opaque out-of-budget error that the user cannot interpret. Overestimate and you pay for computation you did not use, or you force the user to fund an amount they cannot. Simulate, then request close to the measured usage with headroom.

```ts
// Measure first, then request. Never ship the default with no idea.
const simulation = await connection.simulateTransaction(tx, { replaceRecentBlockhash: true });
if (simulation.value.err) throw new Error(`simulation failed: ${simulation.value.err}`);

const unitsUsed = simulation.value.unitsConsumed ?? 0;
tx.add(ComputeBudgetProgram.setComputeUnitLimit({ units: Math.ceil(unitsUsed * 1.1) }));
tx.add(ComputeBudgetProgram.setComputeUnitPrice({ microLamports: priorityFeePerCu }));
```

## Idempotency and replays

A transaction is idempotent by construction on both chains — the same signed bytes produce the same signature, and a network that has already processed that signature will not process it twice. That property is what makes a resubmission safe. It is **not** what makes a *logical* operation idempotent.

- **A signature identifies a transaction attempt, not an intent.** Two separate "withdraw 100" intents are two separate transactions and two separate transfers.
- **Where the same intent can be submitted more than once** — a retry after a timeout, a queue consumer, a user double-tap — bind the intent to a stable key: a PDA derived from an idempotency key, a nonce account, or a record with a `processed` flag checked before the transfer. `ENGINEERING-PHILOSOPHY.md` §5.3 is the worked example of this shape.
- **Never invent a nonce from a timestamp.** `RULEBOOK/SECURITY.md` §8 — randomness and time are not entropy.

## Submission, confirmation, and finality

Three different guarantees, and your consequence level picks one.

| Level | What it means | Appropriate for |
|---|---|---|
| Processed | This node has seen and executed it | Optimistic UI hints only |
| Confirmed | A supermajority of the cluster has voted on the block | Most user-facing flows |
| Finalized | The block is rooted and will not be rolled back | Settlement, anything that releases value from your side |

On the EVM, the equivalent granularity is block confirmations, and a reorg can invalidate recent blocks.

> **Never report success to a user before the commitment level your consequence requires.**

A "payment received" message at `processed` is a lie the chain may retract. A "your deposit is credited" at `confirmed` is a promise you may have to break. Decide the level per action, write it into a constant with a comment, and use it in the confirmation wait — not whatever the client defaulted to.

## Retries and when they are safe

Resubmitting the **same signed transaction** is safe and is often the right response to a dropped submission: the network deduplicates on signature, and an already-processed transaction returns an "already processed" result rather than executing twice.

Retrying is unsafe when:

- **The blockhash has expired.** The transaction will never land; build and sign a new one, with a fresh blockhash, or the user pays a fee for nothing.
- **You resubmit a transaction that reached a different cluster.** Signatures are per-cluster; a mainnet signature is not a devnet signature.
- **You "retry" by rebuilding with different parameters.** That is a new intent, not a retry. Reusing the nonce or the idempotency key is what makes it the same intent.
- **The failure was on-chain and semantic.** A reverted instruction will revert again. Fix the inputs, do not resubmit.

Cap the retries, and back off between them. A retry loop with no bound against an unresponsive RPC is a self-inflicted outage.

## Build a transaction the user can inspect

The user is authorising an on-chain action they cannot review after the fact. Your job is to make the prompt honest before they sign.

- **Resolve every account to something human-readable.** The destination is `9xQeWvG...` or the treasury multisig; the mint is USDC or an unknown token you must flag as unknown. An unresolved address in a signing prompt is a prompt the user cannot evaluate.
- **Show the amounts, the fees, and the net effect.** "Send 100 USDC, fee ~0.00005 SOL, you will have 0.3 SOL left."
- **Show what the program will do**, not what it is called. A method named `update` that drains an account is a `drain`, and the prompt should say so.
- **Warn on anything unusual**: a first-time interaction with this program, an unlimited or large approval, a destination not in the user's history, a token your metadata does not recognise.
- **Simulate before prompting.** If the simulation fails, do not ask the user to sign something you know will fail — show the failure.

The extension renders its own decoding for known programs. Your application is responsible for the rest, and for being honest when it does not know.

## Fee estimation

Estimates are estimates. Present them as estimates.

- **Simulate to get the compute usage**, then convert to a fee. An unmeasured guess is a guess.
- **Show the fiat equivalent where you have a rate, and state that the rate is a rate.**
- **Account for the failure case.** A transaction that fails still costs its fee. The user must be told that before they sign, especially for a signature they will not see the result of.
- **Prefer a fee the wallet computes** over one your application computes, when the wallet can — the wallet knows the account's actual state.

## Partial failure and what the client must show

A transaction fails. The client's job is to be specific about why and correct about the consequence.

- **Distinguish "did not submit" from "submitted and failed."** The first is a retry or a rebuild; the second is on-chain state that may have partially changed in some flows and must be re-queried, not assumed unchanged.
- **Map the error to a consequence, in plain language.** "The vault is empty." "This collection is not open yet." "The destination account must be created first." Never "Something went wrong."
- **Never leave a UI claiming success** for a transaction whose confirmation you did not observe. The optimistic-update path must have a defined rollback.
- **Correlate.** Log the signature, the simulated units, the commitment level requested, and the error. The client sees a generic message and a correlation ID; the log has the specifics (`RULEBOOK/SECURITY.md` §11).

## The client-side evidence obligation

`RULEBOOK/DELIVERY-STANDARDS.md` §5 applies to transaction work exactly as it applies to API work. For any delivery touching transaction construction, the evidence is:

- **The actual transaction, built, signed, and submitted** — the signature, and the cluster it was sent to.
- **The confirmed result at the commitment level you claimed** — the real `getTransaction` output or equivalent, copied verbatim.
- **The failure path exercised** — the transaction that failed, and what the user was shown.
- **The simulation and fee estimate you actually ran**, not the number you expected.
- **What you could not verify, and why** — an unreachable cluster, a wallet you did not have, a flow that requires a funded account you did not fund.

A recording of an expected result is not evidence. `RULEBOOK/DELIVERY-STANDARDS.md` §2.3 makes this absolute, and on-chain work has no second chance to get the number right later.

## Failure modes

- **A multi-step flow with no resumability.** Some fraction of users will be permanently stuck at step two.
- **Relying on rollback semantics you did not check for the target chain.** EVM all-or-nothing; Solana partial effects in some flows.
- **Inlining every account into a message that exceeds the size limit.** Use a lookup table, and validate the accounts it references.
- **A default compute limit with no simulation.** Opaque out-of-budget failures, or a fee the user did not consent to.
- **Retrying with a fresh blockhash and calling it a retry.** That is a new intent.
- **Declaring success at `processed`.** A lie the chain can retract.
- **A signing prompt full of unresolved base58 addresses.** The user cannot evaluate what they are authorising.
- **Optimistic UI with no rollback path.** The user's balance shows an amount they do not have.
- **"Something went wrong" as the error copy.** The user cannot act; you cannot debug.
- **An estimated fee presented as a fact.** Estimates move; say so.