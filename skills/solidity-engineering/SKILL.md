---
name: solidity-engineering
description: Solidity and EVM contract engineering — the EVM execution model, storage layout and gas, contract architecture and upgradeability, access control, error handling, reentrancy and exploit-prevention patterns, and invariant/fuzz testing. Load when writing, reviewing, auditing, or deploying an EVM smart contract.
---
# Solidity Engineering

## 1. Skill identity and objective

This skill makes an agent write Solidity as a contracts engineer, not as a web backend developer writing in an unfamiliar syntax. It covers the language, the EVM execution model underneath it, and the failure modes that have cost the ecosystem billions.

The core objective: **understand the implications of every external call and every storage operation.** Solidity has no guard rails that carry over from other languages. A general-purpose coding instinct — trust the function signature, assume reads are free, assume arithmetic is checked by default, assume an array loops until empty — is wrong here in ways that are expensive and irreversible.

This skill never contradicts `RULEBOOK/SECURITY.md`. On any safety question, SECURITY governs and this skill is its implementation layer (SECURITY §3.1, §16, §17).

## 2. Activation conditions

Load this skill when the work involves any of:

- `.sol` files, `foundry.toml`, `hardhat.config.*`, Truffle, or a Solidity `pragma`.
- Contract design, inheritance, libraries, proxies, or upgradeability.
- Storage layout, gas optimisation, or `unchecked` blocks.
- Access control, ownership, roles, timelocks, multisig.
- Reentrancy, oracle design, signature verification, front-running, or any security review of deployed code.
- ERC-20/721/1155 interactions, `approve`/`allowance`, receiver hooks.
- Solidity deployment, verification, or fork testing.

Do not assume Solana knowledge transfers. The account model and the execution model differ fundamentally — see §6.1 and `skills/blockchain/references/solana.md`.

## 3. Engineering principles

1. **The EVM is a hostile environment, not a runtime.** Every caller, every external contract, and every byte of calldata is adversarial. There is no "internal caller only" — a public function is reachable by anyone.
2. **Understand every external call before writing it.** An external call hands control to arbitrary code that may reenter, consume all forwarded gas, revert, or be a contract whose behaviour changes between deployments. State what the callee can do to you.
3. **Understand every storage operation.** `SSTORE` dominates contract cost. A write in a loop is a cost that scales with input, and an attacker controls the input.
4. **Never transplant general-purpose-language patterns.** Loops that are fine in Python are DoS vectors. Function signatures do not imply behaviour. Reverts do not imply honesty.
5. **Frontend visibility is never authorization** (RULEBOOK/SECURITY.md §3.1). A contract whose only check is "the UI hides the button" is an unauthenticated admin surface.
6. **Prefer a vetted library over your own implementation** for anything security-critical. OpenZeppelin's `Ownable`, `ReentrancyGuard`, `ECDSA`, and `MerkleProof` exist because writing them is a well-documented way to lose funds.
7. **Correctness outranks gas.** An `unchecked` block that saves 30 gas and admits an underflow is a defect, not an optimisation. RULEBOOK/ENGINEERING-PHILOSOPHY.md §2.3.
8. **Every state-changing function gets an authorisation analysis.** "Who can call this, what can they cause, what do they gain?" is a required line in review, not an optional one (SECURITY §3.2).
9. **Deployment is irreversible.** A veteran contract is a permanent commitment. A Level 3 decision (RULEBOOK/CORE.md §4.2). Treat the address, the compiler version, and the verification as part of the deliverable.

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Visibility | Every function has explicit, justified visibility. Default to the narrowest. Never `public` on everything. |
| Mutability | `view`/`pure` declared where they hold — the compiler enforces them and they are documentation. |
| State changes | Checks-effects-interactions ordering on every function that transfers value. |
| External calls | Named in review: what the callee is, what it can do to this contract, what happens on revert. |
| Reentrancy | A guard on every function that makes an external call or that reads state an external call could invalidate. |
| Access control | Explicit model, deny by default, negative path tested with a real unauthorized call. |
| Arithmetic | Solidity 0.8 checked math by default. `unchecked` only with a stated, proven bound. |
| Errors | Custom errors for validation; `assert` for invariants only, never on user input. |
| Storage | Packed, minimal, and never iterating unboundedly over a user-controlled array. |
| Oracles | No price, outcome, or randomness derived from on-chain state an attacker controls. |
| Compiler | Pinned pragma and pinned compiler version in the build config. |
| Upgrades | Storage layout documented and forward-compatible; initialiser protected. |
| Testing | Invariants asserted; the negative authorisation path tested. |

