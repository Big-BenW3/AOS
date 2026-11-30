---
name: blockchain
description: Use when designing, building, or reviewing on-chain software — Solana programs and Anchor, EVM contracts and Solidity, token standards, wallet integration, transaction design, and the on-chain/off-chain split. Also use when choosing a chain, deciding what belongs on-chain, reviewing contract security before deployment, or diagnosing a transaction that reports success but has not settled.
---

# Blockchain

## 1. Skill identity and objective

This skill covers the protocol, the client, and the architecture of distributed-ledger systems: program and contract design, token standards, wallet integration, transaction construction, and the boundary between on-chain and off-chain state. Language depth is not duplicated here — Solidity and the EVM live in `skills/solidity-engineering/`, Rust in `skills/rust-engineering/`. This skill governs what you build on the chain and how you connect to it.

The governing rule:

> **Understand the protocol before building the application. Never implement a custom program when a native program or an established standard already provides the functionality.**

Both halves are load-bearing, and the second is the one that saves money. A blockchain has no administrator: no rollback, no support ticket, no hotfix, no database owner who can correct a row. That asymmetry is why this skill is stricter than the rest of the repository (`references/core.md`).

## 2. Activation conditions

Load this skill when the work involves any of:

- Any `.sol`, `programs/**/*.rs`, `Anchor.toml`, or an on-chain crate in `Cargo.toml`.
- A deployment script, a program upgrade, a contract address, or a verifier configuration.
- State that must be agreed by a network rather than trusted from an operator.
- A wallet connection, a transaction builder, a signer, or reading on-chain state into an application.
- Choosing a chain, a token standard, an indexer, or an RPC provider.
- The question "can an attacker make this happen?" — answered in `references/smart-contract-security.md`, before the code, not after.

Do not load every reference for a task that touches one subsystem. Wiring a wallet connection is `references/wallet-integration.md`, then `references/token-standards.md` §"Decimals and precision" for amount formatting, then `references/onchain-offchain-architecture.md` for what a balance means (`RULEBOOK/CORE.md` §2.2).

## 3. Engineering principles

1. **Primitive-first.** Read the chain's execution model before writing a program. If you cannot state what the runtime does with your accounts, your operands, and your failures, you are not ready to write code — you are ready to read `references/solana.md` §1 and §3.
2. **Never reimplement a standard.** A hand-rolled token gets the approval semantics, the freeze authority, and the transfer hook wrong in ways every integrator depends on, and it makes your own code the audit surface instead of audited code someone maintains (`references/core.md`).
3. **A chain's account model does not transfer.** Solana hands accounts to a program as arguments and validates nothing for you; the EVM keeps state in contract storage priced per slot. Re-derive the rules when you move between them; never carry one over (`references/solana.md` §2).
4. **Chain selection is a Level 3 decision.** Changing it later means redeploying contracts, re-indexing, and re-integrating every wallet (`RULEBOOK/CORE.md` §4.2).
5. **Deployment is irreversible and Level 3.** The deployed address, the toolchain version, and the verification record are part of the deliverable, not a footnote.
6. **A passing test proves the assertions you wrote, not that the program is safe.** The security review is a separate act (`references/smart-contract-security.md`).
7. **Never trust the client.** Anyone can call your program with a hand-built transaction; a client that validates and sends is not a validated program.
8. **Report the real commitment level.** A signature from `sendTransaction` means the transaction was accepted for processing, nothing more (`references/transaction-design.md`).

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Design | The twelve-point procedure in `references/solana.md` §1 worked before code, or the EVM mental model in `solidity-engineering/references/core.md` |
| State | What must be on-chain and what must be off-chain stated explicitly; the account types, owners, and sizes named |
| Authority | Every signer, authority, PDA, and seed enumerated per instruction, and validated in the program |
| Standards | Native programs and established standards preferred over custom implementations, with the exception recorded as a decision |
| Transactions | Atomicity, ordering, account limits, compute budget, fee estimation, and idempotency designed, not discovered |
| Client | Wallet discovery, connection state, cancellation, and partial-failure presentation designed |
| Off-chain | Indexer reconciliation against the chain, event design as the data source, cache TTLs as a stated staleness budget |
| Testing | Negative paths and invariant tests, run on a local validator and a test cluster before any mainnet deployment |
| Delivery | Address, cluster, toolchain version, verification, test output, and the honest list of what was not verified (`RULEBOOK/DELIVERY-STANDARDS.md` §5) |

## 5. Decision-making guidance

The first decision is whether the code should exist at all.

