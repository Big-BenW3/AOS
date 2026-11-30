# Solidity Fundamentals

Solidity is a thin, high-level syntax over a stack machine. Almost every surprising behaviour of a contract is a property of the machine showing through the syntax. Learn the machine and the language stops being surprising.

## The EVM model

A contract is two things: **code** (immutable bytecode) and **storage** (persistent key-value store, 2^256 32-byte slots). Execution is a stack machine with 256-bit words, a volatile memory area, and a call stack.

**Transaction vs message call.**

| | Transaction | Message call |
|---|---|---|
| Origin | An externally owned account outside the chain | One contract calling another, inside a transaction |
| Who signs | The sender's private key | No signature; the caller contract's address is `msg.sender` |
| Gas limit | Set by the transaction sender | Bounded by what the calling contract forwards |
| Who pays gas | The sender | The calling contract, from its own balance |
| Ordering | Sequenced by the chain | Nested within the transaction's call stack |

A transaction is the only entry point for externally-owned accounts. Every internal hop is a message call, and message calls are where reentrancy, gas exhaustion, and `delegatecall` live.

**Revert semantics.** A message call that reverts propagates the revert to the caller unless the caller catches it (0.6+ `try/catch`, or a checked external call). A transaction that reverts unwinds **all** state changes it made, and its gas is consumed by the work actually performed. A revert is therefore cheap to attempt and impossible to observe in state — which is exactly what an attacker needs to probe a function for free.

## Value types vs reference types

| Value types | Reference types |
|---|---|
| `bool`, `address`, `address payable`, `intN`/`uintN`, `bytesN`, `enum`, function types | `bytes`, `string`, arrays `T[]`, structs, mappings `mapping(K => V)` |

Value types are copied on assignment; reference types are copied only on an explicit copy. In assignments and parameter passing, reference types default to **storage or memory depending on the data location** — and the default is not always the one you want.

## Data locations: `storage`, `memory`, `calldata`

| Location | Lifetime | Cost to create | Mutability | Notes |
|---|---|---|---|---|
| `storage` | Persistent, on-chain | Highest — an `SSTORE` | Mutable | The contract's state |
| `memory` | The call | A copy from storage or calldata | Mutable | Scratch space |
| `calldata` | The call | Read-only, no copy | **Immutable** | External function arguments |

Rules that matter:

- **External function parameters default to `calldata`; internal function parameters default to `memory`.** A `public` function's parameters are always `calldata`.
- **Prefer `calldata` for read-only external parameters.** No copy, no memory allocation, and the compiler enforces immutability.
- **Never use `storage` for a local unless you intend to write storage.** `storage` local variables are *references*; assigning through them writes the contract's state, which is the classic "why did my function change state" bug.
- **A `memory` copy of a large struct/array is expensive.** Copy once; iterate over the copy.
- **Mappings can only exist in `storage`.** They cannot be in `memory` or `calldata`, and they cannot be returned or passed by value.

```solidity
// GOOD: calldata — no copy, immutable, cheapest
function sum(uint256[] calldata values) external pure returns (uint256 total) {
    for (uint256 i; i < values.length; ++i) {
        total += values[i];
    }
}

// DANGEROUS: a storage pointer. Writing through it mutates the contract's state.
function corrupt(uint256 idx) external {
    uint256[] storage values = _values;   // reference, not a copy
    values[idx] = 0;                       // SSTORE
}
```

## Visibility

| Visibility | Callable from | Use when |
|---|---|---|
| `external` | This contract's interface only | The public entry point. Cheapest for array parameters (calldata). |
| `public` | Anywhere, including internally | When internal reuse is genuinely needed. |
| `internal` | This contract and derived contracts | A helper for the inheritance tree. |
| `private` | This contract only | An implementation detail. |

`private` is **not** security. It prevents calls from *outside this contract and its subclasses*; it does not prevent reading the value from storage. Everything in storage is readable by anyone who can compute the slot, regardless of visibility. Treat all on-chain state as public (RULEBOOK/SECURITY §7 in spirit).

