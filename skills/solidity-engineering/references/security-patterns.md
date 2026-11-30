# Security Patterns

This is the operational core of the skill. Every pattern here exists because it was learned from a real loss. The RULEBOOK floor is `RULEBOOK/SECURITY.md` — this document is its EVM implementation and must never weaken it.

## Reentrancy

The single most costly class of EVM bug. A contract makes an external call; the call target reenters the original function; the original function's state has not yet been updated; the call repeats until the balance is drained.

**Three forms, and all three defeat naive protections:**

1. **Same-function reentrancy** — reentering the function that made the call. Blocked by checks-effects-interactions plus a guard.
2. **Cross-function reentrancy** — reentering a *different* function that reads the same state. CEI on one function does not protect the other. Common in systems where `withdraw` updates balance and `transfer` also reads it.
3. **Read-only reentrancy** — reentering a `view` function that returns stale state, which another contract (a vault, a lending position, an integrator) relies on. The view function reentrancy itself changes nothing; the *integrator* is the victim.

**The defence, in code:**

```solidity
// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

error InsufficientBalance(address account, uint256 have, uint256 want);
error TransferFailed(address to, uint256 amount);

contract Vault is ReentrancyGuard {
    mapping(address => uint256) public balances;

    event Deposit(address indexed who, uint256 amount);
    event Withdrawal(address indexed who, uint256 amount);

    function deposit() external payable {
        if (msg.value == 0) revert ZeroDeposit();
        balances[msg.sender] += msg.value;
        emit Deposit(msg.sender, msg.value);
    }

    // Checks → Effects → Interactions, plus a guard that covers every
    // entry point into the contract's critical section.
    function withdraw(uint256 amount) external nonReentrant {
        uint256 bal = balances[msg.sender];                    // check
        if (amount == 0 || amount > bal) {
            revert InsufficientBalance(msg.sender, bal, amount);
        }

        balances[msg.sender] = bal - amount;                   // effect — BEFORE the call

        (bool ok, ) = msg.sender.call{value: amount}("");     // interaction
        if (!ok) revert TransferFailed(msg.sender, amount);

        emit Withdrawal(msg.sender, amount);
    }
}
```

Why each element:

- **`balances[msg.sender] = bal - amount` before the call.** On reentry the balance has already been decremented, so the second call fails the check. This alone defeats same-function reentrancy.
- **`nonReentrant` on every function that transfers value, not only on `withdraw`.** Cross-function reentrancy reenters via `transfer`; if `transfer` has no guard, the guard on `withdraw` is irrelevant. Guard the *critical section*, not the function.
- **`.call` with a checked return value.** `transfer`/`send` forward a fixed gas stipend that blocks reentrancy by starving the callee — but that also breaks legitimate recipients that must write storage (gas costs increased), so use `.call` and reduce the trust you place in the callee instead.
- **Prefer the pull pattern** (see below) so there is rarely a push at all.

**Read-only reentrancy.** A `view` getter returning a value derived from state that a callback can invalidate:

```solidity
// DANGER: during the external call, `pending` has been decremented but the
// reentrant caller observes `pending` before it is zeroed, so an external
// price/position getter reports a stale (inflated) value.
function exit(uint256 amount) external {
    uint256 nav = sharesToAssets(amount);      // used by integrators mid-transaction
    ...
}
```

Mitigation: never expose a view whose value is meaningful mid-transaction, or emit the value as an event at the end of the (unreverted) transaction and require integrators to read events. Where a view must exist during a call, document it and add a guard anyway — the guard is cheap insurance.

## Access control

Covered in depth in `references/access-control.md`. The summary: `msg.sender`, never `tx.origin`; deny by default; initialisers guarded; ownership on a multisig with a timelock for anything that moves value; and the negative path tested with a real unauthorized call. RULEBOOK/SECURITY.md §3.1 applies literally — there is no UI to hide a button, so the check *is* the only control.

## Oracle manipulation and price-oracle design

```solidity
// PROHIBITED: spot price from a single pool. A flash loan moves the reserves
// inside the same transaction, so `price()` returns whatever the attacker
// needs it to.
function price() public view returns (uint256) {
    (uint256 r0, uint256 r1, ) = pool.getReserves();
    return (r0 * 1e18) / r1;
}
```

