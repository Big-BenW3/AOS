# Solidity Anti-Patterns

Each entry is a recurring defect, the reason it is a defect, and the correction. All of them appear in code that compiles and passes a naive smoke test.

## 1. `tx.origin` for authorisation

```solidity
function sweep() external {
    require(tx.origin == owner, "not owner");
    payable(msg.sender).transfer(address(this).balance);
}
```

`tx.origin` is the account that signed the transaction, which is the *user*, not the *caller*. Any contract the owner ever touches can route a call so this passes. This is a live phishing primitive.

**Fix:** `require(msg.sender == owner, ...)`. See `references/access-control.md`.

## 2. Floating pragma

```solidity
pragma solidity ^0.8.0;          // any 0.8.x compiler — different bytecode, different audit
```

**Fix: pin it.**

```solidity
pragma solidity 0.8.24;
```

**The position of this skill, stated plainly:** a floating pragma is a defect. A deployment must be reproducible byte-for-byte by someone who has only the repository, and a floating pragma breaks that: different compiler patch versions produce different bytecode, different gas, and different behaviour for the same source. Vehicles have been lost to exactly this. Pin the pragma in every file, pin the compiler version in `foundry.toml`/`hardhat.config.*`, and record both in the deployment evidence.

The counter-argument — "a caret lets bugfix releases in automatically" — is answered by the upgrade review you should be doing anyway. Letting the compiler change silently is not a release process.

## 3. `delegatecall` without care

```solidity
// Upgrades to whatever is stored. If the stored address is attacker-set or
// becomes malicious, this is arbitrary code execution with your storage.
function upgrade(address impl) external {
    address implementation = impl;
    assembly {
        ... delegatecall(gas(), impl, 0, calldatasize(), 0, 0) ...
    }
}
```

**Fix:** the target is fixed or set by an audited, authorisation-checked, timelocked path; the target is verified immutable and audited; and the storage layout of the target is diffed against the proxy's every time. See `references/contract-architecture.md`.

## 4. Unbounded loops over attacker-controlled arrays

```solidity
function distribute(address[] calldata to, uint256 amount) external onlyOwner {
    for (uint256 i; i < to.length; ++i) {
        balances[to[i]] += amount;
    }
}
```

May exceed the block gas limit and never complete. The admin cannot fix it, and the DoS is free to trigger.

**Fix:** pull (each recipient claims), cap the length with a stated maximum and a `BatchTooLarge` error, or paginate with a cursor. See `references/security-patterns.md`.

## 5. `transfer` / `send` after the Istanbul gas changes

```solidity
payable(recipient).transfer(amount);
```

EIP-1884 raised `SLOAD` costs so that a 2300-gas stipend no longer covers a recipient contract that writes storage. Legitimate recipients (smart wallets, multisigs, contracts with a hook) become permanently unable to withdraw.

**Fix:** use `.call{value: amount}("")` with a checked return value, and treat the callee as untrusted — checks-effects-interactions plus a reentrancy guard. See `references/security-patterns.md`.

## 6. `block.timestamp` as randomness

```solidity
uint256 seed = uint256(keccak256(abi.encode(block.timestamp, block.prevrandao)));
uint256 winner = seed % participants.length;
```

The proposer controls the timestamp within a bounded window and influences (does not control) the randomness beacon. Anyone who can build the block can choose a favourable outcome.

**Fix:** a verifiable randomness source with a documented callback flow, or a commit-reveal, and record the decision. Coarse `block.timestamp` scheduling is fine; entropy is not.

## 7. Storing large arrays

```solidity
uint256[] public ledger;
function append(uint256 v) external { ledger.push(v); }
```

Every append is an `SSTORE`, the array never has a bounded iteration cost, and no on-chain code can read it without unbounded gas.

**Fix:** emit an event. If the contract must read it back, ask whether the data could live off-chain and be digested with a Merkle root.

## 8. `public` on everything

```solidity
function helper(address a, uint256 x) public { ... }    // nothing calls it externally
uint256 internalish public;                              // a public mutable counter
```

`public` defaults to "callable by anyone", it costs more than `internal` for the common call path, and the getter expands the ABI surface.

**Fix:** `external` for entry points, `internal` for implementation, `public` only when the contract or its children genuinely call it internally. Never omit the visibility keyword.

## 9. Upgradeable contracts with constructors that set state

```solidity
contract Impl {
    address public owner;
    constructor() { owner = msg.sender; }      // never runs in the proxy's context
}
```

In a proxy, the implementation's constructor runs once at implementation-deployment, setting `owner` on the *implementation*, not the proxy. The proxy's storage stays empty, and the contract is either unowned (seizable) or bricked.

**Fix:** an `initialize` function guarded against re-initialisation, called in the same transaction as the proxy's deployment. See `references/access-control.md`.

## 10. Timestamp-based access expiry

```solidity
function privileged() external {
    require(block.timestamp < expiry + 1 days, "expired");    // for an admin function
}
```

