# Anchor — What It Does, and What It Hides

Anchor is a code-generation and validation layer over the Solana runtime. It removes real boilerplate: account deserialization, discriminator checks, discriminator-prefixed instruction encoding, PDA resolution, and CPI context plumbing. It does **not** remove the requirement that you understand the primitives. Read `solana.md` first — this document is about what the macros compile to, and the macros compile to checks you either wrote or did not.

**Reference:** https://www.anchor-lang.com/docs · https://www.anchor-lang.com/docs/anchor_in_depth

## The critical warning

> **Anchor's macros expand to checks. If you do not write the constraint, there is no check.**

This is the whole document in one sentence, and it is the most important sentence in it. A `#[derive(Accounts)]` struct is a list of assertions about the accounts the caller supplied. Each assertion is emitted because a corresponding attribute exists. There is no default that validates an account's type, owner, or authority — `UncheckedAccount` is deliberately unchecked, and even a typed `Account<'info, T>` only proves what it is declared to prove.

The corollary, and it is the same rule as `RULEBOOK/SECURITY.md` §3.1: **a client that builds and validates a transaction is not a validated program.** Anyone can construct a transaction by hand and call your instruction with the accounts they choose. The program is the only boundary that matters.

## The account-validation macro system

`#[derive(Accounts)]` generates a `try_accounts` function that runs before your handler. Each attribute is an independent assertion, and each one proves something specific and limited.

| Attribute | What it actually proves | What it does not prove |
|---|---|---|
| `Account<'info, T>` | The account deserializes as `T`, and its 8-byte type discriminator matches `T` | That `T` is the right account for *this* operation, or that the caller may use it |
| `Signer<'info>` | `is_signer` is true for this account | That this signer has any authority over anything |
| `mut` | The account is marked writable | Anything at all about permission — it is a fee and scheduling hint |
| `owner = <program>` | `account.owner == <program>` | That the account is the specific instance your logic needs |
| `seeds = [...], bump` | The account's address equals the PDA derived from those seeds | That the seeds are unique, bounded, or derived from validated input |
| `has_one = <field>` | `account.<field>.key() == <field>.key()` | That `<field>` is itself a signer, unless you also say `signer` |
| `address = <pubkey>` | `account.key() == <pubkey>` | Nothing further — a hardcoded address, useful and brittle |
| `constraint = <expr>` | The expression evaluates true, else the instruction fails with `Constraint...` | That the expression is the right invariant — this one is entirely yours |
| `init` + `payer` | Creates the account, funded by `payer`, with the discriminator of `T` | That `payer` agreed to be charged, unless `payer` is also a `Signer` |
| `init_if_needed` | As above, only if not already present | That a pre-existing account is safe to adopt — this attribute is a known hazard |
| `close = <target>` | Moves the lamports to `target`, zeroes the data, and writes the closed discriminator | That the account cannot be revived in the same transaction (see the revival rule below) |
| `realloc = <n>, realloc::payer = <p>, realloc::zero = <bool>` | Resizes the account and tops up rent from `p` | That the new size is sufficient for the data you are about to write |
| `Program<'info, T>` | The supplied program account's ID equals the program ID of `T` | Nothing about what that program will do when called |
| `executable` | `account.executable == true` | That it is the program you intend to call — pair it with `address` |
| `rent_exempt = skip` | Bypasses the rent-exemption assertion on `init` | That the account is safe to leave underfunded — it is a deliberate, dangerous override |

Two of these deserve a paragraph each, because they are the two that get used as if they were stronger than they are.

**`mut` is not permission.** It tells the runtime to mark the account writable so the transaction can be scheduled and charged correctly. It performs no authority check whatsoever. `#[account(mut)]` alone on a vault is the shape of the bug that drains it.

**`init_if_needed` is a hazard.** It lets a caller supply an account that already exists, and in the wrong seed scheme a first caller can pre-create an account that a later legitimate caller then adopts with contents chosen by the attacker. Prefer `init`, and derive your seeds so that only the intended party can reach the address. If you must use it, pair it with a constraint that rejects any pre-existing state.

## PDAs in Anchor

