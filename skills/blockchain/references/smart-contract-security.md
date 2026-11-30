# Smart Contract Security

The cross-chain security floor for anything that moves value or authority. It specialises `RULEBOOK/SECURITY.md` for an environment with **no administrator, no rollback, and an adversary who reads your source code and can front-run it**. Solidity gets `solidity-engineering/references/security-patterns.md` for depth; Solana gets `solana.md` §3–§4. This document is the floor both must satisfy, and neither specialisation may weaken it.

> **A passing test is not evidence of safety.**

A test proves that the assertions you wrote are currently true of the happy paths you thought to write. It says nothing about the caller you did not simulate, the ordering you did not try, or the state you did not think to construct. Every item below has drained a real contract that had a green test suite. The discipline is: enumerate the adversary, then write the test that makes the adversary's transaction fail.

## The floor

Four rules, from `RULEBOOK/SECURITY.md`, restated for this environment:

1. **The program is the only boundary that matters** (§3.1). A UI that hides the button is a usability feature. A client that validates is a convenience. Anyone can call your program with a hand-built transaction, and they will.
2. **Validate every account, every operand, every time** (§4). Validate against what is *acceptable*, not against a list of known-bad values. A blocklist of "addresses we do not trust" misses the address you did not know about.
3. **Fail closed.** An error path that leaves a partial write, a stale authority, or an approved allowance is worse than the error that caused it.
4. **Defence in depth on value.** A check that is the only thing standing between an attacker and the funds is a check with no redundancy. Prefer the design that does not need the check.

## Access control and authority validation

Every state transition that moves value or authority must name, explicitly, who may perform it, and must verify that the *caller of this instruction* is that party.

The EVM resolves authority to `msg.sender`, evaluated by the callee per call — **never `tx.origin`**, which is the address that started the transaction and is one phishing hop away from your user. The full analysis is in `solidity-engineering/references/access-control.md`.

Solana has no `msg.sender`. Authority is expressed as account signers and context constraints, and a missing signer check is the Solana equivalent of an authorization bypass. Per `anchor.md`: `Signer<'info>` proves a signature exists; `has_one` proves the stored authority matches the account you were given; `mut` proves neither.

```rust
// Bad: reads the vault's authority, never requires the caller to BE it.
pub fn withdraw(ctx: Context<Withdraw>, amount: u64) -> Result<()> {
    let vault = &mut ctx.accounts.vault;
    vault.balance -= amount;      // any caller who knows the PDA drains it
    // ...
}

// Good: the check is a constraint, and the handler body can rely on it.
#[derive(Accounts)]
pub struct Withdraw<'info> {
    #[account(mut, seeds = [b"vault", authority.key().as_ref()], has_one = authority)]
    pub vault: Account<'info, Vault>,
    pub authority: Signer<'info>,      // this single line is the access control
}
```

Required behaviour, both chains: deny by default (a new instruction has no access until granted), check the object rather than the route, derive authority from on-chain state rather than from anything the caller supplies, and **test the negative path with an actual unauthorized call** (`RULEBOOK/SECURITY.md` §3.2, §16).

## Reentrancy

An external call hands control to code you did not write. That code may re-enter your contract or program before your state updates are visible to it, and it will.

### Checks-effects-interactions

Order every function: **checks** (validate inputs and authority), then **effects** (write all your state), then **interactions** (external calls). By the time control leaves, the state that decides whether the re-entry is permitted has already been written.

```solidity
// Bad: state updated after the external call, so the re-entry sees the old balance.
function withdraw() external {
    require(balances[msg.sender] > 0);
    (bool ok, ) = msg.sender.call{value: balances[msg.sender]}("");
    require(ok);
    balances[msg.sender] = 0;          // never reached on re-entry
}

// Good: effect first, then the interaction.
function withdraw() external {
    uint256 amount = balances[msg.sender];
    require(amount > 0);
    balances[msg.sender] = 0;          // effect
    (bool ok, ) = msg.sender.call{value: amount}("");
    require(ok, "transfer failed");    // interaction
}
```

