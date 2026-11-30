# Error Handling

Solidity has three native ways to stop execution, and they are not interchangeable. Choosing the wrong one produces either an unreadable failure mode or — far worse — an `assert` that costs every user gas and, when it fires, consumes the transaction's entire gas.

## The three mechanisms

| Mechanism | Semantics | Costs gas on failure | Use for |
|---|---|---|---|
| `require(cond, ...)` | Reverts and refunds remaining gas; refundable | Yes | **Input validation and access control.** Anything caused by the caller's input or the caller's identity. |
| `revert CustomError(args)` | Same as `require` but typed and typed-decoded by callers | Yes | **The default in modern contracts.** All validation, access control, and pre-condition checks. |
| `assert(cond)` | Reverts **and consumes all remaining gas** (a `Panic`) | No — it burns the gas | **Invariants that must never be violated by any code path.** Only for conditions a correct implementation cannot break. |

```solidity
// require / revert: correct for input validation.
if (amount == 0) revert ZeroAmount();
if (balances[msg.sender] < amount) revert InsufficientBalance(msg.sender, balances[msg.sender], amount);

// assert: correct for an invariant the contract's own logic must never violate.
assert(totalSupply == totalMinted - totalBurned);   // arithmetic bookkeeping, not caller input
```

**The distinction that matters:**

- **Input validation** is about what the caller supplied. Failure is expected, recoverable, and cheap. Use `revert` with a typed error.
- **Invariant assertion** is about what the contract itself guarantees. Failure means a bug in *your* code, not in the caller's. Use `assert` so it is loud and so it cannot be silently swallowed.
- **Never `assert` on user input** — including array indices, balances, config values, or anything derived from calldata. An assertion that fires on user input consumes the caller's entire gas budget, turns a cheap rejected transaction into an expensive one, and creates a griefing vector: an attacker can repeatedly send inputs that pass your validation but fail an assertion deep in the logic, at your users' expense.

## Custom errors

```solidity
// Errors.sol — one declaration site per contract family.
error Unauthorized(address caller);
error ZeroAddress();
error ZeroAmount();
error InsufficientBalance(address account, uint256 have, uint256 want);
error StalePrice(uint256 updatedAt, uint256 maxAge);
error TransferFailed(address to, uint256 amount);
```

Declare errors at a shared location so the whole contract family speaks one vocabulary. Then:

- **Cheaper than revert strings.** A `require(cond, "message")` ABI-encodes a dynamic string at runtime; an error is a 4-byte selector plus 32 bytes per argument.
- **Typed and catchable.** `try/catch` can catch specific errors:
  ```solidity
  try registry.register(token) {
      emit Registered(token);
  } catch InsufficientBond(uint256 have, uint256 want) {
      bond += (want - have);
      registry.register{value: want}(token);
  } catch Error(string memory reason) {
      revert RegistrationFailed(reason);
  }
  ```
- **Structured information.** Arguments carry the *actual* offending values, which is what an operator needs and what an analytics pipeline indexes.
- **A testable contract surface.** `vm.expectRevert(abi.encodeWithSelector(InsufficientBalance.selector, ...))` is precise; matching a revert string is not.

**Never revert with a bare string in new code.** If you inherit a contract that does, wrap it or leave it (it is not your defect), but do not add to it.

## `require` vs `revert` with a custom error

Equivalent for a single condition; `revert` is strictly more capable (typed arguments, catchable). Prefer:

```solidity
// Prefer this:
if (amount > balances[msg.sender]) {
    revert InsufficientBalance(msg.sender, balances[msg.sender], amount);
}
```
```solidity
// Over this:
require(amount <= balances[msg.sender], "InsufficientBalance");
```

`require` remains correct and readable for a single boolean condition where no data is needed, e.g. `require(msg.sender == owner, "not owner")` in a small contract. Be consistent within a codebase.

## Error bubbling and `try/catch`

An uncaught error from an external call **propagates and reverts the calling transaction**. For internal calls the revert likewise bubbles up.