A PDA is an address derived from seeds and a program ID, deliberately chosen to fall off the ed25519 curve so that **no private key can sign for it**. Only the program that owns the derivation can produce a signature for it, and it does so through `CpiContext::new_with_signer` with the seed bytes.

```rust
// The canonical PDA pattern: seeds bound to a validated authority, bump from Anchor.
#[derive(Accounts)]
#[instruction(proposal_id: u64)]
pub struct CreateProposal<'info> {
    #[account(
        init,
        payer = author,
        space = 8 + Proposal::INIT_SPACE,
        seeds = [b"proposal", author.key().as_ref(), &proposal_id.to_le_bytes()],
        bump,
    )]
    pub proposal: Account<'info, Proposal>,
    #[account(mut)]
    pub author: Signer<'info>,
    pub system_program: Program<'info, System>,
}
```

Two rules about seeds, both non-negotiable:

1. **Seeds are your index.** Include every value that determines which record this is, and nothing that a caller controls without validation. A seed derived from raw user input is a collision and a spoofing primitive: if the derivation is ambiguous, one user's account is reachable through another user's seeds.
2. **Let Anchor compute and store the bump, or validate it yourself.** Passing an attacker-supplied `bump` into seeds that your logic treats as canonical lets the caller search for an alternate derivation that satisfies the constraint. `seeds = [...], bump` has Anchor resolve it from the address; `seeds = [...], bump = user_bump` trusts the caller — use that form only when the address is separately pinned.

`find_program_address` returns the *canonical* bump — the highest one whose derivation falls off the curve, because it searches from 255 downward. It is slow on-chain; store the canonical bump inside the account at `init` and read it back.

## `#[account]` and the discriminator

`#[account]` on a state struct marks it as an Anchor account type. On `init`, Anchor writes an 8-byte discriminator derived from the type name before the serialized data, and every later access through `Account<'info, T>` verifies those bytes. That is what stops a caller from passing a `Member` where a `Vault` is expected.

```rust
#[account]
#[derive(InitSpace)]            // Anchor computes the layout size for you
pub struct Proposal {
    pub author: Pubkey,          // 32
    pub proposal_id: u64,        // 8
    pub amount: u64,             // 8
    pub state: ProposalState,    // enum, 1 + padding per InitSpace
}
```

Two consequences:

- **The discriminator is derived from the name.** Renaming the struct changes the discriminator and invalidates every existing account on-chain. Treat the type name as part of your deployed interface.
- **`InitSpace` computes `space`; a hand-written number that is too small is a silent corruption.** Every field you add later needs a matching `realloc`, or the write fails — which is correct behaviour and a common source of confusion.

## Instruction data and `#[program]`

```rust
declare_id!("Fg6PaFpoGXkYsidMpWTK6WbBeX7o1nB2j9s3Q4r5T6u"); // the program's own address

#[program]
pub mod my_program {
    use super::*;

    pub fn create_proposal(ctx: Context<CreateProposal>, proposal_id: u64, amount: u64) -> Result<()> {
        let proposal = &mut ctx.accounts.proposal;
        proposal.author = ctx.accounts.author.key();
        proposal.proposal_id = proposal_id;
        proposal.amount = amount;
        proposal.state = ProposalState::Draft;
        Ok(())
    }
}
```

The discriminant of the instruction is derived from the handler name, the arguments are Borsh-serialized after it, and the handler body runs **only after every constraint in the context has been verified**. That ordering is the single most valuable thing Anchor gives you: the body can assume the accounts satisfy the constraints you declared, and cannot assume anything you did not.

Each handler is one instruction with one responsibility and its own explicit authority analysis (`solana.md` §1 item 7). Do not write a handler that "does setup and execution" — split it, because the authority requirements differ.

## Error codes

```rust
#[error_code]
pub enum MyError {
    #[msg("Proposal is not in a state that permits this action")]
    InvalidState,
    #[msg("Proposed amount exceeds the authorised ceiling")]
    AmountTooLarge,
}
```

The variant index becomes the error code, the `#[msg]` string is what a client sees. Prefer a specific variant per invariant over a generic `Unauthorized` — a distinct code is how you distinguish "the caller was wrong" from "the state was wrong" in the client's error handling, and how a test asserts which invariant fired. Error codes are part of the deployed interface; never renumber existing variants.