### Plus a guard

Checks-effects-interactions is a discipline, not a mechanism. Add a reentrancy guard so that a future edit that breaks the ordering does not immediately become an exploit. On the EVM, `ReentrancyGuard` (`solidity-engineering/references/security-patterns.md`); on Solana, the ordering discipline inside your program plus the awareness that **a CPI can re-enter your own instruction**, and that an attacker-controlled program called back into yours can behave differently on the return.

One Solana-specific trap: if you CPI from your program into a token program *while your own state is still pre-update*, the re-entrant path observes stale state. Keep the state write before the CPI.

## Missing signer and owner validation

The two validation failures that account for the majority of real losses.

**Missing signer.** An instruction that reads an authority field but never requires a signature. `has_one = authority` with `authority: SystemAccount` is exactly this: the fields agree, and nobody proved they own them.

**Missing owner.** An account whose *layout* is compatible but whose *owner* is a different program. A caller passes an account owned by their own program that deserializes as `Vault`; Anchor's discriminator and the owner check are what stop it. On the EVM the equivalent is reading from an address you assume is your contract — check `code.length`, or use a typed interface plus an address assertion.

```rust
// Bad: no owner check, no signer check, no discriminator path.
pub Vault<'info> {
    #[account(mut)]
    pub vault: AccountInfo<'info>,      // whatever the caller passed
}

// Good: typed, owner-verified, discriminator-verified, authority-checked.
#[account(mut, seeds = [...], has_one = authority)]
pub vault: Account<'info, Vault>,
pub authority: Signer<'info>,
```

## Arithmetic overflow and underflow

Solidity 0.8+ reverts on overflow by default; `unchecked` blocks opt out and each one needs a stated, proven bound. **Solana has no default checked arithmetic** — `+` wraps silently, and a wrapped balance is a free drain. Use `checked_add`, `checked_sub`, `checked_mul` and map the `None` to a domain error.

```rust
// Solana: this is the whole defence, and it is yours to write.
let new_balance = vault.balance
    .checked_add(amount)
    .ok_or(VaultError::Overflow)?;
vault.balance = new_balance;
```

Also check the *semantic* bounds, not only the representational ones: zero amounts, quantities that exceed a supply cap, timestamps in the past, and values that are valid as `u64` but absurd as lamports. `RULEBOOK/SECURITY.md` §4 — a valid-format `-5` is still invalid if the domain requires positive.

## Oracle manipulation and price-oracle design

A spot price read from a DEX pool inside the same transaction that consumes it is an oracle an attacker can move. Flash loans make the move free and atomic.

Design rules that hold on both chains:

- **Never read a spot price in the same transaction you act on it.** Use a time-weighted or median price with an explicit observation window.
- **Check staleness.** A price that is N slots/blocks old is a different price. Fail closed when the oracle is stale.
- **Prefer a manipulation-resistant source**, and prefer several of them with a defined aggregation (median, trimmed mean) over one.
- **Bound the price.** A `min`/`max` sanity band that reverts on an absurd reading converts an exploit into a self-inflicted loss for the attacker.
- **Prefer "pull over push" for value delivery.** Let a user claim rather than pushing value to a list of addresses — a failing push must not block the transaction (`engineering-quality-review.md` row "Blockchain": *pull over push*).

## Flash-loan considerations

A flash loan is capital with no cost, valid for exactly one transaction. Every invariant that can be established with borrowed capital in one transaction is not an invariant.

Test for it: write a test that takes out the borrow, performs the manipulation, and then attempts the exploit. If the exploit succeeds, the design is wrong. The usual fixes are the oracle design above, a time-weighted average, or a requirement that a relationship have held for longer than one transaction.

## Arbitrary CPI and program substitution

