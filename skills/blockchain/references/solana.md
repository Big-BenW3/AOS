# Solana — Primitives, Execution and Security Semantics

Solana is not Ethereum with different syntax. Its account model, its execution model, and its failure modes are different, and applying an EVM mental model to Solana produces programs that compile, deploy, and lose funds.

This document explains the primitives and their semantics. Framework code is not the point — Anchor is a tool, not a substitute for understanding what the runtime is doing with your accounts.

**Reference sources:** Solana docs https://solana.com/docs · Anchor https://www.anchor-lang.com/docs

## 1. The mandatory design procedure

Before writing any Solana program, work through these twelve questions in order. Each one is a decision that is expensive to get wrong.

1. **Which state belongs on-chain?** Only state that must be *agreed upon by the network*: ownership, balances, authority, and the invariants that must be enforced without trusting an operator. Everything else is cheaper and safer off-chain.
2. **Which state belongs off-chain?** Derived data, display data, indexes, history. If it can be reconstructed from on-chain state or an event log, it does not belong in an account.
3. **Which native programs are involved?** Token Program, Token-2022, Associated Token Program, System Program, Memo, Address Lookup Table. **Do not implement a custom program when an existing native program or well-established standard already provides the required functionality.** A hand-rolled token that reimplements SPL semantics will be wrong in ways that matter.
4. **Which are the relevant account types?** Program-owned data accounts, PDAs, token accounts (ATA or not), system accounts, sysvars.
5. **Who are the signers and authorities?** Per instruction, not per program. A missing signer check is the Solana equivalent of an authorization bypass.
6. **Which PDAs, and what seeds?** Seed derivation is your index. If a seed is derived from user input without validation, you have an account-collision or spoofing vulnerability.
7. **What are the instruction boundaries?** One instruction, one responsibility. Each instruction needs its own explicit authority and validation analysis.
8. **What is the transaction composition?** How many instructions, what they share, what happens if one fails mid-transaction.
9. **Are there CPIs?** Which programs are called, under what authority, with what accounts passed. **A CPI executes in the context of the *calling* program's derived signers** — understand what that means for your checks before you write the call.
10. **What are the validation and security requirements?** See §4.
11. **What are the indexing and RPC requirements?** If state must be *queryable* (history, aggregates, search), plan the indexer now — not after the program is frozen.
12. **How are state transitions and failure cases tested?** Every instruction, every authority path, every invalid input, every account that should be rejected.

## 2. Do not confuse these

These pairs are the commonest source of real Solana bugs. Each one is a semantic difference, not a naming quibble.

| Do not confuse | Because |
|---|---|
| **A PDA with a keypair** | A PDA has no private key. It is derived from seeds and a program ID, and only that program can sign for it. A keypair account is held by someone; a PDA is *owned by the program's logic*. If you expect a human to be able to sign for a PDA, your model is wrong. |
| **A program-owned account with a system-owned account** | A System Program account is owned by the System Program and can be assigned and transferred; a program-owned account is owned by your program and its data layout is yours to define and yours to validate. Assuming System semantics on a program-owned account means skipping validation. |
| **A wallet with an application user profile** | A wallet is a keypair address. A user profile is application state that *references* a wallet. Users have many wallets; your application has one notion of identity. Conflating them loses users when they change wallets. |
| **An instruction with a transaction** | An instruction is one operation. A transaction is a container of instructions that either all succeed or all fail atomically. Multi-step flows that need partial progress must be designed around this — or deliberately split across transactions with explicit resumability. |
| **On-chain data with indexed off-chain data** | On-chain is authoritative, expensive, and slow to read. An indexer's view is fast, rich, and *eventually consistent*. Never treat an indexer's record as the source of truth for a decision the on-chain program must enforce. |
| **Transaction submission with confirmed execution** | `sendTransaction` returning a signature means the transaction was accepted for processing. It does **not** mean it landed, and it certainly does not mean it succeeded. Commitment levels (`processed` → `confirmed` → `finalized`) have different guarantees for different consequences. **Never report success to a user before the commitment level your consequence requires.** |

## 3. Account ownership and validation

Every instruction that reads or writes an account must establish, explicitly, that the account is what it claims to be.

**The required checks:**

- **Owner check** — the account is owned by the program you expect, not by another program that happens to have a compatible layout.
- **Signer check** — the authority for this operation actually signed *this* transaction.
- **PDA/seed check** — the account was derived from the seeds your logic requires, so it cannot be substituted.
- **Discriminator check** — for typed accounts, the account's type discriminator matches what this instruction expects.
- **Data validation** — the account's *contents* satisfy the invariants this instruction assumes (not just that the data parses).

A check is only a check if the *program* performs it. A client that validates and sends is not a validated program — anyone can call your program with a hand-built transaction.

