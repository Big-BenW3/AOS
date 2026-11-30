# Testing and Fuzzing

A contract test suite has one job: **prove that the failure modes are unreachable**, not that the happy path produces the expected number. A suite that passes on a drained contract is not evidence of anything. This document defines what each test class proves, and what a test must demonstrate to count.

## Unit tests: the floor, not the goal

For every function, three cases minimum:

| Case | What it proves |
|---|---|
| Normal path | The function does what it says |
| Boundary | It handles `0`, `MAX`, `type(uint256).max`, an empty array, a single-element loop |
| Revert path | Every `revert` statement is reached and reverts with the **specific** error |

Foundry, or the Hardhat equivalent:

```solidity
// test/Vault.t.sol
import {Test} from "forge-std/Test.sol";
import {Vault} from "../src/Vault.sol";

contract VaultTest is Test {
    Vault vault;
    address alice = address(0xa11ce);
    address attacker = address(0xbad);

    function setUp() public {
        vault = new Vault();
        vm.deal(alice, 10 ether);
        vm.deal(attacker, 10 ether);
    }

    function test_deposit_thenWithdraw_roundTrips() public {
        vm.prank(alice);
        vault.deposit{value: 1 ether}();

        vm.prank(alice);
        vault.withdraw(1 ether);

        assertEq(address(vault).balance, 0);
        assertEq(alice.balance, 10 ether);
    }

    // The negative authorisation path — required, not optional (SECURITY §3.2).
    function test_RevertWhen_unauthorised() public {
        // Any caller who is not permitted must be refused, with the real error.
        vm.expectRevert();
        vault.deposit{value: 1 ether}();
    }

    function test_RevertWhen_withdrawExceedsBalance() public {
        vm.startPrank(alice);
        vault.deposit{value: 1 ether}();
        vm.expectRevert(
            abi.encodeWithSelector(InsufficientBalance.selector, alice, 1 ether, 2 ether)
        );
        vault.withdraw(2 ether);
        vm.stopPrank();
    }
}
```

Rules:

- **`vm.prank` is the authorisation boundary.** Test every role, including the absence of one.
- **Assert on state and on balances, not only on events.** An event with no state change proves logging.
- **Assert the specific error**, not just `revert`. `vm.expectRevert()` with no selector accepts a revert for the wrong reason.
- **Test the empty case and the `type(...).max` case** for every numeric input.

## Invariant testing

An invariant is a property that must hold after **every** transaction, regardless of the sequence. This is the highest-value test class for a contract, and it catches bugs that no hand-picked unit case does.

```solidity
// test/Vault.invariants.t.sol
contract VaultInvariantTest is Test {
    Vault vault;
    VaultHandler handler;

    function setUp() public {
        vault = new Vault();
        handler = new VaultHandler(vault);
        targetContract(address(handler));
    }

    // Fund the handler so the fuzzer can call deposit.
    function setUp() public {
        vm.deal(address(handler), 100 ether);
    }

    function invariant_contractBalanceCoversUserClaims() public view {
        uint256 total;
        address[] memory actors = handler.actors();
        for (uint256 i; i < actors.length; ++i) {
            total += vault.balances(actors[i]);
        }
        assertGe(address(vault).balance, total);   // solvency, always
    }

    function invariant_noUnexpectedBalanceChange() public view {
        assertEq(address(handler).balance, handler.startingBalance() + vault.claimable(address(handler)));
    }
}
```

Good invariants for a value-custody contract:

- Contract balance ≥ the sum of internal balances (solvency).
- Total supply equals the sum of all per-account credits (conservation).
- No account's balance exceeds the total minted minus the total burned.
- The admin can never change a value that changes another user's claim without an event.
- Any function guarded by `onlyOwner` is uncallable after ownership is transferred.
- A paused contract cannot release funds.

Write the invariant as a sentence before writing the assertion. If you cannot state it, you do not know what your contract guarantees — which is itself the finding.

## Stateful fuzzing

The invariant test's *handler* is what makes it fuzzing rather than a unit test. The handler restricts the fuzzer to a valid action space and records what happened:

```solidity
// test/VaultHandler.sol
contract VaultHandler is Test {
    Vault immutable vault;
    address[] public actors;
    mapping(address => uint256) public deposited;

    constructor(Vault _vault) {
        vault = _vault;
        actors.push(alice);
        actors.push(bob);
    }

    function deposit(uint256 actorSeed, uint256 amount) public {
        address actor = actors[actorSeed % actors.length];
        amount = bound(amount, 1, 10 ether);      // constrain the fuzzer's inputs
        vm.startPrank(actor);
        vault.deposit{value: amount}();
        vm.stopPrank();
        deposited[actor] += amount;
    }

    function withdraw(uint256 actorSeed, uint256 amount) public {
        address actor = actors[actorSeed % actors.length];
        amount = bound(amount, 0, deposited[actor]);   // never withdraw more than deposited
        if (amount == 0) return;
        vm.startPrank(actor);
        vault.withdraw(amount);
        vm.stopPrank();
        deposited[actor] -= amount;
    }
}
```

`bound()` is essential: an unbounded fuzzer wastes runs on inputs outside the contract's domain. Constrain to the domain, then let the fuzzer find the sequence.

