# On-Chain Architecture Diagrams

Diagrams for the shapes `solana.md`, `onchain-offchain-architecture.md`, and `transaction-design.md` describe in prose. Solana is not Ethereum with different syntax: its account model, its execution model, and its failure modes are different, and applying an EVM mental model produces programs that compile, deploy, and lose funds.

## 1. How to read these diagrams

**They are checkable claims.** Every diagram here asserts a validation that must appear in the program, or a boundary that must not be crossed. A check that exists only on the client is not a check: anyone can call your program with a hand-built transaction. Read each diagram against the instruction handlers and confirm every box is code that runs on-chain.

**The level of abstraction.** One program, its accounts, one client, one indexer. The diagrams show ownership, authority, atomicity, and the on-chain/off-chain boundary. They do not show validator consensus, leader scheduling, or fee markets — the runtime detail that does not change how you structure a program.

**What is deliberately omitted.** No framework macros, no IDL surface, no client SDK detail. Anchor is a tool, not a substitute for understanding what the runtime is doing with your accounts. No second chain: the EVM contrast in §7 exists to mark the *edge* of transfer, not to teach Solidity.

**Conventions.**

| Mark | Meaning |
|---|---|
| `( )` cylinder | A durable store; exactly one is authoritative |
| Solid arrow | A solicited call or a data path |
| Dashed arrow | A derived, asynchronous, or advisory path — never an authoritative one |
| Subgraph | A trust boundary: what the network enforces versus what your stack serves |
| `Note` / annotation | A rule the diagram encodes but cannot draw |

## 2. Account ownership and the validation chain

```mermaid
graph TB
    subgraph "Four ownership classes — do not confuse them"
        K["Keypair account<br/>held by someone, signs with a private key"]
        SY["System Program account<br/>owned by the System Program,<br/>assignable and transferable"]
        PO["Program-owned account<br/>owned by your program,<br/>its data layout is yours to define and validate"]
        PDA["PDA<br/>derived from seeds plus a program ID,<br/>no private key exists"]
    end
    V["The validation chain, run per instruction"] --> C1["Owner check<br/>the account is owned by the program you expect,<br/>not one with a compatible layout"]
    C1 --> C2["Signer check<br/>the authority for this operation signed this transaction"]
    C2 --> C3["PDA and seed check<br/>the account was derived from the seeds your logic requires"]
    C3 --> C4["Discriminator check<br/>the account's type matches what this instruction expects"]
    C4 --> C5["Data validation<br/>the contents satisfy the invariants, not just that they parse"]
    C5 --> OK["Proceed"]
```

**What this represents.** The four kinds of account a Solana program touches, and the checks that must run before any instruction reads or writes one.

**Significant elements.** The ownership classes differ in who can act: a keypair account is held by a person; a PDA is owned by the program's logic and no human can sign for it; a system account carries System semantics that a program-owned account does not. The five checks are not redundant with each other: an account can have the right owner and the wrong seeds, or the right seeds and unusable contents. Each check prevents a distinct attack.

**Why the chain is a chain.** A missing signer check is the Solana equivalent of an authorization bypass and the most common critical bug. A missing owner check reads an attacker's account with a forged but compatible layout. A client that validates and sends is not a validated program — the checks must be in the program because the program is what a stranger reaches.

**Variants.** Account closing has a revival hazard: a closed account whose lamports are zeroed and reassigned can be revived in the same transaction, so follow the current safe closing pattern rather than rolling your own. Rent-exemption thresholds and zeroing a balance have consequences beyond "it's empty."

## 3. Transaction composition and the CPI authority boundary

```mermaid
graph TB
    subgraph "Atomic by default"
        I1["Instruction 1: create the account"] --> I2["Instruction 2: fund it"]
        I2 --> I3["Instruction 3: settle"]
        I3 --> F["All three succeed, or the transaction fails"]
    end
    subgraph "Split only when forced, and then design the resume path"
        T1["Tx 1: Created to Funded"] --> T2["Tx 2: Funded to Settled"]
        T2 -->|"cannot be skipped, cannot be applied twice,<br/>and Settled to anything is rejected"| SM["A persisted state machine:<br/>the queryable resume path"]
    end
    subgraph "The CPI boundary"
        CPI["A cross-program invocation"] --> AUTH["Executes in the context of the<br/>calling program's derived signers"]
        AUTH --> KNOWN["Verify a caller-supplied program ID<br/>against the known address"]
        KNOWN --> ORDER["Effect before interaction:<br/>update your own state before the CPI"]
    end
```