When your instruction receives an account representing a *program*, verify its address against the known address. A caller-supplied program ID is arbitrary code execution with your program's signers.

```rust
// Bad: whatever program the caller supplied.
pub token_program: AccountInfo<'info>,

// Good: typed, address-checked.
#[account(address = token::ID)]
pub token_program: Program<'info, Token>,
```

The EVM analogue is `delegatecall` to an untrusted target, and a library whose implementation contract can be swapped. Pin addresses; verify on every upgrade (`solidity-engineering/references/anti-patterns.md` item 3).

## Signature replay and nonces

A signature is valid forever unless the message it signed says otherwise. Replay protection requires the signed payload to bind:

- **The chain** (chain ID on the EVM, the program ID and cluster on Solana) — a signature for testnet is not a signature for mainnet.
- **The contract or program** — a signature for contract A is not a signature for contract B.
- **A nonce or a deadline** — one-shot, or bounded in time.
- **The exact fields** — not a hash of "the parameters" that a caller can re-derive differently.

On the EVM, EIP-712 typed data with a domain separator is the standard mechanism; on Solana, include the program ID, a nonce account or a deadline, and the exact instruction arguments in the signed bytes. Verify a recovered signature **server-side** before it grants any authority — the client's possession of a signature proves nothing about who produced it.

## Front-running and commit-reveal

Every mempool transaction is public before it is included. Anything an attacker can profit from by being included first, they will.

- **Use bounded slippage** on any swap or fill — an unbounded output amount is an open invitation.
- **Commit-reveal** for any decision that must stay secret until after ordering: commit a hash of the choice, then reveal in a later block. Note that a committer can always choose not to reveal, so design the consequence.
- **Prefer designs where ordering does not create profit.** If being second is strictly better, front-running is not an attack, it is the protocol.

## Block timestamp misuse

`block.timestamp` is set by the block producer within a bounded drift, and it is manipulable by seconds to minutes. It is not a randomness source, and it is not a precise clock.

Use it for durations, deadlines, and rate windows with tolerances larger than the drift. Never use it to select a winner. Never build an invariant that requires sub-minute timestamp precision. On Solana, note that slots do not map to wall-clock time at a fixed rate, so a slot-based deadline and a timestamp-based deadline are different deadlines.

## Griefing via unbounded loops

Computation is metered and the attacker pays for their own transaction — which means **any cost that scales with attacker-controlled input is a cost the attacker forces onto your users**.

```solidity
// Bad: the array's length is set by whoever pushes to it, and the loop
// consumes the gas of every honest user.
function distribute() external {
    for (uint256 i = 0; i < recipients.length; i++) {
        payable(recipients[i]).transfer(amounts[i]);
    }
}

// Good: the caller iterates their own single claim; nobody can block another user.
function claim() external {
    uint256 amount = claims[msg.sender];
    require(amount > 0);
    claims[msg.sender] = 0;                 // effect
    payable(msg.sender).transfer(amount);   // interaction
}
```

The same rule applies to account iteration on Solana and to any loop whose trip count depends on user-controllable state. Bound it, paginate it, or invert it so the cost is borne by the party who benefits.

## Account-data aliasing and revival

On Solana, two accounts can be made to alias the same data if a seed scheme is ambiguous, and a closed account can be revived within the same transaction that closed it.

- **Make seed derivation unambiguous.** Every value that identifies the record appears in the seeds, and no user-controlled input reaches the seeds without validation.
- **Close safely.** Use the current documented closing pattern for your pinned Anchor version; do not invent one (`anchor.md`, "The revival rule"). A tombstone flag checked on every write catches the residual case.
- **Do not reuse a lamport-zeroed account's address** for a different type in the same transaction.

## Unsafe raw-pointer patterns

`UncheckedAccount` (Anchor), assembly with raw storage pointers, and any structure that aliases a memory region behind a type are the raw-pointer patterns of this domain. Each is a deliberate bypass of the check that would otherwise run.

