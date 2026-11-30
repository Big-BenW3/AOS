# Storage and Memory

Storage is a contract's most expensive resource and its only persistent one. Operations on it dominate the cost of every state-changing transaction, and a layout decision made at deployment time is permanent. This document covers what storage costs, how slots are packed, and where the copies are wasted.

## Slots

EVM storage is 2^256 slots of 32 bytes each. A state variable occupies one or more consecutive slots, allocated forward from slot 0 in declaration order; inside a slot, the first-declared value type occupies the low-order bytes and each following one takes the next range upward.

```solidity
contract Layout {
    uint256 a;      // slot 0, full
    address owner;  // slot 1, 20 bytes, 12 unused
    bool paused;    // slot 2, 1 byte, 31 unused
}
```

Three slots, and 43 bytes wasted across them. Packing fixes this.

## Packing: a real before and after

```solidity
// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

// BEFORE — four slots, four SSTORE/SLOAD operations.
contract AccountUnpacked {
    uint128 totalDeposited;    // slot 0, 16 bytes used
    uint64 lastActivityAt;     // slot 1, 8 bytes used
    uint64 nonce;              // slot 2, 8 bytes used
    address owner;             // slot 3, 20 bytes
    bool frozen;               // slot 4, 1 byte
    uint32 tier;               // slot 5, 4 bytes
}

// AFTER — two slots.
contract AccountPacked {
    // slot 0
    uint128 totalDeposited;    // 16 bytes
    uint64 lastActivityAt;     // 8 bytes
    uint64 nonce;              // 8 bytes  -> 32 bytes, slot full

    // slot 1
    address owner;             // 20 bytes
    uint32 tier;               // 4 bytes
    bool frozen;               // 1 byte -> 25 bytes used
}
```

The second layout halves the storage writes and reads for this structure. Note the mechanism: **a single `SSTORE` writes a whole slot**, so a write to `owner` in the unpacked version costs a slot-write to slot 3, while in the packed version it costs a read-modify-write of slot 1. The packed version wins when the variables are updated independently often, and is *not* a win when they are always updated together — in that case two variables sharing a slot cost the same as one.

**Packing rules and constraints:**