**What this represents.** What one transaction guarantees, what must be split and how, and what changes when control leaves your program.

**Significant elements.** The default is atomic: one transaction, all instructions or none. Splitting is forced by limits, by authorities that cannot sign together, by steps naturally separated in time, by required human approval, or by an optional step that must not block the rest — and when you split, the intermediate state must be a real, queryable state with a defined transition, not a gap. The CPI panel is the part that gets mis-modelled: a CPI runs with the calling program's derived signers, so what the callee is authorised to do is not what the caller was authorised to do.

**Why the ordering rules are drawn next to the boundary.** Effects-before-interactions inside your program is the same reentrancy discipline that applies elsewhere, because a CPI can re-enter your instruction. Instruction ordering within a transaction is serial and the dependency direction is create-before-use — but accounts are locked per transaction, so two transactions touching the same account cannot interleave, which is a different guarantee from the EVM's.

**Variants.** A transaction is limited to a hard-capped serialised message size, so a versioned transaction with an address lookup table is the only way to fit a batch that touches many accounts — and a lookup-table address is a transport optimisation, still validated by the program on every use. Compute-unit budgets come from a simulation, never from a default.

## 4. PDA seed derivation and authority flow

```mermaid
graph LR
    S1["Seeds: the user's public key"] --> D["findProgramAddress(seeds, programId)"]
    S2["A bump seed, searched from 255 downward"] --> D
    D --> P["The PDA address<br/>off the ed25519 curve, so no private key exists"]
    P --> A["Only programId can sign for it,<br/>via a signed invocation with the seeds"]
    A --> V["Every instruction re-derives from its seeds<br/>and rejects an account derived from anything else"]
    V --> PERM["Per-instruction authority, not per-program:<br/>one instruction, one responsibility, one signer set"]
```

**What this represents.** Where a program-derived address comes from, and why the derivation is the index.

**Significant elements.** Seeds plus a program ID plus a bump seed produce an address that cannot have a corresponding private key — that is the point, because only the program can produce the signature. The derivation is your index into the account set, and it is only safe if the seeds are bounded, validated, and non-ambiguous. A seed derived from user input without validation is an account-collision or spoofing vulnerability: one user's account reached through another's seeds.

**Why the flow ends at "per-instruction authority."** A PDA is not a keypair account and not a system account, and confusing either is a semantic error, not a naming quibble. Signers and authorities are declared per instruction, not per program — a missing signer check is the authorization bypass. Never let a human be expected to sign for a PDA; if your model requires that, the model is wrong.

**Variants.** Where the same intent can be submitted more than once — a retry after a timeout, a consumer, a double tap — bind the intent to a stable key: a PDA derived from an idempotency key, a nonce account, or a record with a `processed` flag checked before the transfer. Never invent a nonce from a timestamp.

## 5. Submission, confirmation, and finality

```mermaid
sequenceDiagram
    participant C as Client
    participant W as Wallet
    participant R as RPC and validator
    participant P as Program

    C->>C: build, simulate, set the compute budget from the measurement
    C->>W: request a signature with a prompt the user can inspect
    W-->>C: signed bytes
    C->>R: sendTransaction
    R-->>C: a signature — accepted for processing, and nothing more
    Note over R,P: processed: this node has seen and executed it.<br/>Optimistic UI hints only.
    R-->>C: confirmed: a supermajority has voted on the block.<br/>Most user-facing flows.
    R-->>C: finalized: rooted, will not be rolled back.<br/>Settlement, or anything releasing value from your side.
    Note over C,R: never report success to a user before the<br/>commitment level your consequence requires
```

**What this represents.** The three guarantees a submission can carry, and which one each consequence demands.

**Significant elements.** The signature returned by `sendTransaction` means the transaction was accepted for processing — not that it landed, and not that it succeeded. The three commitment levels are different guarantees for different consequences, and the level is chosen per action, written into a constant with a comment, and used in the confirmation wait rather than left at whatever the client defaulted to.

