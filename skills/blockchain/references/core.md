# Blockchain — Core

The entry point for blockchain work in this repository. Read this before you write a contract, a program, a wallet connection, a transaction builder, or a token. Then load the single reference that covers the subsystem you are actually changing.

A blockchain is a distributed state machine with no administrator. Everything a normal backend gets for free — a rollback, a support ticket, a hotfix, a database owner who can correct a row — a deployed program does not have. That asymmetry is the reason this skill exists and the reason it is stricter than the rest of the repository.

## What this skill covers

| Reference | Contents |
|---|---|
| `solana.md` | Solana primitives, execution and security semantics, the twelve-point design procedure, the "do not confuse" table |
| `anchor.md` | Anchor's macro system, what each constraint actually proves, PDAs, IDL and client generation, CPI, TypeScript tests |
| `smart-contract-security.md` | The cross-chain security floor, aligned to `RULEBOOK/SECURITY.md` |
| `wallet-integration.md` | Wallet adapters, connect state, signing semantics, Sign-In-With-X and its server-side verification |
| `transaction-design.md` | Atomicity, ordering, size and compute limits, submission vs confirmation vs finality, retries |
| `token-standards.md` | SPL vs ERC20/721/1155, authorities, decimals, approval hazards |
| `onchain-offchain-architecture.md` | The on/off-chain split, indexers, event design, eventual consistency |

Language depth is not duplicated here: **Solidity and the EVM live in `skills/solidity-engineering/`**, and **Rust lives in `skills/rust-engineering/`**. This skill covers the protocol, the client, and the architecture; those skills cover the language you express them in.

## When to load it

- Any `.sol`, `programs/**/*.rs`, `Anchor.toml`, `Cargo.toml` with an on-chain crate, or a deployment script is in scope.
- You are designing state that must be agreed upon by a network rather than trusted from an operator.
- You are integrating a wallet, building or signing a transaction, or reading on-chain state into an application.
- You are choosing a chain, a token standard, or an indexer.
- The question is of the form "can an attacker make this happen?" — that question is answered in `smart-contract-security.md`, and it is answered before the code, not after.

## The primitive-first rule

> **Understand the protocol before building the application. Never implement a custom program when a native program or an established standard already provides the functionality.**

Both halves are load-bearing, and the second half is the one that saves money.

**Understand the protocol first.** A framework generates the boilerplate; it does not generate the understanding. Every constraint you omit, every account you pass without checking, every authority you assume is a decision you made, whether or not you knew it was a decision. If you cannot state what the runtime does with your accounts, your operands, and your failures, you are not ready to write the program — you are ready to read `solana.md` §1 and §3.

**Do not reimplement a standard.** A hand-rolled token will be wrong in ways that matter: the approval semantics will differ subtly from what every integrator expects, the freeze authority will not behave as wallets assume, the transfer hook will be missing, and the audit surface will be your own code instead of audited code someone else maintains. The same applies to signatures, oracles, proxies, access control, and randomness. Use the native program, use OpenZeppelin, use `@coral-xyz/anchor`, and spend your attention on the part of the system that is actually your product.

Write the custom thing only when a stated requirement genuinely differs from every existing implementation, and record that as a decision with its reason (`RULEBOOK/DECISION-MAKING.md` §5). "I only needed a smaller version" is a reason. "I did not want a dependency" is not, for anything holding value.

## The chain-selection decision

The choice is driven by what the system must do, not by which chain is in the news.

| Question | Pointing to EVM | Pointing to Solana |
|---|---|---|
| Do you need to compose with existing DeFi primitives? | Yes — the deepest contract ecosystem and the most integrations | Limited — fewer, and different, primitives |
| Is the dominant flow a consumer action at high frequency and low fee? | Fees and latency are the constraint | Sub-cent fees and ~400ms slots fit |
| Who writes the code? | Solidity; `skills/solidity-engineering/` | Rust; `skills/rust-engineering/` plus `anchor.md` |
| Where does state live? | Inside the contract, priced per slot | In accounts passed per instruction |
| Failure semantics | All-or-nothing revert across the call stack | Instruction failure; transaction all-or-nothing |
| Authority model | `msg.sender`, resolved by the callee per call | Signers and constraints supplied per instruction |