## CPI in Anchor

A cross-program invocation executes **in the context of the calling program's derived signers**. If your program signs for a PDA and calls the Token Program, the Token Program sees the PDA as the authority — not the user who submitted the transaction.

```rust
let seeds: &[&[u8]] = &[b"vault", vault.authority.as_ref(), &[vault.bump]];
let signer_seeds = &[&seeds[..]];   // CpiContext::new_with_signer wants &[&[&[u8]]]

token::transfer(
    CpiContext::new_with_signer(
        ctx.accounts.token_program.to_account_info(),
        token::Transfer {
            from: ctx.accounts.vault_ata.to_account_info(),
            to: ctx.accounts.recipient_ata.to_account_info(),
            authority: ctx.accounts.vault.to_account_info(),
        },
        signer_seeds,
    ),
    amount,
)?;
```

Before writing any CPI, answer `solana.md` §1 item 9: which program is called, under what authority, with which accounts. The failure modes are (a) passing a program account the caller chose — pair `Program<'info, Token>` or `address = ...` with it; (b) signing for a PDA whose seeds a caller influenced, so you sign for someone else's vault; and (c) a CPI re-entering your own instruction, so keep checks-effects-interactions ordering *inside* your program too.

## The IDL and client generation

`anchor build` emits the IDL — a JSON description of every instruction, account, and error — plus generated TypeScript types. The client calls instructions by name through the program object rather than constructing instruction data by hand, and the IDL gives it the account layouts to decode returns and fetch state.

That is a real improvement and a real trap: **the generated client will happily let you call an instruction with accounts your constraints will reject**, because the client does not know the constraints — the constraints live in the program. A TypeScript error is a schema check, not an authority check. The program is still the only boundary that matters.

## The annotated example

The contract below is a vault with a withdraw. Read each constraint and the sentence beneath it; the sentence is what the constraint prevents.