Default visibility is `public` for state variables and `public` for functions when omitted — always write it explicitly. `external` is the correct default for an entry-point function; it is cheaper for `bytes`/array arguments because it skips the memory copy.

## State mutability

| Modifier | Guarantees |
|---|---|
| `pure` | Reads neither state nor environment. Only its arguments. |
| `view` | Reads state, writes nothing. |
| `payable` | Can receive Ether; `msg.value` is available. |
| *(none)* | Can read and write state. |

Declare them and the compiler enforces them. A `view` function that is reclassified as state-changing later becomes a compile error — that is a genuinely useful refactor guard in a language with almost none.

## `payable`, `receive`, `fallback`

Three distinct entry points, each with a trigger condition:

| Function | Triggered by |
|---|---|
| `constructor` | Contract creation |
| `receive() external payable` | Plain Ether transfer with empty calldata |
| `fallback() external payable` | Any call that matches no other function, or non-empty calldata with no match |
| `fallback(bytes) external` / `receive()` non-payable variants | Same, but reject Ether |

Rules:

- **A contract with neither `receive` nor a payable `fallback` cannot receive plain Ether transfers** — they revert.
- **`receive` and `payable fallback` cannot coexist.** At most one of each; the compiler rejects a contract with both `receive` and a payable `fallback` (version-dependent behaviour: earlier compilers picked by rules, later ones reject). Declare both non-payably to reject plain transfers, explicitly.
- **`msg.value` is only meaningful in a payable context.** Reading it in a non-payable function compiles but is always zero.
- **Never use `balanceOf(address(this))` as an accounting total** — force-fed Ether (via `selfdestruct`, or a pre-transfer coinbase redirect) changes the balance without a log.

## `msg.sender` vs `tx.origin`

```solidity
// BAD: phishable. Any contract the owner ever calls can relay this.
function sweep() external {
    require(tx.origin == owner, "not owner");
    payable(msg.sender).transfer(address(this).balance);
}

// GOOD: the immediate caller must be the owner.
function sweep() external {
    require(msg.sender == owner, "not owner");
    payable(owner).transfer(address(this).balance);
}
```

| | `msg.sender` | `tx.origin` |
|---|---|---|
| Meaning | The **immediate** caller of the current call | The **externally owned account** that originated the transaction |
| For a direct transaction | The sender | The sender |
| For `A → B → C`, inside `C` | `B` | `A` |
| Authorisation use | Correct | A phishing primitive |

**Always use `msg.sender` for authorisation.** `tx.origin` is the address of the account that signed, which for a user interacting with a malicious contract is the user — so `tx.origin == owner` passes for a call routed through any contract the owner touches. The `tx.origin` authorisation pattern is a known exploit and is prohibited (SECURITY §17 in spirit; PROHIBITED in this skill).

`tx.origin`'s legitimate uses are narrow: replay protection scoped to the whole transaction's signer, and anti-contract gates. Even then, prefer a documented alternative.

## Block context