**Why the distinction is drawn as a sequence.** A "payment received" message at `processed` is a lie the chain may retract. A "your deposit is credited" at `confirmed` is a promise you may have to break. The gap between submission and finality is also where the client must distinguish "did not submit" from "submitted and failed" — the first is a retry or a rebuild with a fresh blockhash, the second is on-chain state that may have partially changed and must be re-queried, not assumed unchanged.

**Variants.** Resubmitting the same signed bytes is safe and is often the right response to a dropped submission, because the network deduplicates on signature. Retrying is unsafe when the blockhash has expired, when the transaction reached a different cluster, when you rebuild with different parameters (that is a new intent, not a retry), or when the failure was on-chain and semantic — a reverted instruction will revert again.

**What the client owes the user before they sign, and after it fails.** Resolve every account to something human-readable: an unresolved base58 address in a signing prompt is a prompt the user cannot evaluate. Show the amounts, the fees, and the net effect, and present estimates as estimates — a transaction that fails still costs its fee. Warn on anything unusual: a first-time interaction with this program, an unlimited approval, a destination not in the user's history, a token your metadata does not recognise. Simulate before prompting, and never ask the user to sign something you know will fail.

**And after the failure.** Map the error to a consequence in plain language — "the vault is empty", "this collection is not open yet", "the destination account must be created first" — never "something went wrong". Correlate: the client sees a generic message and a correlation ID, and the log carries the signature, the simulated units, the commitment level requested, and the error.

## 6. The on-chain / off-chain split

```mermaid
graph LR
    subgraph "On-chain — the only place an invariant is enforced"
        P["Program"] --> S["On-chain state:<br/>ownership, balances, authority"]
    end
    C["Client and wallet"] -->|"a signed transaction"| R["RPC and validator"]
    R -->|"executes"| P
    P -->|"account data and logs"| R
    R -->|"authoritative answers and single-object reads"| C
    R -->|"websocket or polling of logs"| I["Indexer"]
    I --> DB[("Off-chain store:<br/>history, aggregates, search")]
    DB -->|"fast reads, eventually consistent"| C
    I -->|"webhook or queue"| APP["Off-chain services"]
    TEST["The test: if your entire off-chain stack were<br/>replaced by an adversary's, would this state<br/>still be correct?"] -.-> S
    PUB["Everything on-chain is public.<br/>Events are as public as storage."] -.-> S
    OPT["An optimistic update with no reconciliation"] -.->|"breaks"| C
```

**What this represents.** Which invariants the network agrees on, and which of the rest can be reconstructed on demand.

**Significant elements.** `S` is the only authoritative state. `R` serves authoritative answers and single-object reads directly; `DB` serves everything the UI shows as a list or an aggregate, and every edge from it is marked eventually consistent. The `TEST` annotation is the decision rule: put state on-chain only when a stranger must be able to agree on it without trusting you, and never because it is convenient to store.

**Why the split is where reliability lives.** A rule enforced only in the indexer does not hold — an attacker submits a transaction that satisfies the program and violates the rule, and there is no defence. Conversely, derived state stored on-chain is a second source of truth paid for by every validator, forever. The two failure annotations are the expensive ones teams get wrong: personal data and sensitive business aggregates do not go on-chain or into an event's arguments, and an optimistic update must have a reconciliation path.

**Variants.** The user sees three answers to the same question — the chain's, the indexer's, and the optimistically drawn one — and your job is to make the transition from the third to the first legible. Confirm at the commitment level the consequence requires before an optimistic update becomes a displayed fact. Never gate an action on an indexer's view alone.

## 7. The indexing pipeline, and why it is never authoritative

```mermaid
graph LR
    P["Program"] -->|"emits logs and events"| L["Transaction logs"]
    L --> I["Indexer<br/>decodes and projects"]
    I --> DB[("Materialised views")]
    DB --> Q["Query API"]
    Q --> UI["What the user sees"]
    RULE["The indexer is never the authority<br/>for a decision the chain enforces"] -.->|"it is a database with an<br/>ingestion pipeline, and both<br/>have bugs"| REC["Reconcile on a schedule:<br/>replay a block range, assert the rows match"]
    REC -->|"a non-zero drift is a production incident,<br/>not a backlog item"| ALERT["Page someone"]
    I -.->|"reorg, missed event, silently stale"| RISK["Its failure modes"]
    RISK -.->|"a rebuild path that is runnable on demand<br/>is the repair"| RB["Every entity rebuildable from the chain"]
```