```rust
use anchor_lang::prelude::*;

declare_id!("Fg6PaFpoGXkYsidMpWTK6WbBeX7o1nB2j9s3Q4r5T6u");

#[program]
pub mod vault_program {
    use super::*;

    /// Creates a vault PDA and the program-controlled token account it owns.
    pub fn initialise(ctx: Context<Initialise>, bump: u8) -> Result<()> {
        ctx.accounts.vault.bump = bump;                    // stored, not re-derived
        ctx.accounts.vault.authority = ctx.accounts.author.key();
        Ok(())
    }

    /// Deposits into the caller's own vault.
    pub fn deposit(ctx: Context<Deposit>, amount: u64) -> Result<()> {
        require!(amount > 0, VaultError::ZeroAmount);      // checked by the handler
        token::transfer(
            CpiContext::new(
                ctx.accounts.token_program.to_account_info(),
                token::Transfer {
                    from: ctx.accounts.depositor_ata.to_account_info(),
                    to: ctx.accounts.vault_ata.to_account_info(),
                    authority: ctx.accounts.depositor.to_account_info(),
                },
            ),
            amount,
        )
    }

    /// Withdraws from the caller's own vault. The interesting one.
    pub fn withdraw(ctx: Context<Withdraw>, amount: u64) -> Result<()> {
        let vault = &mut ctx.accounts.vault;
        require!(vault.authority == ctx.accounts.author.key(), VaultError::NotAuthority);
        require!(amount > 0 && amount <= vault.balance, VaultError::BadAmount);

        vault.balance = vault.balance.checked_sub(amount).ok_or(VaultError::BadAmount)?;

        let seeds: &[&[u8]] = &[b"vault", vault.authority.as_ref(), &[vault.bump]];
        token::transfer(
            CpiContext::new_with_signer(
                ctx.accounts.token_program.to_account_info(),
                token::Transfer {
                    from: ctx.accounts.vault_ata.to_account_info(),
                    to: ctx.accounts.recipient_ata.to_account_info(),
                    authority: ctx.accounts.vault.to_account_info(),
                },
                &[seeds],
            ),
            amount,
        )?;
        Ok(())
    }
}

#[derive(Accounts)]
pub struct Initialise<'info> {
    #[account(
        init,                                   // creates it, writes the discriminator
        payer = authority,                       // who pays the rent
        space = 8 + Vault::INIT_SPACE,           // discriminator + data
        seeds = [b"vault", authority.key().as_ref()],  // one vault per authority
        bump,                                    // Anchor resolves and stores it
    )]
    pub vault: Account<'info, Vault>,
    #[account(mut)]                             // pays rent — and is NOT the authority
    pub authority: Signer<'info>,               // ...because this line makes it the authority
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Deposit<'info> {
    #[account(
        seeds = [b"vault", authority.key().as_ref()],  // pins WHOSE vault this is
        bump = vault.bump,                              // canonical bump, stored at init
        has_one = authority,                            // vault.authority == authority.key()
    )]
    pub vault: Account<'info, Vault>,
    #[account(
        mut,
        constraint = depositor_ata.owner == depositor.key(),   // not someone else's ATA
        constraint = depositor_ata.mint == vault.mint,         // the vault's own mint
    )]
    pub depositor_ata: Account<'info, TokenAccount>,
    #[account(mut, constraint = vault_ata.owner == vault.key())]
    pub vault_ata: Account<'info, TokenAccount>,
    #[account(mut)]
    pub depositor: Signer<'info>,               // the human paying, must sign
    pub authority: SystemAccount<'info>,        // the vault's named owner; not a signer here
    pub token_program: Program<'info, Token>,
}

#[derive(Accounts)]
pub struct Withdraw<'info> {
    #[account(
        mut,                                    // writable so the balance can change
        seeds = [b"vault", authority.key().as_ref()],
        bump = vault.bump,
        has_one = authority,
    )]
    pub vault: Account<'info, Vault>,
    /// The token account the vault signs for. Program-owned, not user-owned.
    #[account(
        mut,
        constraint = vault_ata.owner == vault.key(),      // the PDA owns it, not the caller
        constraint = vault_ata.mint == vault.mint,        // cannot swap the mint out
    )]
    pub vault_ata: Account<'info, TokenAccount>,
    #[account(
        mut,
        constraint = recipient_ata.owner == recipient.key(),  // destination belongs to `recipient`
        constraint = recipient_ata.mint == vault.mint,
    )]
    pub recipient_ata: Account<'info, TokenAccount>,
    pub authority: Signer<'info>,               // THE check that protects the funds
    /// Anyone may receive. An unsigned SystemAccount — the authority check above
    /// is what bounds this, not this field.
    pub recipient: SystemAccount<'info>,
    pub token_program: Program<'info, Token>,
}

#[account]
#[derive(InitSpace)]
pub struct Vault {
    pub authority: Pubkey,
    pub mint: Pubkey,
    pub bump: u8,
    pub balance: u64,
}

#[error_code]
pub enum VaultError {
    #[msg("Caller is not the authority for this vault")]
    NotAuthority,
    #[msg("Amount must be greater than zero and no more than the balance")]
    BadAmount,
    #[msg("Amount must be greater than zero")]
    ZeroAmount,
}
```

What each constraint prevents, in the order it appears above:

| Constraint | Prevents |
|---|---|
| `init` + `payer = authority` | An uninitialised account being passed as `vault`, and lamports moving without `authority`'s signature |
| `seeds = [b"vault", authority...]` | One user reaching another user's vault by supplying an arbitrary address |
| `bump` on `init` | The caller supplying a non-canonical derivation that also satisfies the seed check |
| `bump = vault.bump` on `withdraw` | A caller searching seed space for an alternate valid address |
| `has_one = authority` | The vault's stored owner being someone other than the account the caller supplied as authority |
| `Signer<'info>` on `authority` | **The single check that protects the funds.** Without it, any caller who knows the vault address drains it |
| `constraint = depositor_ata.owner == depositor.key()` | The caller funding a withdrawal from a third party's token account |
| `constraint = vault_ata.owner == vault.key()` | Substituting an attacker-owned token account in the vault's position — the classic "which account is the vault" bug |
| `constraint = ...mint == vault.mint` | Depositing or withdrawing a worthless token against the vault's balance |
| `Program<'info, Token>` | A caller-supplied program that mimics SPL Token's layout |
| `checked_sub` | Underflow wrapping the balance to a huge number (Solana has no default checked arithmetic) |
| `require!` in the handler | A deposit or withdraw of zero succeeding and burning the user's fee for nothing |