## 5. Decision-making guidance

| Situation | Decision | Why |
|---|---|---|
| A value must never change after deployment | Immutable constant in the contract. No admin setter. | An admin setter is a permanent trust assumption and a Level 2 decision at minimum. |
| Logic will change after deployment | Upgradeable proxy, documented, with an explicit owner and a timelock | This is a Level 3 decision and a permanent architectural commitment. |
| A helper is used by several contracts | Library, `internal` or `external` on the specific basis of call-site cost | A library is a different deployment decision from an internal function. |
| A loop over a user-supplied array | Cap the length, or paginate, or move off-chain | Unbounded loops over attacker-controlled length are a DoS vector with a real cost. |
| A price is needed | A manipulation-resistant oracle with a stated staleness and deviation policy, never a spot price | Spot prices from a single pool are flash-loanable. |
| Randomness is needed | A verifiable randomness service. Never `block.timestamp`, `blockhash`, or `prevrandao` pre-mix | All are miner/proposer-influenced. |
| A signature must be verified | EIP-712 typed data with a domain separator and nonce | Raw `ecrecover` without a domain binds a signature to every chain and contract. |
| Push or pull for payments | Pull (a `withdraw` pattern) over push (iterating a payout list) | Push fails when one recipient reverts; pull also kills the reentrancy incentive. |
| Storage or calldata for read-only params | `calldata` | Cheaper, and it cannot be mutated. |
| An upgrade is "safe" | Record the storage layout diff and the test that proves it | Storage collisions are silent and permanent. |

## 6. Native language and framework capabilities

### 6.1 The EVM is not the Solana account model

Two different execution models. Confusing them produces contracts that do not work.

| Aspect | EVM (this skill) | Solana (`skills/blockchain/references/solana.md`) |
|---|---|---|
| Program state | Contract's own storage, addressed by slot | Accounts passed as arguments, owned by a program |
| Execution | One synchronous call stack per transaction, revert unwinds all state | Programs per instruction; a failed instruction fails only its own part in some flows |
| Fees / gas | Metered per opcode; caller pays | Fixed per-signed-instruction model, compute-unit budget |
| Authority | `msg.sender`, per-transaction, enforced by the callee | Account signers and constraints passed per instruction |
| Failure semantics | All-or-nothing revert by default | Instruction-level failure, partial effects possible |

**Never apply a Solana rule to an EVM contract or vice versa.** If a pattern appears in both worlds, its reason rarely does. Cross-reference `skills/blockchain/references/smart-contract-security.md` for the ledger-agnostic rules and `skills/blockchain/references/solana.md` before importing anything.

### 6.2 What the language gives you

- **Checked arithmetic by default (0.8.x).** Overflow/underflow reverts. `unchecked` is an explicit opt-out.
- **Custom errors.** Cheaper than revert strings and typed at the ABI. `error Unauthorized(address caller);`
- **`abi.encodeCall`** — encodes a call with argument type-checking against the function signature, which prevents the collision hazard of manual `abi.encodeWithSelector` with dynamic types (version-dependent; see `solidity-fundamentals.md`).
- **`immutable` and `constant`** — compile-time constants and constructor-set immutables, stored in code not storage.
- **Transient storage (`tstore`/`tload`)** — per-transaction storage, cleared at the end of the transaction. The correct place for reentrancy locks and callback guards (version-dependent).
- **View/pure enforcement** — the compiler rejects state access in a `pure` function.
- **`try/catch`** on external calls, with typed compile-time error catching.
- **Libraries with `internal` functions** — inlined into the calling contract's bytecode; `external`/`public` library functions are `delegatecall`ed.

### 6.3 When to reach for OpenZeppelin rather than writing it yourself

