# Gas Optimization

Gas is not a performance metric; it is the cost every user pays to use the contract, and for some users it is the difference between usable and unusable. Optimising it is legitimate engineering. Optimising it *at the expense of correctness* is one of the most expensive mistakes available in this domain, because the cost of a bug is not a slow endpoint — it is drained funds that cannot be recovered.

RULEBOOK/ENGINEERING-PHILOSOPHY.md §2.3 governs: **maintainability over cleverness.** Where this document's techniques and that rule conflict, that rule wins and the conflict is raised.

## The optimisation order

Work top-down. Techniques at a lower tier do not compensate for a mistake at a higher one.

| Tier | What | Typical payoff |
|---|---|---|
| 1. Algorithm | Remove the redundant computation entirely | The largest, by orders of magnitude |
| 2. Architecture | Store less on-chain; use events for off-chain data; remove an unnecessary contract call | Very large |
| 3. State | Fewer slots, packed, and fewer writes | Large |
| 4. Data location | `calldata` over `memory`; `memory` over `storage` | Moderate |
| 5. Bytecode | `unchecked`, short-circuit ordering, cached reads | Small, per-op |

**A storage write removed by a better algorithm beats every bytecode trick combined.** Start at tier 1. The commonest failure is a review comment requesting an `unchecked` on a loop that should not iterate at all.

## Tier 1–2: algorithm and architecture

**Do not compute on-chain what an indexer computes for free.** A "score" that only a UI reads is an event, not storage.

```solidity
// BAD: writes on every deposit so an UI can show a historical series.
uint256 public lifetimeDeposits;
function deposit(uint256 amount) external {
    balances[msg.sender] += amount;
    lifetimeDeposits += amount;                 // SSTORE that no contract ever reads
    emit Deposited(msg.sender, amount);
}

// GOOD: the same information, as an event, for a fraction of the cost.
function deposit(uint256 amount) external {
    balances[msg.sender] += amount;
    emit Deposited(msg.sender, amount);         // the historical series is derivable off-chain
}
```

**Batch what does not need to be per-transaction.** Accumulate in a variable; flush onto one path.

**Remove the intermediate.** Every internal hop you delete removes call overhead and a `msg.sender` change (which is itself a security consideration — fewer hops means fewer surfaces).

## Tier 3: state

- **Pack** the layout (see `references/storage-and-memory.md`).
- **Cache** storage reads in locals within a function.
- **Never read storage inside a loop** when the value is loop-invariant.
- **Prefer a smaller type that packs** over `uint256` when it fits in a shared slot *and* the sharing is real.

## Tier 4: data location

**`calldata` over `memory` for read-only external parameters.** Calldata is free; the memory copy is paid, and it is paid again on each nested copy.

```solidity
// BAD: copies the whole array into memory.
function sum(uint256[] memory values) external pure returns (uint256 total) { ... }

// GOOD: no copy; the compiler also forbids mutation.
function sum(uint256[] calldata values) external pure returns (uint256 total) {
    for (uint256 i; i < values.length; ++i) {
        total += values[i];
    }
}
```

**`memory` over `storage` where mutations are genuinely needed.** This is a copy cost paid once to avoid many `SLOAD`s — usually the right trade for a struct or a small array that is written several times.

## Tier 5: bytecode

### Custom errors over revert strings

```solidity
// BAD: the string is ABI-encoded at runtime, and it costs storage-proportional
// bytecode in the contract.
require(amount <= balances[msg.sender], "InsufficientBalance");

// GOOD: a selector plus 32 bytes per argument. Cheaper, and typed at the ABI
// so callers can catch it structurally.
error InsufficientBalance(address account, uint256 have, uint256 want);
if (amount > balances[msg.sender]) {
    revert InsufficientBalance(msg.sender, balances[msg.sender], amount);
}
```

Custom errors are cheaper in gas and better in design: the error surface becomes a typed part of the contract's API, and `try/catch` can distinguish failure reasons structurally rather than by string comparison. See `references/error-handling.md`.