## 4. Security semantics

Aligns with `RULEBOOK/SECURITY.md`. Solana-specific items:

| Concern | Requirement |
|---|---|
| **Missing signer validation** | The most common critical bug. Every authority transition requires a signer check, server-side equivalent of `RULEBOOK/SECURITY.md` §3. |
| **Missing owner validation** | Reading an account owned by an attacker program with a forged layout. Always verify the owner. |
| **Seed collisions** | Seeds that include user-controlled input must be bounded, validated, and non-ambiguous, or one user's account can be reached through another's seeds. |
| **Arbitrary CPI / program substitution** | When you pass an account representing a program, verify its address against the known address. Never trust a caller-supplied program ID. |
| **Account closing / revival** | A closed account whose lamports are zeroed and reassigned can be revived in the same transaction. Follow the current safe closing pattern; do not roll your own. |
| ** Rent / lamport draining** | Understand rent-exemption thresholds and that zeroing an account's balance has consequences beyond "it's empty." |
| **Integer overflow** | Checked arithmetic for balances, amounts, and time values. Solidity's 0.8 checked math has no Solana equivalent by default — you provide it. |
| **Reentrancy via CPI** | Cross-program invocations can re-enter your instruction. Maintain checks-effects-interactions ordering inside your program too. |

## 5. On-chain / off-chain architecture

A Solana application is at least two systems: the program and the client, and usually a third: the indexer.

```mermaid
graph LR
    C[Client / Wallet] -->|signed transaction| R[RPC / validator]
    R -->|executes| P[Program on-chain state]
    P -->|account data + logs| R
    R -->|websocket / logs| I[Indexer]
    I -->|query API| C
    P -->|authoritative| A[Invariants enforced here]
    I -->|fast reads, history| C
```

The rule that follows: **the on-chain program is the only place an invariant is enforced; the indexer is the only place a query is fast.** Never enforce an invariant only in the indexer. Never serve a business decision from the indexer without acknowledging its eventual consistency.

## 6. EVM is a different model

For EVM and Solidity, **do not transfer Solana's account model**, and the reverse holds equally.

| Concept | Solana | EVM |
|---|---|---|
| Where code lives | In executable accounts (programs) | In contract accounts with bytecode |
| Where data lives | Separate accounts, passed per instruction | Storage inside the contract |
| Address derivation | PDAs from seeds + program ID | `CREATE`/`CREATE2` from deployer + nonce/salt |
| The execution unit | Instruction inside an atomic transaction | Message call inside a transaction |
| The failure granularity | Instruction fails; the transaction fails atomically | Call fails; the transaction can revert entirely |

**Research each target blockchain independently.** The reference material must explain actual execution and security semantics, not merely show framework code — see `skills/solidity-engineering/` for EVM-side depth and `skills/blockchain/references/smart-contract-security.md` for the shared security floor.

## 7. Testing expectations

Per `RULEBOOK/DELIVERY-STANDARDS.md`, an untested program is not delivered.

- **Every instruction, every authority path** — the authorized caller *and* the unauthorized one that must be rejected.
- **Every account substitution attempt** — wrong owner, wrong PDA, wrong discriminator.
- **Every arithmetic boundary** — overflow, underflow, zero, max.
- **Every failure case** — the instruction must fail, not succeed silently.
- **Time and slot-dependent logic** — tested at and past the boundary.
- **CPIs** — including a program that misbehaves on the way back.

Evidence for a delivery is actual test output and, where applicable, the deployed program address and verified behaviour — not a claim that the logic is straightforward.

## 8. Failure modes

- **Treating submission as execution** — a returned signature means accepted for processing, not landed, and certainly not successful.
- **Missing signer validation** — the commonest critical Solana bug.
- **Missing owner validation** — reading an attacker's account with a forged but compatible layout.
- **Unvalidated seed derivation** — one user's account reached through another's seeds.
- **A caller-supplied program ID trusted in a CPI.**
- **Unchecked arithmetic** on balances, amounts, and time values.
- **A closed account assumed gone** — revival within the same transaction.
- **A wallet treated as a user identity.**
- **An indexer's record treated as authoritative** for a decision the chain enforces.
- **Unbounded growth in an account** with no rent or size plan.
- **A multi-step flow assumed atomic** across instructions that cannot be.

## 9. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | The security floor this document specialises |
| `RULEBOOK/DELIVERY-STANDARDS.md` | The evidence bar for program delivery |
| `skills/blockchain/references/smart-contract-security.md` | Cross-chain security floor |
| `skills/blockchain/references/anchor.md`, `transaction-design.md`, `wallet-integration.md`, `token-standards.md`, `onchain-offchain-architecture.md` | The other blockchain references |
| `skills/solidity-engineering/references/` | The EVM counterpart — different model, same standard |