| Symptom | Correct answer |
|---|---|
| "I'll write our own token" | Not until a stated requirement genuinely differs from SPL / ERC-20 and every integrator expectation. "I only needed a smaller version" is a reason; "I did not want a dependency" is not, for anything holding value. |
| "We need a custom signature scheme / oracle / proxy / randomness source" | Not while an established, audited implementation exists. Your implementation is the audit surface. |
| "Anchor hides too much, let's write raw instructions" | Only when you can state what every constraint the macros would have generated actually proves. Read `references/anchor.md` first. |
| "Which chain?" | Driven by what the system must do — composition with existing primitives, fee and latency profile, who writes the code, where state lives, failure semantics (`references/core.md`). Level 3. |
| "A rollup would be cheaper" | Only when the base layer's fee or latency is the measured blocker, treated as a deployment target with its own finality and bridge risk. |

Mechanism decisions — which library, which cluster, which indexer, which commitment level — are Level 2: investigate, recommend, state the trade-off, proceed, record it (`RULEBOOK/DECISION-MAKING.md` §5). Program upgrades, deployments, and any migration of on-chain state are Level 3.

## 6. Native language/framework capabilities

- **Solana / Anchor** — accounts, PDAs and seeds, `#[account]` discriminators, instruction data, CPI, error codes, the IDL and generated clients (`references/solana.md`, `references/anchor.md`).
- **EVM / Solidity** — storage, the call stack, `msg.sender`, `delegatecall` and proxy hazards, upgradeable storage collisions (`skills/solidity-engineering/`).
- **Token standards** — SPL vs ERC-20/721/1155, associated token accounts, mint/freeze/thaw authority, decimals and precision (`references/token-standards.md`).
- **Client libraries and indexers** — `@solana/web3.js`, wallet adapters, viem/wagmi: transaction building, simulation, address lookup tables, fee estimation (`references/transaction-design.md`, `references/wallet-integration.md`); event design, RPC vs indexer, reconciliation against the chain, rate limits and caching (`references/onchain-offchain-architecture.md`).
- **Testing toolchains** — local validators, TypeScript tests asserting invariants, fuzzing and invariant suites at the contract layer (`skills/solidity-engineering/references/testing-and-fuzzing.md`).

## 7. Recommended implementation patterns

- **The twelve-point design procedure, before code** (`references/solana.md` §1): which state is on-chain, which is off-chain, which native programs are involved, which account types, who the signers and authorities are per instruction, which PDAs and seeds, the instruction boundaries, the transaction composition, the CPIs, the validation requirements, the indexing and RPC requirements, and how every state transition and failure case is tested. Summarising it invites paraphrasing it — use the source.
- **Validate what the runtime does not.** In Solana every account's owner, type, and contents are your program's responsibility. In the EVM, every external call is an adversary (`references/smart-contract-security.md`).
- **Checks-effects-interactions, plus a guard.** Reentrancy is a design problem before it is a code problem.
- **The on/off-chain split decided by what must be trusted.** Money movement and authority on-chain; derived, queryable, or mutable data off-chain, with events as the bridge (`references/onchain-offchain-architecture.md`).
- **A transaction the user can inspect.** Human-readable summary, expected account and balance changes, fee estimate, and a defined presentation of partial failure (`references/transaction-design.md`).
- **An idempotency and replay story** for every acting flow, with safe-retry rules stated rather than assumed.
- **A security review before delivery**, with findings recorded — including "nothing found" (`RULEBOOK/SECURITY.md` §15).

## 8. Anti-patterns

- **A custom token program** written because a dependency was unwanted — the audit surface is now your code, and the approval semantics are wrong in the ways integrators depend on.
- **Passing accounts without checking the owner** — the runtime does not do it for you:

```rust
// Bad: the "vault" account is accepted from any program — the attacker supplies their own
pub fn withdraw(ctx: Context<Withdraw>) -> Result<()> {
    let vault = &mut ctx.accounts.vault;
    **ctx.accounts.to.try_borrow_mut_lamports()? += vault.amount;
    vault.amount = 0;
    Ok(())
}

// Good: the account's owner is asserted, and the authority is a Signer equal to config.authority
pub fn withdraw(ctx: Context<Withdraw>) -> Result<()> {
    require_keys_eq!(ctx.accounts.vault.owner, ctx.program_id, VaultOwnerMismatch);
    require_keys_eq!(ctx.accounts.config.authority, ctx.accounts.authority.key(), BadAuthority);
    // checks, then the effect — never the reverse order
}
```