| Variable | Meaning | Trust level |
|---|---|---|
| `block.timestamp` | The block's timestamp, as set by the proposer | **Untrusted for precision.** Proposer-controllable within roughly a 15-second window; monotonic. Use for coarse ordering, never for randomness or tight time windows. |
| `block.number` | The block's height | Reliable for coarse ordering; reorg-reorderable. |
| `block.gaslimit` | Remaining gas limit for the block | Partial. |
| `block.prevrandao` | Post-merge randomness beacon | **Not cryptographically random**; verifiable-only-after-the-fact and aggregated. Never use it alone for anything of value. |
| `blockhash(n)` | Hash of a recent block | Only available for the last 256 blocks (constraint is the chain's rule; verify). |
| `block.chainid` | Chain ID | Use for domain separation (EIP-712, EIP-155) — this is its correct use. |
| `block.basefee` | EIP-1559 base fee | Informational. |

`block.timestamp` is **not** precise. It is set by the block proposer and can drift within the block. Never:

- Use it as a random seed.
- Use a `block.timestamp < X` comparison to gate an action whose value is high enough to justify waiting for a favourable block.
- Use it for a delay that must be exact to the second.

For coarse scheduling ("interest accrues per day"), it is fine. Say in a comment that it is coarse.

## Checks-effects-interactions

The ordering rule that prevents the largest class of EVM bug. On every function that can transfer value:

1. **Checks** — validate all conditions against the current state.
2. **Effects** — update all state that the checks depended on.
3. **Interaction** — make the external call.

```solidity
// BAD: Interaction before Effects — the classic reentrancy.
function withdraw() external {
    require(balances[msg.sender] >= amount, "insufficient");
    (bool ok, ) = msg.sender.call{value: amount}("");   // control handed out here
    require(ok, "send failed");
    balances[msg.sender] -= amount;                     // ...state updated after
}

// GOOD: Effects before Interaction.
function withdraw(uint256 amount) external {
    require(amount > 0, "zero");
    uint256 bal = balances[msg.sender];
    require(amount <= bal, "insufficient");
    balances[msg.sender] = bal - amount;                // effect first
    (bool ok, ) = msg.sender.call{value: amount}("");
    if (!ok) revert TransferFailed(msg.sender, amount);
}
```

CEI is necessary but not sufficient: cross-function and read-only reentrancy both defeat it. See `references/security-patterns.md`.

## ABI encoding and `abi.encodeCall`

The ABI is how Solidity values are turned into calldata and back. `abi.encode` produces the raw encoding; `abi.decode` reverse it. `abi.encodePacked` packs tightly and is **ambiguous for dynamic types** — it is for hashing, not calls.

**The argument-collision hazard.** Manual encoding with `abi.encodeWithSelector`/`abi.encodeWithSignature` and a dynamic argument can shift the arguments: a dynamic argument occupies 32 bytes of head and its data goes to the tail, so a hand-encoded argument list can be misaligned and a callee can decode attacker-chosen bytes as a different parameter.

```solidity
// HAZARD: hand-encoded call with dynamic arguments.
bytes memory data = abi.encodeWithSelector(
    IThing.doWork.selector,
    someId,               // if this is dynamic, the head/tail split must match the callee's ABI exactly
    payload
);

// SAFE: encodeCall checks the signature against the function's actual ABI.
bytes memory data = abi.encodeCall(IThing.doWork, (someId, payload));
```

`abi.encodeCall` performs argument type-checking against the function signature, which is what prevents the collision class of bug. It is version-dependent — verify it exists in the pinned compiler before using it (PROBLEM-SOLVING §5).

Never use `abi.encodePacked` with dynamic types for anything that will be decoded as structured data. `abi.encodePacked` is for `keccak256` over a known, fixed-shape tuple only.

## Failure modes

- **`storage` local used where `memory` was meant.** Writes through the pointer silently mutate contract state.
- **Assuming `private` hides storage.** Everything in storage is public; visibility is access control for *callers*, not confidentiality.
- **`tx.origin` for authorisation.** Phishing primitive. Always `msg.sender`.
- **`block.timestamp` used as entropy, or as a precise clock.** Neither is valid.
- **`abi.encodePacked` with dynamic types.** Ambiguous encoding; a decoding mismatch or a hash collision hazard.
- **Hand-rolled `encodeWithSelector` calls.** `abi.encodeCall` exists to prevent the misalignment class.
- **Omitted visibility.** Defaults to `public`; write it explicitly every time.
- **Interaction before Effects.** The reentrancy shape.
- **`mapping` attempted in `memory` or as a return type.** Impossible; mappings are storage-only.
- **Assuming a reverted external call reverts the caller.** It does not, unless unchecked. Check the return value or the call is a silent no-op.
- **Reading `address(this).balance` as an internal total.** Force-fed Ether is real and invisible to accounting.
- **Assuming the callee is the contract you deployed.** It may be replaced, upgraded, or selfdestructed. Verify addresses against a trusted registry, not against memory of a past deploy.