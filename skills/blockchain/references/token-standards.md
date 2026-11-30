# Token Standards

Tokens are the commonest thing a blockchain application touches and the commonest thing it gets subtly wrong. The wrong decimals, an unchecked mint authority, an approval with no spend cap, or a metadata URL that 404s will all pass a happy-path test.

> **Do not write a custom token. Use the standard.**

A hand-rolled token is a reimplementation of audited semantics by someone who has not read the standard, deployed where the losses are largest. Use SPL Token or Token-2022 on Solana, and OpenZeppelin's `ERC20`/`ERC721`/`ERC1155` on the EVM. Write your own only when a stated requirement genuinely differs, and record the decision and its reason (`RULEBOOK/DECISION-MAKING.md` §5).

**References:** SPL Token https://spl.solana.com/token · OpenZeppelin https://docs.openzeppelin.com/contracts/ · ERC-20 https://eips.ethereum.org/EIPS/eip-20

## Fungible, non-fungible, semi-fungible

| | Fungible | Non-fungible | Semi-fungible |
|---|---|---|---|
| Divisibility | Arbitrary | One (a pilcrow) | One of a class, with a quantity |
| Example use | Currency, points, shares | A specific artwork, a specific seat | A ticket type, an in-game item stack |
| Solana | SPL Token / Token-2022 mint with supply > 1 | SPL Token mint with supply 1 and decimals 0 | Token-2022, or a collection of fungible mints |
| EVM | ERC-20 | ERC-721 | ERC-1155 |
| Identity | Balance is the whole state | Token ID is the identity | `(id, amount)` is the identity |

ERC-1155 blurs the line deliberately: one contract, one `balanceOf(account, id)`, batch operations in one call. It is the right choice for a collection of item *types* and the wrong choice for anything that needs per-token metadata chain-enforced — ERC-721 remains the standard that integrations expect for unique assets.

The decision rule: **choose the standard your integrators expect, not the one that is cheapest to deploy.** A wallet, a marketplace, or a bridge that understands ERC-721 but not your ERC-1155-with-flags will misrender, misreport, or silently mishandle your asset.

## SPL versus ERC-20/721/1155: the semantic differences

The names overlap and the semantics do not. This is the concrete form of "a chain's account model does not transfer" (`core.md`).

| | EVM (ERC-20) | Solana (SPL Token) |
|---|---|---|
| Where a balance lives | In the token contract's storage, keyed by holder | In a separate **token account**, keyed by `(owner, mint)` |
| Transfer | `transfer(to, amount)` on the contract | An instruction moving value between two token accounts |
| Balance of a new holder | Exists implicitly, reads `0` | **Does not exist** — the token account must be created first |
| Who holds the tokens | The holder's address | The token account's `owner` field, which the program enforces |
| Decimals | `decimals()` at deploy, conventionally 18 | `decimals()` on the **mint**, per mint, conventionally 6 or 9 |
| Multiple tokens | One contract per token | One mint per token; many mints share the Token Program |
| Batch | None on ERC-20 | Not in the base standard either; compose carefully |

The consequence that breaks applications: **on Solana, a holder who has never received this token has no account for it, and a transfer to a non-existent token account fails.** There is no implicit zero balance to debit. This is why the Associated Token Program exists and why "send to any address" is an EVM assumption that does not survive the crossing.

## Associated token accounts

An Associated Token Account (ATA) is the deterministic token account for an `(owner, mint)` pair, derived from a fixed seed scheme so any client can compute the address without a lookup.

```ts
import { getAssociatedTokenAddress, getAccount } from "@solana/spl-token";

// Deterministic — the same inputs always produce the same address, so the
// client can compute it, and the recipient never has to be online.
const ata = await getAssociatedTokenAddress(mint, owner.publicKey);

let account;
try {
  account = await getAccount(connection, ata);
} catch {
  // Not an error: the holder has never received this mint.
  // The transaction must create it (idempotently) before transferring.
}
```

Rules: create the ATA in the same transaction as the transfer that needs it; treat a missing ATA as an expected state rather than an error; and never assume a user's ATA for one mint is their ATA for another.

## Mint, freeze, and thaw authority

These are the fields that determine who can change the supply and who can stop a transfer. Every one of them is a permanent trust assumption you are handing to a key.

| Authority | What it can do | What you must decide |
|---|---|---|
| **Mint authority** | Create new supply, arbitrarily, forever | Who holds it, and whether it can be revoked. If it can mint without bound, your token is not a fixed-supply asset and must never be described as one. |
| **Freeze authority** | Freeze a token account, blocking transfers | Whether it exists at all. A freeze authority you never intend to use is still a key that can be compromised. |
| **Update authority** (metadata) | Change the metadata pointer and its contents | Who can change what users are shown about the token |
| **Close authority** (Token-2022) | Close a mint or an account | What that means for holders |

The defaults are hostile and the remedy is explicit:

- **Set the mint authority to `None` at launch** if the supply is meant to be fixed. Solana's Token Program supports clearing it; ERC-20's `_mint` capability is simply removed by not deploying a minter.
- **Clear the freeze authority** unless a stated compliance requirement needs it. A retained freeze authority is a key that can rug every holder.
- **Document who holds the retained authorities**, how they are held (multisig, timelock), and what bounds them. `solidity-engineering/references/access-control.md` on timelocks and multisig ownership.

An unrevoked authority on a "fixed supply" token is a false claim in your documentation. That is a delivery defect, not a technicality.

## Metadata and off-chain metadata risk

On-chain metadata is a few fields and a pointer. The name, the symbol, the image, and everything a user actually recognises about a token is almost always **off-chain**, fetched from a URI that a mutable authority controls.