Requirements for any price or outcome feed:

- **A manipulation-resistant source** with stated staleness tolerance. Reject a price older than a stated threshold with a `StalePrice` error rather than silently using it.
- **No single-source spot price** for anything of value.
- **No balance-derived price.** `balanceOf` includes donated and force-fed funds that carry no information about value.
- **A sanity band.** A deviation from a previous accepted value beyond a stated bound should reject, not accept.
- **A stated failure behaviour.** RULEBOOK/ENGINEERING-PHILOSOPHY.md §2.2: design what happens when the oracle is wrong *before* it is wrong.

What to verify against a price: the source's upgradeability, its own admin, its staleness field, and its decimals.

## Flash-loan considerations

A flash loan lets an attacker borrow arbitrary capital for the length of one transaction. Anything that depends on a balance, a supply, a reserve, or a price *at an instant* is attackable, and multiswap routing means the attacker controls every intermediate state.

The defences are not flash-loan-specific; they are the same ones above: manipulation-resistant oracles, no spot reads, invariants that cannot be satisfied by an instant of arbitrary capital. If your contract is worth attacking, assume the attacker has unlimited capital for one transaction.

## Griefing and denial of service

### Unbounded loops over attacker-controlled length

```solidity
// PROHIBITED: recipient count is unbounded and caller-controlled.
function airdrop(address[] calldata recipients, uint256 amount) external onlyOwner {
    for (uint256 i; i < recipients.length; ++i) {
        balances[recipients[i]] += amount;
    }
}
```

An attacker (or a gas-limited owner) supplies enough recipients that the transaction exceeds the block gas limit, so the batch can never complete. The pattern is unfixable without a redesign: **pull, cap, or paginate.**

```solidity
// BETTER: each recipient claims. The loop disappears.
function claim() external {
    uint256 amount = claimable[msg.sender];
    if (amount == 0) revert NothingToClaim();
    claimable[msg.sender] = 0;
    (bool ok, ) = msg.sender.call{value: amount}("");
    if (!ok) revert TransferFailed(msg.sender, amount);
}
```

### Push-to-many patterns

A single reverting recipient blocks the entire batch, permanently, for everyone else. Pull removes the failure mode entirely. This is the strongest single architectural recommendation in this document.

### Denial via gas

- `call`ing a contract that consumes the forwarded gas in a loop.
- Forwarding a fixed, small gas stipend and breaking a legitimate contract that must write storage — use `.call` with the caller's remaining gas and a checked return.
- Never use `transfer`/`send` after the gas-cost changes of the Istanbul-era hard forks; the fixed stipend no longer covers storage-writing recipients.

## Signature replay and EIP-712 domain separators

```solidity
// DANGER: a raw ecrecover'd signature with no domain. The same signature is
// valid on every chain, on every contract that ever verifies it, and forever.
function execute(bytes32 digest, bytes memory signature) external { ... }
```

Requirements:

- **EIP-712 domain separator** binding the signature to the chain and this contract's address, and a typed struct for the message. This defeats cross-chain and cross-contract replay.
- **A nonce per signer**, consumed on use, so a signature cannot be replayed within the same contract.
- **A deadline**, if the signature's validity is time-bounded.
- **`ECDSA.recover` / `MessageHashUtils` from OpenZeppelin** rather than a hand-rolled `ecrecover`, which mishandles malformed signatures (the malleability and `v` value hazards).
- **Check the recovered signer against an explicit allowed set**, and remember the recovered address for a signature over a public key is not the "owner" unless you mapped it.

## Front-running and commit-reveal

Any transaction whose value depends on its secrecy is visible in the mempool before inclusion and can be copied with a higher gas price.

- **Commit-reveal** for anything whose fairness depends on order: `commit(bytes32(hash))` then `reveal(value, salt)`.
- **Do not put a plaintext secret on-chain.** It is public the moment the transaction is mined.
- **Auction and settlement designs must be order-independent**, or must punish ordering.
- **Be aware that a "deadline" check does not prevent inclusion-order manipulation** — it only bounds the delay.

## `block.timestamp` manipulation

Coarse-ordering use only. Never:

```solidity
// PROHIBITED
uint256 random = uint256(keccak256(abi.encode(block.timestamp, block.prevrandao)));
uint256 winner = random % participants.length;
```