Permit one only with a comment stating the invariant the compiler and the macro cannot see, and only where a typed alternative genuinely does not fit. If you cannot state the invariant, you do not have one. `RULEBOOK/CODE-QUALITY.md` §3 — a cast is a lie you are telling the compiler; each one must be justified.

## Upgradeability storage collisions

An upgradeable contract's storage is shared across implementations. A new implementation that declares a variable in a slot the old one used silently corrupts state — the classic proxy collision.

- Use a storage-layout-compatible pattern: append new fields, never insert them; declare them after the inherited ones (`solidity-engineering/references/storage-and-memory.md`, "The layout every upgradeable contract needs").
- Use a well-tested proxy pattern rather than a bespoke `delegatecall` shim.
- **Treat an upgrade mechanism as a permanent trust assumption, not a convenience.** An upgradeable contract's users are trusting a key. State who holds it, how it is held, and what bounds it. Reach for it only when a stated requirement genuinely cannot be met any other way.

## The pre-delivery security review

`RULEBOOK/SECURITY.md` §15 requires a review before delivery for anything touching authorization, a new public surface, sensitive data, uploads, a new integration, a new dependency, key handling, or anything an unauthenticated user can reach. **On-chain code is all of those at once**, so a program touching value is always review-required.

Walk this list, and answer every item for the surface you touched. Where an item does not apply, state why.

**Authority**
- [ ] Every state transition has a named authority and an on-chain check for it.
- [ ] No `tx.origin`; no `has_one` without a `Signer`; no `mut` treated as permission.
- [ ] Negative paths tested with actual unauthorized calls, asserting the specific error.

**Accounts and operands**
- [ ] Every account: owner checked, discriminator checked, PDA/seed checked, contents validated.
- [ ] No caller-supplied program ID, bump, or seed component reaching a signing decision.
- [ ] Arithmetic checked everywhere, including semantic bounds (zero, supply cap, deadline).

**Value movement**
- [ ] Reentrancy: checks-effects-interactions plus a guard, including CPI re-entry.
- [ ] Oracle: not a same-transaction spot price, staleness-checked, sanity-bounded.
- [ ] Flash-loan scenario written as a test and shown to fail.
- [ ] Slippage or commit-reveal where ordering creates profit.

**Mechanics**
- [ ] No unbounded loop over attacker-controlled length.
- [ ] No unsafe raw pointer without a stated invariant.
- [ ] Closing/revival follows the current documented pattern for the pinned version.
- [ ] Upgrade storage layout appends; the upgrade key's holder and constraints are documented.

**Delivery**
- [ ] Real test output, including the failing-exploit tests (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2).
- [ ] Deployed address, toolchain/compiler version, and verification recorded.
- [ ] What could not be verified, stated plainly.
- [ ] Static analysis run, with its limits stated — a clean Slither report is not an absence of bugs, it is the absence of the patterns it knows.

## Failure modes

- **A green suite as evidence of safety.** The adversary you did not simulate is the one that exploits you.
- **`mut` treated as a permission check.** It is a fee hint.
- **A spot price consumed in the same transaction.** Flash loans make the manipulation free and atomic.
- **`tx.origin` for authorization.** One phishing hop from your user's wallet.
- **An unbounded loop over a caller-controlled array.** The attacker pays their own gas and forces the cost onto your users.
- **A nonce-free signature.** Replayable forever, across chains, across contracts.
- **A caller-supplied program ID.** Arbitrary code execution with your signers.
- **A custom token, or a custom signature scheme.** Your code is now the audit surface.
- **An upgrade proxy reached for to avoid a design decision.** A permanent trust assumption taken for convenience.
- **Reporting "security review complete" without the unauthorized request and its response.** `RULEBOOK/SECURITY.md` §15, item 2 — verify with an actual call, not by reasoning that the check exists.