Note what is **absent** and must be handled deliberately: a `close` path, a reentrancy consideration if a future instruction CPIs back into this program, and any handling of account revival in the same transaction.

## The revival rule

An account closed with `close = <target>` has its lamports moved and its data zeroed. **The zeroed account can be revived within the same transaction** — a later instruction can re-fill its lamports and the data may still be readable depending on ordering. Follow the current safe closing pattern from the Anchor documentation rather than inventing one, and gate every revival-sensitive write on a state field that the closing instruction sets to a tombstone value. This is version-dependent; check the docs for the version in your `Cargo.toml`.

## TypeScript tests and asserting invariants

Anchor's test harness runs the program in a local validator and drives it through the generated client.

```ts
import * as anchor from "@coral-xyz/anchor";
import { Program } from "@coral-xyz/anchor";
import { expect } from "chai";
import { getAssociatedTokenAddress } from "@solana/spl-token";

describe("vault_program", () => {
  const provider = anchor.AnchorProvider.env();
  anchor.setProvider(provider);
  const program = anchor.workspace.VaultProgram as Program<VaultProgram>;

  const [vaultPda] = anchor.web3.PublicKey.findProgramAddressSync(
    [Buffer.from("vault"), authority.publicKey.toBuffer()],
    program.programId,
  );

  it("rejects a withdrawal from a caller who is not the authority", async () => {
    try {
      await program.methods
        .withdraw(new anchor.BN(1_000))
        .accounts({ vault: vaultPda, authority: attacker.publicKey })
        .signers([attacker])
        .rpc();
      expect.fail("withdraw from a non-authority must be rejected");
    } catch (err) {
      // Assert the SPECIFIC invariant, not merely that something threw.
      expect(err.toString()).to.include("NotAuthority");
    }
  });

  it("keeps total balance equal to the token account after deposit and withdraw", async () => {
    await program.methods.deposit(new anchor.BN(500)).accounts({ /* ... */ }).rpc();
    const vault = await program.account.vault.fetch(vaultPda);
    const ata = await getAccount(provider.connection, vaultAta);
    expect(vault.balance.toNumber()).to.equal(Number(ata.amount));
  });
});
```

Rules for the test suite:

- **Assert on the error code, not on `throw`.** A test that only checks that the call failed cannot distinguish "the authority check worked" from "the account was missing." Use `.rpc()` and match the message, or use preflight simulation and inspect the program log.
- **Test every negative path from `solana.md` §7**: the unauthorized caller, the wrong owner, the wrong PDA, the wrong bump, the wrong mint, an expired blockhash, and an instruction that must fail but currently succeeds.
- **Assert invariants, not just returns.** After a sequence of operations, the on-chain state must satisfy the property that matters: the stored balance equals the token balance, the sum of memberships equals the count, the authority never changed without a signature.
- **Never mark a failing test skipped.** Fix it, or raise it (`RULEBOOK/CORE.md` §6, `skills/testing/references/unit-testing.md`).

## Failure modes

- **Writing `#[account(mut)]` and believing it grants permission.** It is a scheduler hint. It checks nothing.
- **Using `init_if_needed` with caller-influenced seeds.** The attacker pre-creates the account and the legitimate caller adopts it.
- **Trusting a caller-supplied `bump`.** Seed-space search finds an address the constraint does not expect.
- **Assuming a typed `Account<'info, T>` means "the right account."** It means "the type discriminator matched." Say `has_one`, `address`, or `seeds` for the rest.
- **Renaming an `#[account]` struct after deployment.** The discriminator changes and every existing account becomes unreadable.
- **Passing a program account from the caller.** Program substitution; pin the program ID.
- **Signing for a PDA with caller-influenced seeds.** You are now signing for someone else's account.
- **Testing through the generated client only.** The client enforces a schema; the program enforces the constraints. Test both, and remember that the program is the one under attack.
- **Adding a field to a state struct without a `realloc` on the existing accounts.** The write fails, or worse, it does not and the layout is corrupt.
- **Inventing a closing/revival pattern.** Use the current documented one for the pinned version; the failure is subtle and same-transaction.