Use OpenZeppelin Contracts (https://docs.openzeppelin.com/contracts/) for: access control (`Ownable`, `Ownable2Step`, `AccessControl`, `AccessManager`), reentrancy guards, ERC-20/721/1155 bases, `ECDSA`, `MerkleProof`, safe arithmetic wrappers, proxy contracts and upgrade machinery, `SafeCast`, and `Address.sendValue`.

Write it yourself only when the requirement genuinely differs from any of those, when the dependency's own audit history is unsuitable, or when a code-size constraint forbids it — and then record the decision with the reason (RULEBOOK/DECISION-MAKING.md §5).

References: https://docs.soliditylang.org/en/latest/ · https://docs.soliditylang.org/en/latest/security-considerations.html · https://ethereum.org/developers/docs/

## 7. Recommended implementation patterns

**Checks-effects-interactions plus a reentrancy guard.**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {CustomError} from "./Errors.sol";

contract Vault is ReentrancyGuard {
    mapping(address => uint256) public balances;
    event Withdrawn(address indexed who, uint256 amount);

    function withdraw(uint256 amount) external nonReentrant {
        // 1. Checks
        uint256 bal = balances[msg.sender];
        if (amount == 0 || amount > bal) revert InsufficientBalance(msg.sender, bal, amount);

        // 2. Effects
        balances[msg.sender] = bal - amount;

        // 3. Interaction
        emit Withdrawn(msg.sender, amount);
        (bool ok, ) = msg.sender.call{value: amount}("");
        if (!ok) revert TransferFailed(msg.sender, amount);
    }
}
```

**Errors as a typed contract surface.**

```solidity
// Errors.sol
error Unauthorized(address caller);
error InsufficientBalance(address account, uint256 have, uint256 want);
error StalePrice(uint256 updatedAt, uint256 maxAge);
```

**Custom-error-driven authorisation, deny by default.**

```solidity
function setFee(uint256 newFee) external onlyOwner {
    if (newFee > MAX_FEE) revert FeeTooHigh(newFee);
    fee = newFee;
    emit FeeUpdated(newFee);
}
```

**Pull over push for payouts.**

```solidity
mapping(address => uint256) public claimable;

function claim() external nonReentrant {
    uint256 amount = claimable[msg.sender];
    if (amount == 0) revert NothingToClaim();
    claimable[msg.sender] = 0;
    (bool ok, ) = msg.sender.call{value: amount}("");
    if (!ok) revert TransferFailed(msg.sender, amount);
}
```

## 8. Anti-patterns

```solidity
// BAD: authorisation decided by a client-side flag and checked once.
function withdraw() external {
    require(balances[msg.sender] > 0, "no balance");
    (bool ok, ) = msg.sender.call{value: balances[msg.sender]}("");
    require(ok, "send failed");
}
// No ownership, no CEI — state read after the external call, reentrant.

// GOOD: deny by default, correct ordering, custom error, real check.
```

```solidity
// BAD: `tx.origin` auth.
function sweep() external {
    require(tx.origin == owner, "not owner");     // phishable via any intermediary contract
}

// GOOD: msg.sender, checked against stored role.
```

```solidity
// BAD: unbounded loop over an attacker-supplied array.
function payAll(address[] calldata recipients) external {
    for (uint256 i; i < recipients.length; ++i) {
        payable(recipients[i]).transfer(amount);
    }
}
// Griefing via a long array; one reverting recipient blocks everyone.

// GOOD: pull pattern — recipients claim, no iteration.
```

```solidity
// BAD: reading a pool's spot balance as a price.
function price() public view returns (uint256) {
    (uint256 r0, uint256 r1, ) = pair.getReserves();
    return (r0 * 1e18) / r1;
}
// A flash loan moves the reserves inside the same transaction.

// GOOD: a manipulation-resistant oracle with staleness checks. RULEBOOK/SECURITY §2.
```

```solidity
// BAD: `block.timestamp` as randomness.
uint256 seed = uint256(keccak256(abi.encode(block.timestamp, block.prevrandao)));
// Proposer-influenceable. A verifiable random source is required for anything of value.
```

```solidity
// BAD: unchecked arithmetic "for gas".
uint256 bal = balances[msg.sender];
unchecked { balances[msg.sender] = bal - amount; }    // no checked subtraction
// An underflow wraps to a massive balance. Only with a proven bound is this legal.
```

## 9. Good and bad examples

**Storage packing.**

```solidity
// BAD: three slots.
contract Bad {
    uint256 a;      // slot 0
    uint256 b;      // slot 1
    address owner;  // slot 2
    bool paused;    // slot 3
}

// GOOD: two slots — a, (b,paused) and owner, with 168 bits unused but the
// bool costing nothing.
contract Good {
    uint256 a;            // slot 0
    uint256 b;            // slot 1, lower half
    bool paused;          // slot 1, upper byte — shares a slot with b
    address owner;        // slot 2
}
```

**Upgrade safety.**

```solidity
// BAD: constructor sets state in an upgradeable contract.
contract BadProxy {
    address public owner;
    constructor() { owner = msg.sender; }        // never runs in the proxy's context
}

// GOOD: initialiser with front-running protection.
contract GoodProxy {
    address public owner;
    function initialize(address newOwner) external {
        require(owner == address(0), "already initialised");
        require(newOwner != address(0), "zero owner");
        owner = newOwner;
    }
}
```

## 10. Performance considerations

- **Optimisation order: algorithm, architecture, storage, then bytecode.** A cheaper algorithm or a smaller state footprint beats any bytecode trick (RULEBOOK/ENGINEERING-PHILOSOPHY.md §2.11).
- **`SSTORE` and `SLOAD` dominate.** Removing one storage write is worth more than removing ten opcodes. Cache storage reads in locals.
- **`calldata` over `memory`** for read-only external parameters.
- **Custom errors over revert strings** — the dynamic string is ABI-encoded at runtime.
- **Short-circuit ordering** in `&&`/`||`, with the cheapest and most-likely-failing check first.
- **`immutable`/`constant`** for values set at construction or known at compile time.
- **Events for off-chain data.** Data that never touches storage does not pay `SSTORE`.
- **Readability outranks micro-optimisation.** A comment stating what is optimised and why is required for any non-obvious trick (ENGINEERING-PHILOSOPHY §2.3).

Gas figures are deliberately absent from this skill. They change per hard fork; verify against the current gas schedule before quoting a number in a report.

## 11. Security considerations

This section is an index, not a substitute for `references/security-patterns.md`.

- **Reentrancy** — checks-effects-interactions plus a guard, including cross-function and read-only reentrancy.
- **Access control** — `msg.sender`, never `tx.origin`; initialisers protected; ownership renouncement is irreversible.
- **Oracles** — no spot price, no single-source dependence, staleness and deviation checks.
- **Flash loans** — anything that depends on a balance or a price at one instant is attackable.
- **Griefing and DoS** — unbounded loops, unbounded gas forwarding, payable receivers that revert.
- **Signatures** — EIP-712 domain separators, nonces, replay across chains and forks.
- **Front-running** — commit-reveal where the transaction's value depends on its secrecy.
- **Arithmetic** — 0.8 checked math, and a stated bound for every `unchecked`.
- **Approvals** — ERC-20 approve-to-zero-then-set front-running; `forceApprove` where the library supports it.
- **Receiver hooks** — `onERC721Received` / `onERC1155Received` reentrancy.
- **Upgradeability** — storage collisions, uninitialised implementations, `delegatecall` to untrusted targets.
- **`RULEBOOK/SECURITY.md` alignment** — §3.1 (frontend visibility is never authorisation), §16 (pre-delivery checklist), §17 (prohibited behaviours). A security review is required before any delivery of contract code (SECURITY §15).

## 12. Testing expectations

- **Unit tests** for every function's normal path, boundary, and revert path. Foundry (`forge test`, `test`/`assertRevert`-style with `vm.expectRevert`) or Hardhat equivalents.
- **The negative authorisation path must actually run.** An unauthorized call must be attempted and must revert. SECURITY §3.2.
- **Invariant tests / stateful fuzz tests.** Assert protocol-level invariants across a random sequence of calls — the highest-value test class for a contract.
- **Fork tests** against the real deployed dependencies, at the deployed addresses and versions.
- **Differential testing** between an optimised and a reference implementation where gas work was done.
- **Static analysis** (Slither, Mythril) run and their findings triaged — they are leads, not proof.
- **What a test must prove:** that the failure mode is unreachable, not only that the happy path passes.
- **Coverage is a weak signal.** 100% line coverage of an under-specified assertion set proves nothing.
- **Evidence bar** (RULEBOOK/DELIVERY-STANDARDS.md): real test output, the deployed address, the on-chain verification record, and the invariants asserted. Never estimate a test result.

## 13. Related skills

| Document | Relationship |
|---|---|
| `skills/solidity-engineering/references/core.md` | The entry point: EVM vs Solana mental model, scope, when to use OpenZeppelin. Read first. |
| `skills/blockchain/references/smart-contract-security.md` | The chain-agnostic security floor this skill specialises for the EVM. |
| `skills/blockchain/references/solana.md` | The Solana account model. Read it to prevent cross-model contamination. |
| `skills/blockchain/references/anchor.md` | The Solana program framework, for comparison with contract frameworks. |
| `skills/blockchain/references/token-standards.md` | ERC-20/721/1155 semantics that contracts must interoperate with correctly. |
| `skills/blockchain/references/onchain-offchain-architecture.md` | What belongs off-chain: indexing, events, oracles, off-chain workers. |
| `skills/blockchain/references/transaction-design.md` | Transaction shape, batching, and simulation discipline. |
| `RULEBOOK/SECURITY.md` | §3.1, §16, §17 — the floor this skill implements. Governs on any safety question. |
| `RULEBOOK/CODE-QUALITY.md` | §3, §4, §5 — enforcement layer; applies to Solidity as to any other code. |
| `RULEBOOK/DELIVERY-STANDARDS.md` | The evidence bar for a deployment: test output, address, verification, invariants. |

## 14. Required reference documents

| Reference | What it provides | Read it when |
|---|---|---|
| `references/core.md` | Entry doc: EVM vs Solana, scope boundaries, relationship to the RULEBOOK, when to use OpenZeppelin | Before any Solidity work, and when coming from a Solana background |
| `references/solidity-fundamentals.md` | The EVM model, value vs reference types, data locations, visibility, mutability, ABI encoding, `msg.sender` vs `tx.origin`, block context, CEI | Writing any function or reasoning about a call |
| `references/contract-architecture.md` | Decomposing a system into contracts, upgradeability trade-offs, proxies, `delegatecall`, libraries, factories, minimal on-chain state, events as the off-chain source | Designing a contract system or touching a proxy |
| `references/storage-and-memory.md` | Slots and packing with a real before/after, mapping slot derivation, copy costs, `SSTORE`/`SLOAD`, refunds, transient storage | Writing or reviewing any stateful contract |
| `references/gas-optimization.md` | The optimisation order, `calldata` vs `memory`, custom errors, `unchecked`, packing, caching, and the readability-over-micro-optimisation rule | Optimising, or reviewing code that appears optimised |
| `references/access-control.md` | `Ownable` and successors, roles, `tx.origin` pitfalls, initialiser front-running, `selfdestruct`, timelocks, multisig, per-function authorisation analysis | Any function that changes privileged state |
| `references/error-handling.md` | `require`/`revert`/`assert` semantics, custom errors, `try/catch`, `Panic` vs `Error`, input validation vs invariant assertion | Writing any revert, or reviewing error semantics |
| `references/security-patterns.md` | Reentrancy (with code), oracles, flash loans, griefing, signatures, front-running, arithmetic, approvals, receiver hooks, upgrade hazards | Any security review, and before any delivery of contract code |
| `references/testing-and-fuzzing.md` | Unit, invariant, stateful fuzzing, differential, fork testing, static analysis and its limits, the evidence bar | Designing or reviewing the test plan |
| `references/anti-patterns.md` | The recurring defects with the failing code and the correction | Reviewing code, or before deployment |

## 15. Completion and quality criteria

A Solidity change is complete when:

- [ ] Every state-changing function has a stated authorisation answer: who may call it, and what the worst-case outcome of an unauthorized call is.
- [ ] Checks-effects-interactions holds on every function that transfers value, and every such function carries a reentrancy guard.
- [ ] Every external call is named in review, with a statement of what the callee can do to this contract.
- [ ] No loop iterates over an array whose length an attacker controls.
- [ ] The pragma is pinned and the compiler version is pinned in the build config; no floating pragma.
- [ ] `unchecked` blocks exist only with a stated proven bound in a comment.
- [ ] Custom errors are used for validation; `assert` only for invariants; no user input asserted.
- [ ] No `tx.origin` authorisation, no spot-price oracle, no timestamp randomness.
- [ ] Storage layout is documented, and upgradeable contracts have a protected initialiser.
- [ ] Tests pass with **actual output pasted**, covering normal, boundary, and revert paths, including a real unauthorized call.
- [ ] Invariants are asserted and exercised by a fuzz or stateful run, not only by hand-picked cases.
- [ ] Static analysis has been run and every finding is triaged, with the dismissals justified.
- [ ] Deployment evidence exists: address, verification record, and compiler settings. If not deployed, that is stated in the handoff as not verified.