- Only value types pack. `string`, `bytes`, arrays, and mappings always occupy whole slots.
- Mappings and dynamic arrays always begin at a fresh slot (their slot index is consumed, even though the slot's content is the "empty" marker).
- Inherited state variables are laid out **after** the base contract's, in declaration order per contract in the inheritance list — the linearisation order, not source order. In upgradeable contracts this is the rule that causes collisions.
- Structs and fixed-size arrays pack internally and start at a fresh slot.
- **Ordering tip:** put the slot-filling types first in each group so the remainder is a single, larger tail.

## Mapping slot derivation

For `mapping(K => V) value` declared at slot `s` with key `k`:

```
slot(k) = keccak256(abi.encode(k, s))
```

For nested mappings, iterate: the outer mapping's *value slot* is itself the `s` for the inner encoding.

This is why "reading a mapping" is not one `SLOAD`: it is a keccak hash plus an `SLOAD`, and why the compiler cannot know statically how hot a mapping is. Enumerable mappings (`EnumerableSet`, `EnumerableMap` from OpenZeppelin) additionally keep the keys in a dynamic array declared at its own slot, so element `i` lives at `keccak256(abi.encode(arraySlot)) + i` — that is an extra slot per insert plus an array read to enumerate.

```solidity
// The slot for balances[msg.sender] is:
//   keccak256(abi.encode(msg.sender, 0))
// Where 0 is the storage slot of the `balances` declaration.
mapping(address => uint256) public balances;
```

The practical consequence: you cannot estimate storage cost without the layout. You compute it. `forge inspect <Contract> storage layout` (or the compiler's storage-layout output) prints the real slots.

## Storage, memory, calldata: copy cost

| Operation | Cost |
|---|---|
| Reading a `storage` value into a local | One `SLOAD` (plus slot arithmetic for a mapping) |
| Copying a whole `storage` array/struct into `memory` | An `SLOAD` **per element** plus a memory allocation |
| Reading an external `calldata` array | Free per element; no copy |
| Writing a local to `storage` | One or more `SSTORE`s, plus a `SLOAD` if the slot is partially updated |

Three rules that follow:

**1. Never copy a storage array to iterate it.** Reading `uint256[] storage s = _arr; s[i]` is the same cost as `_arr[i]` and copies nothing. But `uint256[] memory m = _arr;` copies every element.

```solidity
// BAD: copies the whole array into memory, one SLOAD per element.
uint256[] memory copy = _balances;
for (uint256 i; i < copy.length; ++i) {
    total += copy[i];
}

// GOOD: iterates storage directly.
uint256 total;
for (uint256 i; i < _balances.length; ++i) {
    total += _balances[i];
}
```

**2. Cache repeated storage reads in locals within a function.** Every read of a hot mapping is a keccak plus an `SLOAD`.

```solidity
// BAD: three SLOADs plus three keccaks.
require(balances[msg.sender] >= fee, "fee");
balances[msg.sender] -= fee;
emit Paid(msg.sender, fee);

// GOOD: one read, one write.
uint256 bal = balances[msg.sender];
require(bal >= fee, "fee");
balances[msg.sender] = bal - fee;
emit Paid(msg.sender, fee);
```

**3. Pass read-only external parameters as `calldata`.** It is free; the `memory` equivalent is a paid copy.

## `SSTORE` and `SLOAD` costs

Storage operations are the dominant cost of a state-changing transaction — an order of magnitude more than the equivalent arithmetic. Consequences:

- **Removing one storage write is worth more than removing ten opcodes.** Optimise the state shape before the code.
- **A write in a loop is a cost that scales with input, and an attacker controls the input.** Unbounded storage writes are a cost and a DoS vector at once.
- **Cold vs warm matters.** Since EIP-2929, the first touch of a slot or an account in a transaction is far more expensive than subsequent ones. Reading the same slot twice in a transaction is cheap; reading it once in each of two transactions is not.

Exact figures change per hard fork. **Never quote a gas number from memory.** Look up the current schedule before putting a number in a report, or state the cost qualitatively (PROBLEM-SOLVING §5).

## Gas refunds

Setting a storage slot to zero refunds some gas. Two constraints:

1. **The refund is capped** as a fraction of the transaction's gas (changed by EIP-3529, which also removed the `selfdestruct` refund). Do not rely on a delete producing a net-cheap transaction.
2. **A refund cannot exceed a fraction of the transaction gas**, so a transaction that only deletes storage can still have a non-negligible cost.

`delete mapping[key]` zeroes the value in place; `delete array[i]` zeroes the element **without** shortening the array (use `.pop()` to shrink, which is a different operation). Deleting a struct zeroes every field, including ones already zero.

## Transient storage (`tstore` / `tload`)

Transient storage is a separate, gas-cheaper space that behaves like storage for the duration of a transaction and is **cleared at the end of it** (EIP-1153, available in Solidity from a version requiring the `cancun` EVM version — version-dependent; verify the pragma and the deployment target).

```solidity
function protected() external {
    // A transient reentrancy lock: cheap, and self-clearing.
    assembly {
        if tload(0x01) { revert(0x01, 0x00) }
        tstore(0x01, 1)
    }
    // ... work ...
    assembly { tstore(0x01, 0) }
}
```

Use it for: reentrancy locks, callback guards, and per-transaction scratch state that must not persist. Do not use it for anything that must survive the transaction, and do not use it where a `memory` variable would do — memory is still cheaper and does not require an EVM version gate.

## The layout every upgradeable contract needs

For a proxy-based contract, storage layout is append-only. Never reorder, never reuse, never remove:

```solidity
// Slot layout — MUST be append-only. New state goes at the end.
contract Storage {
    // Inherited (do not reorder)
    address public owner;            // slot 0
    uint256 public fee;              // slot 1

    // v1 additions
    mapping(address => uint256) public balances;   // slot 2 (slot index consumed)
}

contract StorageV2 is Storage {
    // v2 additions — appended only
    uint256 public newField;         // slot 3
    mapping(address => uint256) public extra;      // slot 4
}
```

Print the layout before every upgrade, diff it against the previous version, and make the diff show only appends. A single reordering silently corrupts every existing user's data with no error anywhere.

## Failure modes

- **Copying a storage array to iterate it.** An `SLOAD` per element for no benefit.
- **Repeated storage reads in one function.** Cache in a local.
- **Packing variables that are always updated together.** No saving, and the layout is now coupled for no reason.
- **Unpacked layout left over from an initial draft.** A permanent cost across every transaction.
- **A mapping value updated in a loop over an attacker-supplied length.** Cost and DoS.
- **Assuming a `delete` is free or makes the transaction cheaper.** It is refundable, capped, and can be net-positive-cost.
- **`delete arr[i]` used to shrink an array.** It zeroes in place and does not change `.length`.
- **Relying on a documented gas number.** Fork-dependent. Verify or state qualitatively.
- **Upgrading with a reordered or re-slot-ed layout.** Silent, permanent data corruption. Diff the layout every time.
- **Assuming `mapping` values are private.** Slot derivation is deterministic and public; anyone can read any slot.
- **Transient storage used for state that must persist.** It is cleared per transaction.