- **Reporting a signature as settlement** — `sendTransaction` returned, so the UI says "confirmed" before the commitment level was reached.
- **Assuming a UI-validated client protects the program.** Anyone can call it with a hand-built transaction.
- **Carrying the EVM model into Solana**, or the reverse: reading "the contract's data" that does not exist, or expecting a revert to unwind a multi-instruction flow atomically.
- **Deploying without recording the address, the toolchain version, and the verification.**
- **An unbounded loop over attacker-supplied accounts**, which is a griefing primitive.
- **Skipping the security review because the tests pass.**

## 9. Good and bad examples

### Bad — no authority validation, unchecked external call, trust in the client

```rust
// Solana: the "admin" instruction accepts any signer and any account
#[derive(Accounts)]
pub struct SetFee<'info> {
    #[account(mut)]
    pub config: Account<'info, Config>,   // no `has_one = authority`, no `constraint`
    pub authority: AccountInfo<'info>,    // not even a Signer
}

pub fn set_fee(ctx: Context<SetFee>, new_fee: u64) -> Result<()> {
    ctx.accounts.config.fee = new_fee;    // anyone, any config
    Ok(())
}
```

```solidity
// EVM: the external call happens before the state is settled, so reentry sees a stale balance
function withdraw(uint256 amount) external {
    require(balances[msg.sender] >= amount);
    (bool ok, ) = msg.sender.call{value: amount}("");   // untrusted reentry here
    require(ok, "transfer failed");
    balances[msg.sender] -= amount;      // too late: already re-entered
}
```

### Good — signer and owner validated, state settled before the external call

```rust
#[derive(Accounts)]
pub struct SetFee<'info> {
    #[account(mut, has_one = authority)]          // config.authority == authority.key()
    pub config: Account<'info, Config>,
    pub authority: Signer<'info>,                // must have signed this instruction
}

pub fn set_fee(ctx: Context<SetFee>, new_fee: u64) -> Result<()> {
    ctx.accounts.config.fee = new_fee;           // reached only with both checks held
    Ok(())
}
```

```solidity
function withdraw(uint256 amount) external {
    require(balances[msg.sender] >= amount);
    balances[msg.sender] -= amount;      // effects settled first
    (bool ok, ) = msg.sender.call{value: amount}("");   // interaction last
    require(ok, "transfer failed");
}
```

Full constraint semantics, the CPI hazards, and the replay and front-running cases are in `references/smart-contract-security.md` and `references/anchor.md`.

## 10. Performance considerations

- **Compute-unit and gas budgets are a design constraint.** Exceeding them fails the transaction; the budget and the prioritisation fee are part of the design, not a tuning step (`references/transaction-design.md`).
- **Account limits and lookup tables.** Transactions are size-bounded; use ALTs deliberately and measure what they buy. Fees are user-visible — estimate before submitting and show the estimate rather than discovering it on failure.
- **Off-chain is where scale lives.** Event-driven indexing, reconciliation, and caching keep RPC rate limits from becoming the system's ceiling (`references/onchain-offchain-architecture.md`).
- **Measure on the target cluster.** Local validator behaviour is not mainnet behaviour; a test-cluster run before a mainnet deployment is the evidence.

## 11. Security considerations

`RULEBOOK/SECURITY.md` governs; `references/smart-contract-security.md` is its implementation layer for this domain.

- **Access control and authority validation first.** Missing signer and owner checks are the highest-frequency total loss in the domain.
- **Arithmetic, oracles, flash loans, arbitrary CPI, signature replay, front-running, timestamp misuse, unbounded loops, account-data aliasing and revival, unsafe raw pointers, upgradeability storage collisions** — each has a section, and each has drained a real contract.
- **The client is never the boundary.** Validation, authorization, and secrets belong server-side; a verified wallet signature is an authentication input, not a session (`references/wallet-integration.md`, `RULEBOOK/SECURITY.md` §3.1).
- **A security review precedes any deployment or money-moving change** (`RULEBOOK/SECURITY.md` §15), with the negative paths actually executed — the unauthorized instruction, sent and refused.
- Where this skill and `RULEBOOK/SECURITY.md` appear to conflict, **SECURITY holds** and the conflict is reported (`RULEBOOK/CORE.md` §7).

## 12. Testing expectations