Reach for a rollup only when the base layer's fee or latency is the measured blocker, and treat it as a deployment target with its own finality and bridge risk — not as a cheaper version of the same chain.

**Chain selection is a Level 3 decision** when it is fundamental infrastructure (`RULEBOOK/CORE.md` §4.2): changing it later means redeploying contracts, re-indexing, and re-integrating every wallet. Present the trade-off, get the approval, then proceed.

## The reading order within this skill

Load the minimum set the task needs (`RULEBOOK/CORE.md` §2.2), in this order:

1. **`solana.md`** for any Solana program work, **or** `solidity-engineering/references/core.md` for any contract work. One of the two is always first, and never both by default — the models are different and holding both loosely is how they get crossed.
2. **`smart-contract-security.md`** before you write value-moving code, not after. Every item in it has drained a real contract.
3. **`anchor.md`** when an Anchor macro is involved, because every constraint you omit is a check that does not exist.
4. **`transaction-design.md`** and **`wallet-integration.md`** when the work is client-side.
5. **`token-standards.md`** and **`onchain-offchain-architecture.md`** when the work touches a mint, an approval, or an indexer.

If the task is "wire a wallet connection and show a balance," you do not need the Solana primitives first — you need `wallet-integration.md`, then `token-standards.md` §"Decimals and precision" for the amount formatting, then `onchain-offchain-architecture.md` for what the balance actually means. Load proportional to consequence, and never to zero.

## The delivery bar for blockchain work

`RULEBOOK/DELIVERY-STANDARDS.md` §5 names the evidence for each work type. The blockchain-specific entries are:

- **A program or contract** — the deployed address, the toolchain and compiler/interpreter version, the verification record, and the real test output including the negative paths. Deployment is irreversible and a Level 3 decision; the address and version are part of the deliverable, not a footnote.
- **A transaction flow** — the actual signature, the cluster it was sent to, and the confirmed result at the commitment level you claimed (`transaction-design.md`).
- **An indexer** — the reconciliation output comparing it against the chain (`onchain-offchain-architecture.md`).
- **A security change** — the unauthorized request, actually sent, actually refused, with its response captured.

And the honest list: what you could not verify, and why. An unfunded test account, a wallet you did not have, a cluster that was unreachable — name it. A delivery with a credible gap is accepted and acted on; one with an invented result is a permanent loss of trust in every number you ever provided.

## A chain's account model does not transfer

This is the rule that produces the most expensive bugs in this domain, because the failure is silent: the code compiles, the tests you wrote pass, and the money is gone.

**Do not apply the EVM's model to Solana, and do not apply Solana's to the EVM.** The two systems solve overlapping problems with incompatible primitives. `solana.md` §2 and `solidity-engineering/references/core.md` carry the full comparison; the four rules that follow are the ones that get violated most often:

1. **You cannot read "the contract's data" in Solana.** There is no contract storage to read. The program is handed accounts as arguments, and every account's owner, type, and contents must be validated by your instruction — the runtime will not do it for you.
2. **You cannot pass state into an EVM contract.** The data is in storage; reading it costs gas and the caller cannot substitute it. `delegatecall` and proxies are the only mechanism that changes which storage is addressed, and both are hazards (`solidity-engineering/references/contract-architecture.md`).
3. **A revert is not a harmless no-op.** In the EVM, a reverting call unwinds the transaction and leaves the chain in the previous state — which is exactly what an attacker needs to observe a failed attempt at no state cost. In Solana, an instruction failure inside a transaction has its own consequences, and a partial multi-instruction flow must be designed around atomicity rather than assumed.
4. **Do not assume either world's concurrency.** The EVM serialises transactions through the sequencer, so the attack surface is reentrancy within a transaction. Solana executes non-overlapping accounts in parallel, so the surface also includes ordering and account contention across transactions.