That gives you three failure modes:

1. **The URI 404s.** The token displays as an unnamed blank. Do not render metadata as if it were on-chain state; degrade gracefully and cache.
2. **The URI changes.** A token can be renamed after the fact, and the *displayed* token is not the token that was purchased. Record what the metadata said at the moment of an action that matters.
3. **The URI lies.** A token whose metadata claims to be USDC is not USDC. **Verify the mint address, never the name or the symbol.** A wallet or UI that resolves a ticker to a mint by name is broken.

Practical requirements: verify the mint by address against an allowlist of tokens your application supports; fetch metadata from the mint's own authority-validated schema rather than a hardcoded CDN path where you can; and treat an unknown metadata URI as unknown, not as trusted.

## Decimals and precision

Decimals are a display convention that becomes an arithmetic hazard the moment you touch it in floating point.

- **Never use a float for a token amount.** Use the smallest unit as an integer (`u64`, `bigint`, `BigInt`, a decimal library) and format for display. `0.1 + 0.2 != 0.3` in binary floating point, and the difference is a real quantity of a real asset.
- **Decimals differ per asset** and the same "1" means different things: 1 SOL is `1_000_000_000` lamports (9), 1 USDC is `1_000_000` (6), and an ERC-20's 18 decimals means `1e18`. Hardcoding a scale is a bug waiting for the second token.
- **A mint with 0 decimals** exists (some NFTs, some fixed-unit assets) and `0 - 1` in it is not `0.999...`, it is an underflow.
- **Read decimals from the mint**, never from a client-side constant keyed on a symbol.

## Supply, rounding, and accumulation

Any operation that distributes, divides, or accumulates a token amount has a rounding direction that decides who eats the remainder.

```solidity
// Bad: dust accumulates in the contract, and a late claimant finds nothing.
function distribute(uint256 total) external {
    uint256 share = total / recipients.length;      // floor: dust stays behind
    for (uint256 i = 0; i < recipients.length; i++) payable(recipients[i]).transfer(share);
}
```

```rust
// Good: the remainder is directed, and a sum computation never exceeds the total.
let total: u64 = balances.iter().map(|b| b.amount).sum();
require!(total <= vault.balance, VaultError::OverAllocation);
let payout = amount
    .checked_mul(share)
    .and_then(|v| v.checked_div(total))
    .ok_or(VaultError::Overflow)?;   // truncation direction is defined and tested
```

Rules: define and test the rounding direction; ensure a sum of parts never exceeds the whole; use checked arithmetic and treat an overflow as a domain error (`smart-contract-security.md`); and assert the invariant in a test — after any sequence, the contract's actual token balance must equal the sum of what the contract says it owes.

## Approval and allowance hazards

The EVM's `approve(spender, amount)` / `transferFrom` model is a standing authorisation that another address can spend on your behalf. Two hazards are structural, not implementation bugs.

**Unlimited approvals.** `approve(spender, type(uint256).max)` is common, convenient, and a permanent, unbounded delegation to whatever code holds `spender`. Recommend and default to a capped, per-action approval; revoke on completion where the standard allows it.

**Approval front-running (the ERC-20 approve race).** `approve` overwrites the existing allowance. A spender watching the mempool can front-run an *increase* by spending the *old* allowance first, and a spender can front-run a *decrease* by spending the *current* allowance before the reduction lands. The consequence is that a user who changes an allowance can be charged more than they intended.

Mitigations: set to zero first and require the spender to observe it, use an `increaseAllowance`/`decreaseAllowance` pair rather than a raw overwrite, or use ERC-2612 `permit` (https://eips.ethereum.org/EIPS/eip-2612) for the same authorisation without a prior transaction. **Show the user what the approval actually grants** — a signing prompt that says "approve" without showing the spender and the amount is not a prompt the user can evaluate (`transaction-design.md`).

On Solana there is no standing allowance: a **delegate** can be approved on a token account, and it is a real, bounded delegation — check whether yours exists, who it is, and whether it can be revoked.

## Royalty enforcement reality

ERC-2981 (https://eips.ethereum.org/EIPS/eip-2981) publishes a royalty amount and a recipient. It is metadata. **Nothing stops a transfer from ignoring it**, and marketplaces honour it by choice, not by construction.

Do not build a business model that depends on an unenforced royalty. If the royalty must be collected, collect it at the point of sale, in code you control, and state plainly that an off-marketplace transfer bypasses it. On Solana, Token-2022's transfer-fee and transfer-hook extensions enforce something at the protocol level, but they are Token-2022-only, are not interoperable with wallets and markets that only understand the base SPL Token Program, and carry their own compatibility costs — treat that trade-off as a decision, not a default.

## Failure modes

- **A custom token implementation.** The audit surface is now your code, and the integration surface is your code too.
- **An unrevoked mint authority described as fixed supply.** A false claim in the documentation.
- **A retained freeze authority "just in case."** A key that can rug every holder.
- **A float holding a token amount.** The rounding is a real quantity of a real asset.
- **Assuming a balance exists for every holder.** On Solana, the token account must be created first.
- **Resolving a token by name or symbol.** Verify the mint address against an allowlist.
- **Rendering metadata as if it were on-chain.** It is an off-chain fetch from a mutable authority.
- **An unlimited ERC-20 approval** with no cap and no revocation path.
- **An `approve` overwrite in the presence of a front-runner.** Zero-then-set, or `permit`.
- **A royalty that "the marketplace enforces."** It enforces nothing you did not code.
- **A distribution whose parts can sum to more than the whole.** Rounding without a defined direction.