- **Negative paths are the point.** For every authority, signer, and ownership check, the test that omits it and fails (`references/smart-contract-security.md`).
- **Invariant and fuzzing suites at the contract layer** (`skills/solidity-engineering/references/testing-and-fuzzing.md`), and invariant tests for Solana programs (`references/anchor.md`).
- **Local validator, then a test cluster, then mainnet** — the deployment path is rehearsed, not attempted once.
- **Test the failure and retry paths of the client**: dropped transaction, expired blockhash, partial multi-instruction failure, user cancellation (`references/transaction-design.md`).
- **Evidence owed** (`RULEBOOK/DELIVERY-STANDARDS.md` §5): the deployed address, the cluster, the toolchain version, the verification record, the actual test output including negative paths, and for a transaction flow the real signature and the confirmed result at the claimed commitment level.
- **For anything holding value**, the minimum verification is the full suite, new tests including negative paths, a security review, inspected logs, and a confirmed rollback (`RULEBOOK/DELIVERY-STANDARDS.md` §1).

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §3, §4, §5, §15, §16 — governs every safety question in this domain |
| `RULEBOOK/CORE.md` | §4.2 deployment and chain selection are Level 3; §6.2 never invent an API, opcode, or EIP |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §1's top consequence tier for money and data integrity; §5 the evidence owed |
| `RULEBOOK/CODE-QUALITY.md` | §3 type honesty, §4 error handling, §5 bloat, §6 dependency discipline — applies fully to program code |
| `skills/solidity-engineering/` | EVM-side depth: Solidity, the EVM model, contract architecture, gas, fuzzing |
| `skills/rust-engineering/` | The language layer for Solana programs — ownership, lifetimes, error handling |
| `skills/backend/references/authentication.md` | What a verified wallet signature becomes on the server side |
| `skills/frontend/`, `skills/design/` | The client surface; a wallet connection is an unauthenticated session until a signature is verified server-side |
| `skills/testing/`, `skills/system-design/references/queues-and-messaging.md` | The layers a program's suite must satisfy; the queue and event patterns behind an indexer |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry doc: the primitive-first rule, the chain-selection decision, the loading order, the delivery bar, the non-transferable account models, and the twelve-point procedure's location | Starting any blockchain work |
| `references/solana.md` | Solana primitives, execution and security semantics, the mandatory twelve-point design procedure, the "do not confuse these" table, the EVM comparison, testing expectations | Any Solana program work — read first, never both models loosely |
| `references/anchor.md` | What Anchor's macros actually prove, the account-validation system, PDAs, discriminators, instruction data, error codes, CPI, the IDL and client generation, the revival rule, TypeScript invariant tests | Any Anchor program, or before deciding to drop it |
| `references/smart-contract-security.md` | The cross-chain security floor: access control, reentrancy, missing signer and owner validation, arithmetic, oracles, flash loans, arbitrary CPI, replay, front-running, timestamps, griefing, aliasing, storage collisions, the pre-delivery review | Before you write value-moving code, not after |
| `references/token-standards.md` | Fungible/non-fungible/semi-fungible, SPL vs ERC-20/721/1155, associated token accounts, mint/freeze/thaw authority, metadata risk, decimals and precision, approval and allowance hazards, royalty reality | Any mint, approval, or balance display |
| `references/transaction-design.md` | Atomicity, instruction ordering, account limits and lookup tables, compute budgets and fees, idempotency and replays, submission vs confirmation vs finality, safe retries, building an inspectable transaction, partial-failure presentation, the client-side evidence obligation | Any transaction flow or client integration |
| `references/wallet-integration.md` | What a wallet is, adapters and discovery, connect/disconnect state, signing messages vs transactions, Sign-In-With-X and its server-side verification, error and cancellation handling, why a wallet connection is an unauthenticated session | Any wallet connection or authentication flow |
| `references/onchain-offchain-architecture.md` | What must be on-chain vs off-chain, event design as the off-chain data source, RPC vs indexer, caching and rate limits, eventual consistency and what the user sees, verifying indexer correctness against the chain | Any indexer, cached read, or off-chain data path |

## 15. Completion and quality criteria

Blockchain work is complete when:

- [ ] The design procedure was worked before code, and every question in it has an answer that can be stated.
- [ ] No native program or established standard was reimplemented; any custom code has a recorded decision with its reason.
- [ ] Every signer, authority, PDA, seed, account owner, and account type is validated by the program, not assumed from the caller.
- [ ] The on-chain/off-chain split is stated, and the off-chain data source reconciles against the chain.
- [ ] Negative paths were executed: the unauthorized instruction, sent and refused, with its response captured.
- [ ] Invariant and fuzz tests exist for the money-moving paths and pass on a local validator and a test cluster.
- [ ] Every failure mode has defined behaviour — partial failure, retry, replay, cancellation, fee exhaustion.
- [ ] The deployment address, cluster, toolchain version, and verification record are recorded.
- [ ] A `RULEBOOK/SECURITY.md` §15 review was performed with findings recorded, including "nothing found."
- [ ] The authority level was respected: chain selection, deployment, and on-chain migration were approved before execution.
- [ ] What could not be verified is named — an unfunded account, a wallet you did not have, a cluster that was unreachable (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2).