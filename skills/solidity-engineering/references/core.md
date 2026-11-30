# Solidity Engineering — Core

The entry point for EVM contract work in this repository. Read this before writing any Solidity. Then read the specific reference for the subsystem you are touching.

## What this skill covers

Solidity as a language and the EVM as an execution environment, together, because they cannot be separated. The language's semantics are a thin veneer over a stack machine; every performance and security property of a contract is a property of that machine. The references cover: the execution model and data locations, contract architecture and upgradeability, storage layout and packing, gas, access control, error semantics, exploit-prevention patterns, and invariant/fuzz testing.

What it does not cover: wallet integration (`skills/blockchain/references/wallet-integration.md`), transaction construction (`skills/blockchain/references/transaction-design.md`), token standard conformance detail (`skills/blockchain/references/token-standards.md`), and Solana programs (`skills/blockchain/references/solana.md`, `skills/blockchain/references/anchor.md`).

## When to load it

- Any `.sol` file, `foundry.toml`, `hardhat.config.*`, or deployment script is in scope.
- A contract, proxy, library, or factory is being designed or reviewed.
- Gas, storage layout, or bytecode size is in question.
- Anything with value at risk: payments, transfers, approvals, admin functions.
- Any question of the form "can an attacker make this happen?" — which is the question this skill exists to answer.

## The EVM mental model

Five facts. Every reference document in this skill is a consequence of them.

**1. A contract is code plus storage.** There is no separate heap. State persists between transactions and is priced per slot written. Storage is the contract's slowest, most expensive, and permanent component.

**2. Execution is a single synchronous call stack.** A transaction calls a contract, which may call other contracts, and the whole thing either returns successfully or reverts — in which case **all** state changes are unwound. There is no partial success within a transaction, and a revert does not leave the chain in a broken state; it leaves it in the previous state, minus the gas.

**3. Every caller is adversarial.** `msg.sender` is an arbitrary account. Calldata is arbitrary bytes. An external call hands control to code that may reenter, consume all available gas, revert immediately, or change behaviour between two calls in the same transaction. There is no "internal use only" for a `public` function.

**4. Code is immutable and deployments are permanent.** A deployed contract's bytecode cannot be patched. Bugs are permanent unless an upgrade mechanism was designed in before deployment. This is why deployment is a Level 3 decision (RULEBOOK/CORE.md §4.2) and why the address, the compiler version, and the verification record are part of the deliverable.

**5. Computation is metered per opcode, paid by the transaction sender.** An attacker's transaction pays the attacker's gas. Therefore any cost that scales with attacker-controlled input is a cost the attacker can force onto the contract and onto victim users — which is the mechanism behind every unbounded-loop DoS.

### The five facts in code

```solidity
// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

// Fact 1: code plus storage — every slot written is permanent and priced.
// Fact 2: one call stack per transaction — a revert unwinds all of it.
// Fact 3: msg.sender is an arbitrary account; calldata is arbitrary bytes.
// Fact 4: the bytecode cannot be patched once deployed.
// Fact 5: cost scales with input, and the input belongs to the caller.
contract Staking is ReentrancyGuard {
    mapping(address account => uint256 amount) public stakes;
    uint256 public totalStaked;

    event Staked(address indexed account, uint256 amount);
    event Unstaked(address indexed account, uint256 amount);

    error ZeroAmount();
    error InsufficientStake(uint256 have, uint256 want);

    function stake() external payable {
        if (msg.value == 0) revert ZeroAmount();          // fact 3: validate the caller's input
        stakes[msg.sender] += msg.value;
        totalStaked += msg.value;
        emit Staked(msg.sender, msg.value);                // fact 1: events are the cheap channel
    }

    function unstake(uint256 amount) external nonReentrant {
        uint256 bal = stakes[msg.sender];                  // cache the read (fact 1)
        if (amount > bal) revert InsufficientStake(bal, amount);

        stakes[msg.sender] = bal - amount;                 // effects first
        totalStaked -= amount;

        (bool ok, ) = msg.sender.call{value: amount}("");  // interaction last, return checked
        if (!ok) revert TransferFailed(msg.sender, amount); // fact 2: reverts the whole call
        emit Unstaked(msg.sender, amount);
    }
}
```