Run with the point of finding a counterexample, and treat the counterexample as a defect, not as a fuzz false positive. Re-run with the same seed after a fix to confirm the fix.

## Differential testing

Compare an optimised implementation against a straightforward reference implementation over the same random inputs.

```solidity
// One test that asserts both implementations agree on every input.
function testFuzz_OptimisedMatchesReference(
    uint256 amount,
    uint256 actorSeed
) public {
    amount = bound(amount, 0, type(uint128).max);
    uint256 expected = reference.compute(amount);       // unoptimised but obviously correct
    uint256 actual = optimised.compute(amount);
    assertEq(actual, expected);
}
```

This is the correct way to validate any gas optimisation. An optimisation that changes rounding, reverts on a new boundary, or breaks a transform is a behaviour change, and differential testing is how you find it (RULEBOOK/ENGINEERING-PHILOSOPHY.md §2.3).

## Formal verification / symbolic execution

Symbolic execution (Foundry's symbolic mode, Halmos, KEVM-based tools) explores execution paths abstractly and can prove properties rather than sample them. Useful for self-contained arithmetic and for a small number of invariants over a small state space. Its limits are real: state explosion, poor coverage of complex control flow, and a high modelling burden. Use it as a targeted proof for a specific invariant, not as a substitute for fuzzing.

## Static analysis, and its limits

Slither and Mythril are static analysers: Slither for detector-based patterns, Mythril for symbolic execution over the bytecode.

| They find | They do not establish |
|---|---|
| Reentrancy-shaped code, `tx.origin` use, dangerous delegatecall, uninitialised variables, shadowed state, timestamp dependence | That the contract is correct or safe |
| Unprotected `selfdestruct`, missing access control patterns, unused return values | The authorisation model is right, or that the invariant holds |
| Centralisation indicators and AST-level anomalies | Whether a value is exploitable |

**Triage every finding.** A dismissed finding needs a one-line justification; an ignored run needs to be reported as not having happened. Static analysis output is a lead, never a conclusion (RULEBOOK/PROBLEM-SOLVING.md §3).

## Fork testing

Test against the actual deployed dependencies at their actual addresses and code. This is the only test class that proves your contract composes with the real one.

- Fork at a pinned block. A "latest" fork drifts and makes failures irreproducible.
- Test the failure path: a mocked or failing dependency, a stale oracle, a reverting token.
- Test the realistic entry: real balances, real allowances, real decimals.
- Record the fork block in the handoff.

## What a test must prove

A test is evidence only if it establishes these, in writing:

1. **The failure mode is unreachable** — the specific attack or invalid input, actually attempted, actually refused.
2. **The invariant holds across a random sequence**, not a chosen one.
3. **The authorisation boundary** refuses every unauthorized caller, including the zero address, including the owner when the owner is not the caller.
4. **The optimised implementation matches the reference** where optimisation happened.
5. **The external composition** works against the real dependency at the real address.

"33 tests passed" is not evidence. "The invariant `solvency` held across 256 stateful runs with 5 actors; the unauthorized withdraw attempt reverted with `Unauthorized`; the differential test agrees on 10,000 inputs" is evidence.

## Coverage: a weak signal

Line coverage counts lines executed. It says nothing about which branches were taken with which values, and nothing about which revert statements were reached. 100% line coverage over assertions that never fire is a suite that proves nothing.

Use it as a smoke check that code is reachable, never as a quality measure. Report it alongside what it does not show.

## The evidence bar

RULEBOOK/DELIVERY-STANDARDS.md §2 and §5 apply in full. For a contract delivery:

- **Test output**, pasted verbatim, with the command that produced it.
- **The deployed address**, if deployed.
- **The on-chain verification record** (the explorer's verified-source page), which is what lets anyone else reproduce the review.
- **The compiler version and the optimiser settings** used to build the deployed bytecode.
- **The invariants asserted**, and the run count.
- **Fork test results** at the pinned block.
- **Static analysis output**, with triaged findings.
- **What could not be verified**, plainly — a fork that could not be reached, an environment without credentials (DELIVERY-STANDARDS §2.3: "I could not run this" is a legitimate delivery; an invented result is not).

Never fabricate a test result, a coverage number, or a gas figure. DELIVERY-STANDARDS §2.3 makes this absolute, and in this domain the cost is measured in user funds.

## Failure modes

- **A suite that tests only the happy path.**
- **`vm.expectRevert()` with no selector.** It accepts a revert for the wrong reason.
- **No invariant tests on a value-custody contract.** The most consequential omission available.
- **A fuzzer with no `bound()` constraints.** Wastes runs outside the domain.
- **A handler that can only call functions in a valid order.** Defeats the point of stateful fuzzing.
- **Coverage reported as a quality signal.**
- **Static analysis output pasted without triage.**
- **A differential test omitted for an optimisation.**
- **Fork tests run at "latest".** Irreproducible the next day.
- **A gas or benchmark number quoted from memory** instead of from `forge test --gas-report` against this contract on this compiler.
- **An unrun test reported as passed.** RULEBOOK/DELIVERY-STANDARDS.md §2.3, absolutely prohibited.