`try/catch` catches:

- `catch { ... }` — every failure, no data.
- `catch Error(string memory reason) { ... }` — `require(cond, reason)` and `revert('reason')`.
- `catch Panic(uint256 code) { ... }` — panics, with the code.
- `catch MyCustomError(args) { ... }` — typed custom errors.

Rules for `try/catch`:

- **Only use it where you have a recovery path.** Swallowing a failure silently is CODE-QUALITY §4.2's empty-catch defect in a dress. If you catch and continue, you must change what the transaction does next.
- **A failed internal logic call reverts the caller unless caught** — do not assume a `try` around an internal `this.f()` style call is cheap; it is a real external call frame.
- **Prefer checking return values** for calls you expect to succeed (`.call` returning a bool) and `try/catch` for calls whose failure is part of normal operation.
- **Do not catch `Panic` and continue.** A panic is a genuine internal defect; continuing produces a corrupted state.

## `Panic(uint256)` vs `Error(string)`

| | `Error(string)` | `Panic(uint256)` |
|---|---|---|
| Source | `require(cond, "reason")`, `revert("reason")` | Internal failure: assertion, arithmetic overflow/underflow, array out of bounds, zero division, invalid enum conversion, bad memory access |
| Meaning | A deliberate, expected failure with a message | Something the contract's own invariants forbade |
| Your response | Expected; handle it | Investigate it. Never continue past it. |

Well-known `Panic` codes (verify against the compiler's current table before quoting a number in a report — the values below are the long-standing ones):

| Code | Meaning |
|---|---|
| `0x00` | Generic compiler-inserted panic |
| `0x01` | `assert` failed |
| `0x11` | Arithmetic overflow/underflow (checked math) |
| `0x12` | Division or modulo by zero |
| `0x21` / `0x22` | Invalid enum value conversion |
| `0x31` | `pop()` on an empty array |
| `0x32` | Array index out of bounds |
| `0x41` | Out of memory |
| `0x51` | Call to an uninitialised internal function pointer |

Distinguishing the two in a `catch` is exactly how you separate "the caller did something invalid" from "my contract is broken" — which is the separation that makes an incident investigable.

## Design: errors as a contract surface

Model the failure modes the contract actually has, not the ones the function happens to check first.

```solidity
// A poorly designed error surface:
error Error1();   // "bad input" — but what input?
error Error2();   // "not allowed" — but what role?

// A designed one:
error NotAuthorised(address caller, bytes32 role);
error StakeTooLow(address account, uint256 provided, uint256 required);
error PoolOverflow(uint256 attempted, uint256 capacity);
error WindowClosed(uint256 now, uint256 opensAt);
```

The second set is readable as a list of ways this contract can refuse you — which is the contract's real API, and what a frontend must handle per failure. Every error in the second list becomes a UI state. Every error in the first list becomes a generic "transaction failed".

## Failure modes

- **`assert` on caller-supplied input.** Gas-burning griefing vector, and the user pays for your assert.
- **`require` with a dynamic string in new code.** More expensive and uncatchable in a typed way.
- **`catch {}` with no handling.** Swallowing a failure is not a recovery path.
- **Catching `Panic` and continuing.** A panic is a contract defect; continuing corrupts state.
- **Assuming a reverted external call reverts the caller.** It does not unless unchecked. Check the return value or the call is a silent no-op.
- **`revert` in the middle of state changes.** Reverts unwind, so it is safe — but it costs the gas of the work done, so place the check as early as the data allows.
- **Reverting with no reason at all.** Undebuggable in production and untestable in the suite.
- **Catching an `Error(string)` from a token transfer and reporting it as a custom error.** You lose the failure detail. Wrap it, keep it in the event log.
- **`revert` with a value that is never read by callers.** Fine, but a sign the error surface was designed for the contract's convenience rather than the caller's.
- **Using `assert` to patch an "impossible" branch.** If it is reachable, `revert`. If it is not reachable, there is nothing to check.