Read that function as an answer to five questions, not as code: where does state live, what happens on failure, who is calling, can this be patched later, and what does it cost an attacker to call it. Every reference document in this skill is one of those questions pursued.

## EVM vs Solana: do not confuse the models

The repository also covers Solana (`skills/blockchain/references/solana.md`, `skills/blockchain/references/anchor.md`). The two systems solve overlapping problems with fundamentally different models, and importing a rule from one into the other produces contracts that do not work.

| Aspect | EVM (this skill) | Solana |
|---|---|---|
| Where program state lives | In the contract's own storage slots | In accounts the program is passed as arguments |
| Who owns state | The contract | The account's owning program |
| Failure semantics | All-or-nothing revert across the whole call stack | Per-instruction failure; partial effects in some flows |
| Fees | Per-opcode gas, paid by the sender | Per-signature fee plus a compute-unit budget |
| Authority | `msg.sender`, evaluated by the callee per call | Account signers and constraints supplied per instruction |
| Concurrent access | Serialised by the sequencer | Parallel across non-overlapping accounts |

Rules that follow:

- **Do not assume an EVM contract can be "passed" state the way a Solana program is passed accounts.** In Solidity, the data is already in storage; you read it and pay for it.
- **Do not assume a revert is harmless.** In Solidity, a revert unwinds everything in that transaction — which is what an attacker needs to observe a failed attempt at no state cost. In Solana, an instruction failure leaves earlier instructions' effects intact in some flows.
- **Do not assume parallel execution.** The EVM does not give you races between independent accounts; the attack surface is reentrancy within a transaction, not interleaving across transactions.
- **Do not carry over either world's rules accidentally.** Check `skills/blockchain/references/solana.md` before importing anything.

## How it relates to the rest of the repository

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §3.1 — frontend visibility is never authorization; §16 pre-delivery checklist; §17 prohibited behaviours. On any safety question this document governs and this skill is its implementation layer. |
| `RULEBOOK/CORE.md` | §4.2 — contract deployment is a Level 3 decision. §6.2 — never invent an API or an EIP. |
| `RULEBOOK/CODE-QUALITY.md` | §3 type honesty, §4 error handling, §5 bloat, §6 dependency discipline. Applies fully to Solidity. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.3 maintainability over cleverness — the correct answer every time micro-optimisation conflicts with readability; §3 anti-overengineering. |
| `RULEBOOK/PROBLEM-SOLVING.md` | §3 source hierarchy, §5 facts vs assumptions. Every API and EIP claim must be verified, not recalled. |
| `RULEBOOK/DELIVERY-STANDARDS.md` | The evidence bar: real test output, deployed address, verification record, asserted invariants. |
| `skills/blockchain/references/smart-contract-security.md` | The chain-agnostic security floor; this skill specialises it for the EVM and must never weaken it. |
| `skills/backend/references/error-handling.md` | General error semantics; Solidity's revert model is a specialisation, not a contradiction. |
| `skills/testing/references/core.md` | Test strategy that applies to contracts; `references/testing-and-fuzzing.md` here adds the fuzzing and invariant layers specific to stateful systems. |

## When to reach for OpenZeppelin