### `unchecked` and its correct use

Solidity 0.8 checks arithmetic by default. `unchecked` removes the check.

```solidity
// CORRECT: the bound is stated and obvious.
for (uint256 i; i < arr.length; ) {
    unchecked { ++i; }          // i < arr.length was just verified; no overflow is possible
}

// CORRECT: the operands are bounded by an earlier check, so the multiply cannot wrap.
uint256 fee;
unchecked { fee = (amount * feeBps) / 10_000; }   // amount <= MAX_AMOUNT, feeBps <= MAX_FEE_BPS

// WRONG: no bound stated. Underflow wraps to an enormous balance.
unchecked {
    balances[msg.sender] -= amount;
}
```

**The rule: an `unchecked` block requires an adjacent comment stating the proven bound.** No comment, no `unchecked`. This is the same discipline as a non-null assertion in Dart — it is a claim the compiler cannot check.

### Short-circuit ordering

Evaluate the cheapest and most-likely-failing condition first.

```solidity
// BAD: reads storage before the cheap, usually-failing check.
require(balances[msg.sender] >= amount && msg.sender != address(0), "...");

// GOOD: cheap check first; the storage read is skipped for the common failure.
if (msg.sender == address(0)) revert ZeroAddress();
if (balances[msg.sender] < amount) revert InsufficientBalance(...);
```

### `immutable` and `constant`

```solidity
uint256 public constant MAX_FEE_BPS = 1_000;          // no storage slot, inlined at compile time
address public immutable factory;                      // storage slot, set once in the constructor
```

`constant` values are inlined into every use; `immutable` values occupy a slot but skip a `SSTORE` in the constructor path. Neither can be changed after deployment, which is usually a security feature rather than a limitation.

### `uint` over `uint256`, revisited

`uint256` is the EVM's native word size. Smaller types are *not* automatically cheaper — each is still loaded into a 256-bit word for arithmetic, so a `uint128` operation is not half a `uint256` operation. Smaller types pay off only when they **pack into a slot with other variables**, which is the storage-layout benefit described above. Optimising "use uint128 for gas" without a packing benefit adds conversions and no savings.

## What this skill will not do

**This document contains no gas numbers.** Gas costs change per hard fork, and a quoted figure that is out of date is a fabricated fact. Before reporting a number, look up the current schedule for the chain and fork in use. Reporting "an order of magnitude" or "one storage write" is always safe and usually more useful.

Similarly, no benchmark numbers appear here. `forge snapshot` / `forge test --gas-report` against *this* contract on *this* compiler version is the only benchmark that means anything.

## The rule that outranks everything above

> **Readability and safety outrank micro-optimisation.** (RULEBOOK/ENGINEERING-PHILOSOPHY.md §2.3, §2.11)

An optimisation that requires a comment to be understood is only allowed with a comment stating **what** is optimised and **why it matters** — a named cost, at a named scale. "Saves gas" is not a reason. "Saves one SSTORE on a function called on every user deposit" is a reason.

An optimisation that changes observable behaviour — different rounding, a different revert condition, a dropped event — is a behaviour change, not an optimisation, and it goes through review accordingly.

## Failure modes

- **Optimising bytecode before the storage shape.** The wrong tier; the payoff does not exist.
- **`unchecked` with no stated bound.** The most common way an "optimisation" drains a contract.
- **Revert strings in new code.** More expensive and worse design than a custom error.
- **`uint128` chosen for gas with no packing partner.** Conversion cost, no slot saving.
- **Storage read inside a loop where a local would do.**
- **`memory` where `calldata` was correct.** A paid copy on every call.
- **Writing history to storage** a UI could derive from events.
- **Reporting a gas figure from memory.** Fork-dependent, and possibly wrong — a fabricated number.
- **A benchmark claimed without a run.** DELIVERY-STANDARDS §2.3 violation.
- **An optimisation that changes rounding or revert semantics and is described as "just gas".**