`block.timestamp` is proposer-influenceable within a window, and the precision people expect ("exactly one day") does not exist. Coarse scheduling is fine; precise, second-accurate expiry is not, and a attacker who benefits from a block being included one minute earlier can sometimes arrange it.

**Fix:** state the granularity in a comment, use a generous margin, and prefer `block.timestamp <=` semantics over an equality on time. Where expiry must be exact, use `block.number` relative semantics or a longer window than the manipulation range.

## 11. Using Solidity for work that belongs off-chain

```solidity
function render(string memory svg) public pure returns (string memory) { ... }
function computeStats(uint256[] memory xs) public pure returns (uint256) {
    uint256 total;
    for (uint256 i; i < xs.length; ++i) { total += xs[i]; }   // O(n) gas, on chain
    return total;
}
function storeNotes(string memory md) external { notes[msg.sender] = md; }   // a text store on chain
```

- **Anything a UI, indexer, or client can compute** and no contract needs to enforce should be off-chain.
- **A long-running computation** on-chain is a gas cost and a DoS vector.
- **User content** in storage is a permanently escalating cost for a read pattern no contract has.

**Fix:** emit events and compute off-chain; store only what a later transaction must check. See `references/contract-architecture.md`.

## 12. Manual primitive where a vetted library exists

```solidity
function recover(bytes32 hash, uint8 v, bytes32 r, bytes32 s) internal pure returns (address) {
    return ecrecover(hash, v, r, s);    // no malleability or validity checks
}
```

Hand-rolled `ecrecover`, `keccak`-slot arithmetic, `abi.encodeWithSelector` with dynamic types, own `SafeMath`, own reentrancy guard.

**Fix:** OpenZeppelin's `ECDSA`, `MessageHashUtils`, `MerkleProof`, `ReentrancyGuard`, `SafeERC20`, `Ownable`. The value is the audit history, not the code. See `references/core.md`.

## Rules

- Pin the pragma and the compiler. Always.
- `msg.sender`, never `tx.origin`.
- No `delegatecall` to an address you do not control and audit.
- No loop over a caller-controlled array.
- `.call` with a checked return, not `transfer`/`send`.
- No on-chain randomness.
- No large arrays in storage.
- Explicit visibility on every function.
- Guarded initialiser in every upgradeable contract.
- Coarse, commented timestamp use only.
- Nothing on-chain that an indexer can compute.
- A vetted library for every security-critical primitive.
- A real test result, never a claimed one (RULEBOOK/DELIVERY-STANDARDS.md §2.3).

## Failure modes

The review-grade list. Each entry is a defect you can name in a diff without reading the ticket.

- **`require(tx.origin == owner)`** — phishable by any intermediary contract. See §1.
- **`pragma solidity ^0.8.0;`** — a floating pragma; the compiler version is not part of the reproducible build. See §2.
- **`delegatecall` to an address read from storage that is not a fixed, audited contract** — arbitrary code execution with your storage. See §3.
- **`for (uint256 i; i < recipients.length; ++i)` over a caller-supplied array** — a DoS vector the attacker funds. See §4.
- **`.transfer()` in new code** — the 2300-gas stipend breaks composition with smart-contract wallets and multi-sigs. Use `.call` with a checked return. See §5.
- **`keccak256(abi.encode(block.timestamp, block.prevrandao))` as randomness** — proposer-influenceable. See §6.
- **An unbounded `array.push` in storage, read by iterating** — a slot per entry and a loop that eventually cannot complete. See §7.
- **`public` on every function by default** — the widest possible attack surface with no reason. See §8.
- **A constructor that sets `owner` in an upgradeable contract** — it never runs in the proxy's context, so the implementation is unowned and attacker-settable. See §9.
- **`require(block.timestamp > expiry)` with a 30-second granularity claim** — miners sequence within a tolerance; use a coarse window or a block number. See §10.
- **A token URI or description assembled on-chain from storage** — permanently expensive and it enforces no invariant. See §11.
- **Hand-rolled `ecrecover` with no malleability check** — OpenZeppelin's `ECDSA` exists for the audit history. See §12.
- **An unchecked arithmetic block "for gas"** with no comment stating the proven bound.
- **Reading a pool's spot balance as a price** — flash-loanable inside one transaction.
- **A test suite with happy paths, no revert assertions, no invariants, and no unauthorized calls** — it passes and proves nothing.
- **Reporting an estimated gas figure or an unrun test result** — a permanent credibility loss.
- **`assert` on caller-derived input** — burns the caller's entire gas budget and creates a griefing vector.
- **A `revert` string in new code** — more expensive than a custom error and not typed at the ABI.
- **`catch {}` with no recovery path** — a swallowed failure, which is CODE-QUALITY §4.2's defect wearing a contract's clothes.
- **An `unchecked`-style approval flow missing the approve-to-zero-first front-running guard** — use `forceApprove` where the library supports it.
- **An upgrade proxy added to avoid a design decision** — a permanent trust assumption taken for convenience.