# Access Control

Authorisation in a contract is the only thing standing between a public function and arbitrary state. There is no middleware, no session, and no user interface that can help: every function reachable from outside is reachable by anyone, and the only question is whether the check inside it holds.

RULEBOOK/SECURITY.md §3 governs. Its absolute rule — client-side visibility is never authorization — applies literally here, because "the UI hides the admin button" is not a control a contract can see.

## The required analysis per function

For **every** state-changing function, answer in writing:

1. **Who may call this?** A specific account, a role holder, anyone, or a contract check.
2. **What is the worst outcome if an unauthorized caller calls it?** Stated as an impact: funds move, funds lock, config breaks, contract bricked.
3. **What does the caller gain by calling it repeatedly, out of order, or in the same transaction as something else?**
4. **What is the negative path test?** The specific test that proves an unauthorized call reverts.

This is a required line item in review, not an optional note. "No check needed" is an answer; an unasked question is a defect.

## `msg.sender`, never `tx.origin`

```solidity
// PROHIBITED: phishing primitive. Any contract the owner ever interacts with
// can route a call so that tx.origin == owner.
require(tx.origin == owner, "not owner");

// CORRECT
require(msg.sender == owner, "not owner");
```

`msg.sender` is the immediate caller — the thing that is actually invoking this contract now. `tx.origin` is the account that signed the transaction, which is the *user*, not the *caller*, for any call routed through a contract. Authorising on `tx.origin` means authorising on "some contract the user touched is asking me to do this." Full treatment in `references/solidity-fundamentals.md`.

## `Ownable` and its successors

```solidity
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract FeeManager is Ownable {
    uint256 public feeBps;

    constructor(address initialOwner) Ownable(initialOwner) {}

    function setFeeBps(uint256 newFee) external onlyOwner {
        if (newFee > MAX_FEE_BPS) revert FeeTooHigh(newFee);
        feeBps = newFee;
        emit FeeUpdated(newFee);
    }
}
```

| Pattern | What it fixes |
|---|---|
| `Ownable` | A single authorised account; `transferOwnership` to change it. |
| `Ownable2Step` | The new owner must **accept**. Fixes transfers to a typo'd or un-controlled address permanently bricking admin functions. |
| `AccessControl` | Role-based: `DEFAULT_ADMIN_ROLE`, plus arbitrary roles with `grantRole`/`revokeRole`, and per-role `onlyRole` guards. |
| `AccessManager` | A central authority contract that grants time-bounded, target-scoped, function-scoped permissions — including delayed execution for sensitive operations. |

Choose on the actual requirement:

- **One trusted operator, never rotates** → `Ownable`.
- **Ownership may be transferred** → `Ownable2Step`. Almost always the right choice over `Ownable`.
- **Multiple distinct privileges** (upgrader, pauser, fee setter, minter) → `AccessControl`, with each role granted to a distinct address or multisig.
- **A governance process with delays and scoped grants** → `AccessManager`, usually behind a timelock or a multisig.

**Never implement authorisation yourself when OpenZeppelin's covers the case.** The value of the library is its audit history, not its lines.

## Deny by default

A new function has no access until it is explicitly granted. Do not model authorisation as an allowlist that is "everything not in the blocklist".

```solidity
// BAD: everyone can call, unless they happen to be in a denylist.
mapping(address => bool) public blocked;
function privileged() external {
    require(!blocked[msg.sender], "blocked");
    ...
}

// GOOD: nobody can call, unless granted the role.
function privileged() external onlyRole(FEE_SETTER_ROLE) { ... }
```

The denylist form fails in three ways: it is per-address so adding a new admin requires a transaction per address; it is silent when the blocklist is empty; and it has no story for a compromised new address nobody thought to block.

## Initialiser protection and front-running

An initialised-once function is an authorisation boundary that gets skipped surprisingly often.

```solidity
// BAD: anyone can call this first and become the owner.
address public owner;
function initialize(address newOwner) external {
    owner = newOwner;                       // no guard — first caller wins
}

// GOOD: guarded, and the guard is the authorisation.
address public owner;
bool private initialised;
function initialize(address newOwner) external {
    if (initialised) revert AlreadyInitialised();
    if (newOwner == address(0)) revert ZeroAddress();
    initialised = true;
    owner = newOwner;
    emit Initialised(newOwner);
}
```