The proposer controls the timestamp within a bounded window and influences (does not control) the randomness beacon. For anything of value, use a verifiable randomness source with a stated callback flow, or a commit-reveal, and record the decision.

## `delegatecall` to untrusted contracts

Equivalent to giving an arbitrary address your contract's storage and your `msg.sender`. Every `delegatecall` target must be a fixed, audited, immutable address that you control. A proxy whose implementation is settable by an admin is a `delegatecall` to an address whose trustworthiness is exactly as strong as the admin key. Treat it accordingly.

## Arithmetic

Solidity 0.8 checks arithmetic by default; overflow and underflow revert with `Panic(0x11)`. `unchecked` removes the check.

- **Every `unchecked` block must have an adjacent comment stating the proven bound** (RULEBOOK/CODE-QUALITY.md §3, applied to Solidity).
- **Watch division rounding intentionally.** `a * b / c` truncates; state the rounding direction in a comment when the value routes into a balance.
- **Beware of precision loss on token amounts with different decimals.** Normalise explicitly.
- **`++i` over `i++`** in `unchecked` loops is a real, minor saving, but it is not a reason to `unchecked` an index whose bound is not stated.

## Approval and allowance hazards

- **ERC-20 approve race** — approving from a non-zero to a non-zero value lets a spender front-run the change. Prefer `forceApprove` where the library provides it, or require approve-to-zero first, and document it.
- **Unsafe `transferFrom` return values.** Use OpenZeppelin's `SafeERC20`; a non-standard token returning `false` is a silent loss if you use a raw call.
- **Fee-on-transfer and rebasing tokens** break the assumption that `balanceOf` increases by the transferred amount. Measure balance *before and after* and use the delta, or refuse to support them and say so.
- **Approvals to a contract that can be upgraded** are approvals to whatever code will be there later.

## ERC-721 / ERC-1155 receiver hooks

`safeTransferFrom`/`safeMint`/`_safeBatchTransferFrom` invoke `onERC721Received` / `onERC1155Received` / `onERC1155BatchReceived` on the recipient. That is an external call into arbitrary recipient code, from inside your mint.

- Reentrancy into the minting function is possible. Guard with `nonReentrant`, or set state before the hook call.
- A recipient that is a contract and reverts in the hook makes the whole transfer revert — including legitimate flows.
- Batch transfers multiply the calls.

## Upgradeability storage collisions

Covered in `references/contract-architecture.md` and `references/storage-and-memory.md`. The summary: layout is append-only, initialisers guarded, implementation initialised or empty, `selfdestruct` never callable in a deployed implementation, and the layout diff is part of the deployment evidence.

## Alignment with `RULEBOOK/SECURITY.md`

| Rulebook rule | EVM application |
|---|---|
| §3.1 frontend visibility is never authorisation | The contract check is the only control. |
| §16 pre-delivery checklist | The `references/testing-and-fuzzing.md` testing expectations plus this document's list. |
| §17 prohibited behaviours | Never an unauthenticated admin surface; never an unauthorised external call whose consequence you cannot state. |
| §13 dependency discipline | OpenZeppelin's version is pinned and audited for the release you use. |
| §15 review requirement | Every contract delivery requires a security review. |

## Failure modes

- **Interaction before Effects.** The reentrancy shape.
- **A guard on one function but not on the sibling that reads the same state.** Cross-function reentrancy.
- **`transfer`/`send` assumed to be the safe choice.** Post-Istanbul the stipend breaks legitimate recipients; `.call` plus a checked return is the current practice.
- **A view getter that returns meaningful state mid-transaction.** Read-only reentrancy via an integrator.
- **A spot price read in the same transaction as an arbitrary external call.**
- **`tx.origin` authorisation.**
- **An unbounded loop over a caller-supplied array.**
- **A push payment list with one reverting recipient.**
- **A raw `ecrecover` with no EIP-712 domain separator.**
- **A plaintext secret on-chain.**
- **`unchecked` with no stated bound.**
- **`delegatecall` to a settable address.**
- **Approving a fresh allowance without the race consideration.**
- **A receiver-hook-triggered reentrancy on mint.**
- **An implementation contract deployed with a callable `selfdestruct`.**
- **Reporting an unaudited contract as secure, or a test as passing when it was not run.**