OpenZeppelin Contracts (https://docs.openzeppelin.com/contracts/) is the default dependency for security-critical building blocks. Use it for:

| Concern | Component |
|---|---|
| Ownership and roles | `Ownable`, `Ownable2Step`, `AccessControl`, `AccessManager` |
| Reentrancy | `ReentrancyGuard`, `ReentrancyGuardTransient` |
| Token standards | `ERC20`, `ERC721`, `ERC1155`, their extensions and wrappers |
| Cryptography | `ECDSA`, `MessageHashUtils`, `MerkleProof`, `SignatureChecker` |
| Safe transfers | `Address.sendValue`, `SafeERC20` |
| Numeric safety | `SafeCast`, `SafeMath` (legacy) |
| Proxies and upgrades | `ERC1967Proxy`, `TransparentUpgradeableProxy`, `UUPSUpgradeable` |
| Utilities | `EnumerableSet`, `Bitmap`, `Clones` (EIP-1167 minimal proxies) |

Write it yourself only when a stated requirement genuinely differs from every one of those, when the dependency's audit history does not cover your usage, or when bytecode size forces it — and record that as a decision with its reason (RULEBOOK/DECISION-MAKING.md §5). "I only needed a smaller version" is a reason; "I did not want a dependency" is not, for anything of value.

## Primary sources

| Source | URL |
|---|---|
| Solidity Documentation | https://docs.soliditylang.org/en/latest/ |
| Solidity Security Considerations | https://docs.soliditylang.org/en/latest/security-considerations.html |
| OpenZeppelin Contracts | https://docs.openzeppelin.com/contracts/ |
| Ethereum Developer Documentation | https://ethereum.org/developers/docs/ |

**Verify the version before relying on any claim.** Solidity features are version-gated (custom errors, `abi.encodeCall`, transient storage, class-method visibility rules), and the gas schedule changes per hard fork. Docs for `latest` do not describe a pinned older compiler. Check the pragma in the file you are editing (PROBLEM-SOLVING §3, §5).

## Reference documents

| File | Contents |
|---|---|
| `solidity-fundamentals.md` | EVM model, value vs reference types, data locations and cost, visibility, mutability, ABI, `msg.sender`, block context, CEI |
| `contract-architecture.md` | Decomposition, upgradeability and proxies, `delegatecall`, libraries, factories, minimal state, events as the off-chain source |
| `storage-and-memory.md` | Slots, packing with before/after, mapping slot derivation, copy costs, refunds, transient storage |
| `gas-optimization.md` | Optimisation order, data locations, custom errors, `unchecked`, packing, caching, and the readability rule |
| `access-control.md` | Ownership and successors, roles, initialiser protection, timelocks, multisig, per-function analysis |
| `error-handling.md` | `require`/`revert`/`assert`, custom errors, `try/catch`, `Panic` vs `Error` |
| `security-patterns.md` | Reentrancy with code, oracles, flash loans, griefing, signatures, front-running, arithmetic, approvals, hooks, upgrades |
| `testing-and-fuzzing.md` | Unit, invariant, stateful fuzz, differential, fork tests, static analysis limits, evidence bar |
| `anti-patterns.md` | Recurring defects with failing code and corrections |

## Failure modes

- **Writing Solidity like a general-purpose language.** Assuming signature equals behaviour, reads are free, loops terminate in bounded gas, and arithmetic overflows are someone else's problem.
- **Importing a Solana pattern.** Passing state in, trusting partial success, assuming parallelisable access.
- **Optimising gas before fixing architecture.** Bytecode tricks on a design that stores too much.
- **Reaching for an upgrade proxy to avoid a design decision.** An upgradeable contract is a permanent trust assumption, not a convenience.
- **A test suite that passes and proves nothing.** Happy paths with no revert assertions, no invariants, no unauthorised calls.
- **Reporting an estimated gas number or an unrun test result.** A permanent credibility loss and a DELIVERY-STANDARDS §2.3 violation.
- **Floating pragma and unpinned compiler.** Different compilers produce different bytecode for the same source; reproducibility is lost.
- **Writing a security-critical primitive instead of using OpenZeppelin.** The audit history is the reason the library exists.
- **Never reading the pinned compiler's documentation.** The API is version-gated; "latest" is not necessarily what compiles here.