When you move between the two, re-derive the rules from the model. Never carry one over.

## The twelve-point design procedure

For any Solana program, work through the twelve questions in `solana.md` §1 **before writing code**: which state belongs on-chain, which belongs off-chain, which native programs are involved, which account types, who the signers and authorities are per instruction, which PDAs and seeds, the instruction boundaries, the transaction composition, the CPIs, the validation requirements, the indexing and RPC requirements, and how every state transition and failure case is tested.

The procedure is not a formality. Each question is a decision that is expensive to get wrong, and each one has a real historical loss attached to getting it wrong. Summarising it here would invite paraphrasing it, so use the source.

For the EVM, the equivalent entry is `solidity-engineering/references/core.md` §"The EVM mental model" — five facts about storage, the call stack, adversarial callers, immutable deployment, and metered computation, from which every rule in that skill follows.

## How this skill relates to the rest of the repository

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §3 authorization, §4 validation, §5 injection, §15 review, §16 checklist. On any safety question this document governs and this skill is its implementation layer. |
| `RULEBOOK/CORE.md` | §4.2 — a contract or program deployment is an irreversible Level 3 decision. §6.2 — never invent an API, opcode, or EIP. |
| `RULEBOOK/CODE-QUALITY.md` | §3 type honesty, §4 error handling, §5 bloat, §6 dependency discipline. Applies fully to program code. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.2 correctness over superficial speed — a program that works on the happy path is worth nothing. §3 — no abstraction without two real call sites, including on-chain. |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §1's table puts money and data integrity at the top consequence tier: full suite, negative paths, security review, rollback confirmed. §5 — the evidence is a real request/response pair or a real test run, never a recollection. |
| `skills/solidity-engineering/` | EVM-side depth. Different model, same standard. |
| `skills/rust-engineering/` | The language layer for Solana programs — ownership, lifetimes, error handling. |
| `skills/testing/` | The test layers this skill's programs must satisfy; `test-strategy.md` puts money and auth at the top of the risk table. |
| `skills/backend/references/authentication.md` | What a verified wallet signature becomes on the server side. |

## Primary sources

| Source | URL |
|---|---|
| Solana Documentation | https://solana.com/docs |
| Anchor | https://www.anchor-lang.com/docs |
| SPL Token Program | https://spl.solana.com/token |
| Solana Developer Tools (web3.js, wallet adapter) | https://solana.com/docs/clients/javascript |
| Ethereum Developer Documentation | https://ethereum.org/developers/docs/ |
| Solidity Documentation | https://docs.soliditylang.org/en/latest/ |
| OpenZeppelin Contracts | https://docs.openzeppelin.com/contracts/ |
| EIPs | https://eips.ethereum.org/ |
| Wallet Standard | https://github.com/wallet-standard/wallet-standard |

**Verify the version before relying on any claim.** Toolchain APIs move faster than any reference document, and a constraint attribute, an instruction, or a program address that was correct last year may not be correct now. Check the version in the manifest you are editing, then check the docs for that version (`RULEBOOK/PROBLEM-SOLVING.md` §3, §5).

## Failure modes

- **Writing a custom token, signature scheme, or oracle** when an audited standard exists. Your implementation is the audit surface, and it will be wrong in the ways that matter.
- **Carrying one chain's model into the other.** Compiles, deploys, loses funds.
- **Treating a framework as understanding.** Anchor generates the boilerplate; it does not generate the validation you omitted.
- **Choosing a chain for familiarity.** The model mismatch costs more than the learning curve.
- **Trusting the client.** A client that validates and sends is not a validated program — anyone can call your program with a hand-built transaction.
- **Reporting success before the required commitment level.** `sendTransaction` returning a signature means the transaction was accepted for processing, nothing more.
- **Skipping the security review because the tests pass.** A passing test proves the assertions you wrote are currently true. It is not evidence of safety.
- **Deploying a contract without recording the address, the compiler/toolchain version, and the verification.** Deployment is irreversible; an undocumented deployment is an undocumented liability.