Deploy-and-initialise in the same transaction (a factory, or a constructor) removes the race entirely. `Ownable`'s constructor path is the cleanest version of this. For upgradeable contracts specifically: an uninitialised **implementation** contract is a standing invitation — anyone can call its `initialize` and take ownership of the implementation, which is not the proxy's state but is still an authority worth stealing (and may host a `selfdestruct`). Either initialise the implementation in the constructor or leave it empty and never use it directly.

## `selfdestruct` and delegatecall hazards

```solidity
// A destroy function in a deployed contract is a permanent, unauthenticated
// griefing primitive unless guarded.
function destroy() external onlyOwner {
    selfdestruct(payable(owner));
}
```

- **A `selfdestruct` with an owner check is a single point of total, irreversible loss.**
- **In an upgradeable proxy, a `selfdestruct` in the *implementation* destroys the logic contract.** Proxies that then `delegatecall` to a destroyed address behave per the chain's rules — version-dependent — and the contract is bricked. Never deploy an implementation with a callable `selfdestruct`.
- **`delegatecall` to an address that is not a fixed, audited contract is arbitrary code execution with your storage and your `msg.sender`.** Guard the address in the same place you guard every other privileged input.
- The chain's rules for `selfdestruct` have changed (EIP-3529 removed the refund; the Cancun-fork rules restricted its storage-clearing behaviour). Verify the current semantics before reasoning about what a destroy does.

## Ownership renouncement

`renounceOwnership()` sets the owner to zero, permanently. It is irreversible, and it is a way to make a contract admin-less — which is exactly what a "trust-minimised" contract wants.

Do not renounce:

- A contract whose owner can still change a fee, pause withdrawals, or upgrade logic. That is not decentralisation, it is abandonment with the authority still in the design.
- A contract where a bug will need an operator. Renouncing removes the ability to fix anything, forever.

Renounce only when the privileges genuinely do not exist any more. And when the privilege is "none", consider not declaring an `Ownable` at all.

## Timelocks and multisig ownership

For anything that changes value flow, configuration, or the upgrade target:

- **Multisig ownership** removes the single-key failure mode. A 2-of-3 or 3-of-5 threshold is the practical floor.
- **A timelock** adds a delay between the decision and its execution, which gives users an exit window. `TimelockController` (OpenZeppelin) is the standard implementation.
- **Both together** is the standard for a protocol with a governance process. Neither alone is a governance system.

A timelock's delay must be long enough for affected users to observe and exit. That length is a product decision (Level 2/3), and it must be stated, not left as a default.

```solidity
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

contract Controlled {
    address public immutable timelock;
    constructor(address _timelock) {
        timelock = _timelock;
    }
    function pause() external {
        if (msg.sender != timelock) revert NotTimelock(msg.sender);
        paused = true;
        emit Paused();
    }
}
```

## The negative path test

For every authorisation check, the test suite must contain the **actual unauthorized call** and assert it reverts with the **specific** error. SECURITY §3.2 requires this and DELIVERY-STANDARDS §5 requires evidence.

```solidity
// The test that matters:
function test_RevertWhen_nonOwnerSetsFee() public {
    vm.prank(alice);                          // not the owner
    vm.expectRevert(abi.encodeWithSelector(OwnableUnauthorizedAccount.selector, alice));
    feeManager.setFeeBps(100);
}
```

A test that only proves the authorised path works is a test of the happy path. It is not a test of authorisation.

## Failure modes

- **`tx.origin` for authorisation.** Phishing primitive.
- **A denylist used as access control.** Fails on the first unblocked address.
- **An unguarded `initialize`.** First caller becomes the owner. A standard, and free, exploit during deployment.
- **A deployed implementation contract left uninitialised.** Stolen authority, or bricked, depending on its contents.
- **`renounceOwnership` on a contract that still holds live privileges.** Abandonment, not decentralisation.
- **A solo EOA as the owner of a fee-changing function.** One key compromise changes the economics of every user's funds.
- **A timelock with a default and unexamined delay.** A 10-minute delay is not an exit window.
- **An `onlyOwner` function that does something to *other* users' funds without a timelock or a multisig** — the check holds, but the design is an unaccountable authority.
- **No test for the unauthorized path.** The most common missing test in the entire ecosystem.
- **`require(msg.sender == owner)` written on a function that should have had no owner at all** — an authorisation answer of "one EOA from launch" chosen by default.
- **Assuming `public` visibility is a safe default.** It means anyone can call it.