**What this represents.** The path from program logs to a queryable view, and the verification that keeps the view honest.

**Significant elements.** Events are the indexer's input, and you cannot add a retroactive event to a live program — so emit everything you will need to reconstruct state, and emit only identifiers and quantities rather than a sensitive payload. The `REC` loop is the control: an independent read of the chain compared against the materialised view, with a failure that raises rather than logs. Assert invariants, not just counts — total supply in the indexer equals the mint's supply; every confirmed transaction in a range has exactly one corresponding row.

**Why the rule is stated as a prohibition.** A business decision served from a stale view — "already claimed" per the indexer while the chain says otherwise — is a decision the chain must be able to make. An indexer with no verified rebuild path is a database nobody can repair.

**Variants.** Test the reorg path by forcing a fork and asserting the indexer follows the canonical chain. Test the gap path by killing ingestion mid-block and asserting nothing was skipped or duplicated. Never let the UI's correctness depend on a complete RPC walk you have not verified is complete: pagination gaps, node retention windows, and advisory filters are all real.

## 8. Why the EVM model does not transfer

```mermaid
graph LR
    subgraph "Solana"
        SP["Program account<br/>holds the code"]
        ST["Token account<br/>separate data, owned by the Token Program"]
        SA["The user's wallet"]
        SA -->|"a transaction whose instruction is a CPI<br/>to the Token Program"| ST
        SP -.->|"owns the layout of"| ST
    end
    subgraph "EVM"
        EC["ERC-20 contract<br/>code and storage in one account"]
        EW["Externally owned account"]
        EW -->|"transfer(to, amount)<br/>mutates the contract's own storage"| EC
    end
    NOTE["Neither model transfers to the other.<br/>Research each target chain independently."] -.-> SP
    NOTE -.-> EC
```

**What this represents.** The structural difference that makes every Solana intuition from an EVM background wrong.

**Significant elements.** On Solana, code and data live in separate accounts, and data accounts are passed per instruction — so a token balance is its own account, owned by the Token Program, and moving a balance means a CPI to that program. On the EVM, a contract holds both its bytecode and its storage, and `transfer` mutates storage inside that one account. The consequence runs through everything: address derivation, the execution unit, and the failure granularity.

**Why the comparison matters.** Assuming EVM semantics on Solana produces programs that compile and lose funds. A "transfer" is not a primitive with an amount on Solana — it is an invocation with an authority, a set of accounts, and a validation obligation on the receiving program. A contract's storage model does not survive being reinterpreted as a set of separately-owned accounts.

**Variants.** The EVM equivalents differ in the details too: CREATE/CREATE2 versus PDA seeds, message calls versus instructions, and a reorg-can-invalidate-recent-blocks model versus commitment levels. Read `skills/solidity-engineering/` for the EVM side rather than mapping one onto the other.

## 10. Failure modes

- **Reading the account-ownership diagram as EVM.** It is Solana; the model does not transfer, and neither does the reverse.
- **Omitting a check from the five-check validation chain** because the diagram does not emphasise it. All five are required.
- **Believing a submitted transaction has executed.** The commitment levels on the sequence diagram are the point.
- **Trusting the indexer as authoritative.** The diagram marks eventual consistency for a reason.
- **Reading the CPI authority boundary as a formality.** It is where funds move.
- **Treating the EVM side-by-side as a translation guide** rather than a warning against one.

## 11. Related documents

| Document | Relationship |
|---|---|
| `skills/blockchain/references/solana.md` | §1 the design procedure, §2 the confusions, §3 the validation checks, §6 the EVM contrast |
| `skills/blockchain/references/onchain-offchain-architecture.md` | The on-chain/off-chain rule, event design, RPC versus indexer, reconciliation |
| `skills/blockchain/references/transaction-design.md` | Atomicity, limits, idempotency, commitment levels, the evidence obligation |
| `skills/blockchain/references/smart-contract-security.md` | The cross-chain security floor, including reentrancy and CPI hazards |
| `skills/solidity-engineering/references/` | The EVM counterpart — a different model, the same standard |
| `RULEBOOK/SECURITY.md` | The floor this skill specialises; §8 randomness and time |
| `RULEBOOK/COMMUNICATION.md` §5 | The rule that governs every diagram in this file |