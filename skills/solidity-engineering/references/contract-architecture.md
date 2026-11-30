# Contract Architecture

How a system decomposes into contracts, and the trade-offs each decomposition choice locks in. The governing principle is the same one that governs everything else in this repository: **every structure must earn its keep.** A proxy is a permanent trust assumption, a service boundary is a deployment dependency, and a base class is a concept every future reader must learn.

## Decompose by failure boundary, not by noun

Split contracts where an independent failure mode, an independent trust assumption, or an independent deployment lifecycle exists. Do not split by "there is a Lot of code" and do not split by entity name.

| Boundary | Split when | Kept together when |
|---|---|---|
| Value custody | A contract holds or moves other people's funds and needs minimal attack surface | The logic is stateless bookkeeping |
| Trust level | One module is fully trusted, another is permissionlessly callable | The whole system is either trusted or fully permissionless |
| Deployment / upgrade cadence | One part changes weekly, another must never change | Nothing has a distinct cadence yet |
| Failure blast radius | A bug in one part must not be able to corrupt the other | The blast radius is identical |
| Code size limit | The contract exceeds the chain's contract size limit (version-dependent; verify) | Deployment is a single, reviewed act |

The classic and correct shape is a **small immutable custody contract plus a larger, replaceable logic contract** — not the reverse. The cheapest thing to get right and keep right is the thing holding the money.

## Interface-first design

```solidity
// IPool.sol
interface IPool {
    event Deposit(address indexed who, uint256 amount);
    event Withdrawal(address indexed who, uint256 amount);

    function deposit(uint256 amount) external;
    function withdraw(uint256 amount) external;
    function balanceOf(address who) external view returns (uint256);
}
```

Declare the contract boundary as an interface before the implementation. It forces you to state the authorisation surface and the event surface, and it makes the consuming contract's assumptions reviewable. This is the EVM equivalent of a typed API contract and it is where "what can the callee do to me" is decided.

## Immutable vs upgradeable

| | Immutable | Upgradeable |
|---|---|---|
| Bytecode | Fixed forever | Replaceable via proxy |
| Trust assumption | None beyond the deployed code | The proxy admin must never be compromised |
| Attack surface | Minimal | Proxy machinery, storage collision, `delegatecall` |
| Verifiability | Verify once, eternal | Every upgrade re-requires review |
| Cost at deploy | Lower | Higher |
| Appropriate for | Custody, finalised token contracts, libraries | Long-lived protocols with a defined governance |
| Deployment class | Level 2–3 | **Level 3, always** (RULEBOOK/CORE.md §4.2) |

**The default is immutable.** An upgrade path is not a convenience; it is a permanent statement that someone can change your contract's behaviour. If the answer to "must this change after deployment?" is not a documented yes, build it immutable.

When upgradeability is required, minimise what is upgradeable: upgrade the *configuration* and the *external integrations*, and keep the value-custody logic immutable. Upgrade the smallest contract that carries the risk.

## Proxy patterns and their hazards

A proxy holds the state and `delegatecall`s a logic contract, so the logic executes in the **proxy's** storage context. `delegatecall` executes the target's code with the caller's storage, `msg.sender`, and `msg.value` — the target's own storage is never touched.

| Pattern | Mechanism | Hazard |
|---|---|---|
| Transparent proxy | Admin calls go to the proxy, everyone else to the logic | Admin address becomes a single point of total control; function selector clash machinery |
| UUPS | Upgrade function lives in the **logic** contract | A logic contract without the upgrade function bricks the proxy permanently |
| Minimal proxy (EIP-1167 clone) | Fixed immutable bytecode `delegatecall`s a set implementation | No upgrade path at all; storage layout must match the implementation exactly |
| Diamond / multi-facet | A dispatcher routes selectors to facets | Selector collisions, complex storage sharing, high audit cost |
| Beacon | Proxy delegates to a beacon that points at the logic | One beacon compromise upgrades every dependent proxy |

Hazards common to all:

1. **Storage collisions.** The proxy's variables and the logic contract's variables must not overlap, and layout must be append-only. See `references/storage-and-memory.md`.
2. **Uninitialised implementations.** A logic contract left uninitialised lets anyone call its `selfdestruct`-style destroy function or seize it.
3. **`delegatecall` to an untrusted address.** Equivalent to handing an attacker your contract. Never `delegatecall` an address you do not control and audit.
4. **Admin key loss.** Permanent brick. This is why multisig plus timelock is the standard, not an option.
5. **`selfdestruct` in a logic contract.** Destroys the logic contract; behaviour after that depends on the chain's rules and on whether the proxy falls back. Never use `selfdestruct` in a deployed contract for this reason, and treat any `selfdestruct` in an inherited library as a finding.

```solidity
// A minimal, honest proxy shape. Prefer OpenZeppelin's audited versions.
contract Proxy {
    address public implementation;      // slot chosen to avoid collision with the logic's layout

    constructor(address impl) { implementation = impl; }

    fallback() external payable {
        address impl = implementation;
        assembly {
            calldatacopy(0, 0, calldatasize())
            let result := delegatecall(gas(), impl, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            switch result
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }
}
```

Hand-rolled assembly proxies are a last resort. Use OpenZeppelin's `ERC1967Proxy`, `TransparentUpgradeableProxy`, or `UUPSUpgradeable` unless there is a stated reason not to.

## `delegatecall` beyond proxies

`delegatecall`'s contract is: run the target's code, in **my** context. It is how libraries work, how proxies work, and how a "shared implementation" pattern keeps identical bytecode while giving each instance its own state.

**Every `delegatecall` needs a written answer to: what can the target do to this contract's storage?** If the answer is anything other than "nothing, because the target is immutable, audited, and fixed", do not make the call. Untrusted `delegatecall` is arbitrary code execution with your storage and your `msg.sender`.

## Library vs contract vs internal function

| Use | When |
|---|---|
| `internal` library function | Behaviour shared within one deployment; inlined into the calling bytecode, no extra call. The default for shared pure helpers. |
| `public`/`external` library | Behaviour deployed once and `delegatecall`ed by many contracts. Saves bytecode, costs a call, and creates a dependency on the library's address. |
| Internal function in a base contract | Behaviour shared across an inheritance tree; simplest and cheapest. |
| Separate contract | An independent deployment with an independent trust boundary and address. |

```solidity
// The default: an internal library function. Inlined into the caller's bytecode,
// no additional call, no deployment, no address dependency.
library VaultMath {
    error FeeExceedsCap(uint256 fee, uint256 cap);

    function applyFee(uint256 amount, uint256 feeBp, uint256 feeCapBp)
        internal
        pure
        returns (uint256)
    {
        if (feeBp > feeCapBp) revert FeeExceedsCap(feeBp, feeCapBp);
        return amount - (amount * feeBp) / 10_000;
    }
}

// The case that earns a deployed library: identical bytecode used by many
// independently deployed instances, where the contract size limit binds.
library DiamondCut {
    function diamondCut(IDiamondCut.FacetCut[] calldata cuts, address target)
        external
    {
        /* ... */
    }
}
```

Do not create a library to namespace a handful of helpers — a base contract or `internal` library functions do that with less machinery. A library earns its keep when the deployed instance is shared and the bytecode saving is real.

## Minimal on-chain state

Every storage slot costs on read, on write, and forever. Ask of each field: **does the chain need to know this?**

| Store on-chain | Store off-chain / emit as an event |
|---|---|
| Balances and ownership (needed for the next transaction's checks) | Descriptions, names, images, metadata |
| Current configuration that the contract enforces | Historical logs and audit trails |
| Mappings the contract must read in a later transaction | Aggregate statistics |
| | Anything a human or an indexer reads and a contract never checks |

"Events as the off-chain data source" is not a slogan: an event costs a fraction of an `SSTORE`, is indexed by every block explorer, and is the standard way that UIs and backends read contract history. Emitting events instead of writing storage is frequently the single highest-value gas improvement available (see `references/gas-optimization.md`), and it is also a security improvement, because a smaller state surface is a smaller attack surface.

## Factories and `CREATE`/`CREATE2`

| Opcode | Address derives from | Use |
|---|---|---|
| `CREATE` | Deployer address + nonce | Standard deployment; address known only after the transaction |
| `CREATE2` | Deployer + salt + init code hash | **Counterfactual** addresses; deterministic, known before deployment |

`CREATE2` enables: factory-deployed instances whose addresses can be committed to in advance, channel-like patterns, cheap clones with per-instance storage, and deployment at an address a user has already funded. Its costs: the init code must be deterministic, and a self-destruct-and-recreate cycle (where permitted by the chain's rules — version-dependent) can change what an address holds. Verify the current rules before depending on either.

Factories should deploy with an initialiser call **in the same transaction** as the creation. An uninitialised instance is an unowned, attacker-settable instance — see `references/access-control.md` on initialiser front-running.

```solidity
// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Deploys vaults whose addresses are known before the deployment transaction.
contract VaultFactory {
    event VaultCreated(address indexed vault, address indexed owner, address asset);

    address public immutable logic;

    constructor(address logic_) {
        logic = logic_;
    }

    /// @dev CREATE2 makes the address a pure function of (this, salt, owner), so a
    ///      client can commit to it, fund it, and only then deploy.
    function createVault(address asset, address owner, bytes32 salt)
        external
        returns (address vault)
    {
        bytes32 s = keccak256(abi.encode(asset, owner, salt));
        vault = address(uint160(uint256(keccak256(abi.encodePacked(
            hex"ff", address(this), s, keccak256(initCode())
        )))));

        // Deploy and initialise atomically — never leave an unowned instance behind.
        new Vault{salt: s}(logic, asset, owner);
        emit VaultCreated(vault, owner, asset);
    }

    function initCode() public pure returns (bytes memory) {
        return type(Vault).creationCode;
    }
}

contract Vault {
    address public logic;
    address public owner;
    address public asset;

    modifier initialised() {
        require(owner != address(0), "uninitialised");
        _;
    }

    constructor(address logic_, address asset_, address owner_) {
        logic = logic_;            // constructor args land in the proxy's storage
        asset = asset_;
        owner = owner_;            // set here, atomically with creation
    }

    fallback() external payable {
        address l = logic;
        assembly {
            calldatacopy(0, 0, calldatasize())
            let result := delegatecall(gas(), l, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            switch result
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }
}
```

Three properties this buys. The address is counterfactual — known before deployment, so a user can be told where their vault will be. The instance is initialised in the same transaction that creates it, so there is no window in which anyone can claim it. And the logic address is a constructor argument stored in the instance's own slot, which is why the storage layout of `Vault` must be append-only forever (see `references/storage-and-memory.md`).

## Worked example: a custody system, decomposed

The requirement: users deposit one asset, the protocol charges a configurable fee, and withdrawals pay out to whoever asks. Below is the decomposition the table above produces, and the reasoning for each boundary.

```solidity
// Custody — immutable, minimal state, the smallest attack surface that holds money.
// Upgradeable? No. It is the contract that must never change (Level 3 otherwise).
contract Custody {
    mapping(address account => uint256 shares) public shares;
    uint256 public totalShares;

    event Deposited(address indexed who, uint256 amount, uint256 shares);
    event Withdrawn(address indexed who, uint256 amount, uint256 shares);

    // One configuration value, set by governance, immutable thereafter per contract.
    // Everything else it needs arrives as an argument or is derived.
    address public immutable accounting;

    constructor(address accounting_) {
        accounting = accounting_;
    }

    function deposit(uint256 amount) external returns (uint256 minted) {
        minted = IAccounting(accounting).sharesForDeposit(totalShares, amount);
        totalShares += minted;
        shares[msg.sender] += minted;
        emit Deposited(msg.sender, amount, minted);
    }
}

// Fee policy — replaceable, holds no funds, can be upgraded or replaced outright.
// This is the part where the rules are wrong on day one and right on day ninety.
contract FeePolicy {
    uint256 public feeBp;
    uint256 public constant FEE_CAP_BP = 500;            // hard bound, not a settable value

    function apply(uint256 amount) external view returns (uint256) {
        return amount - VaultMath.applyFee(amount, feeBp, FEE_CAP_BP);
    }
}
```

Why the split and not one contract: the custody logic holds every user's funds and must be verifiable forever, so it is immutable, holds one address of configuration, and has no admin setter on its balance maths. The fee policy is where the requirement is *expected* to change, so keeping it behind one address means changing it does not require touching the contract holding the money. That is the "split by failure boundary and trust level" rule, applied — not two contracts because the file got long.

## Failure modes

- **Splitting a system into services by noun.** Three contracts where one would do; three audit surfaces and two message hops for no benefit.
- **Defaulting to upgradeable.** A permanent trust assumption taken for convenience. The default is immutable.
- **UUPS without the upgrade function in the logic contract.** One bad deploy and the proxy is bricked forever.
- **`delegatecall` to an address that is not a fixed, audited contract.** Arbitrary code execution with your storage.
- **An uninitialised implementation contract.** Letting anyone take control of it and `selfdestruct` it, or worse.
- **Hand-rolled assembly proxies.** The pattern set is well-trodden for a reason; use the audited library.
- **Storing human-readable metadata on-chain.** Permanently expensive and provides no enforced invariant.
- **Writing history to storage and reading it with no indexer.** An unbounded array that no one can iterate and that costs a slot per entry.
- **Factory instances deployed uninitialised.** Unowned and attacker-settable.
- **Adding a second contract to "clean up" a large one.** Check the contract-size limit problem and the actual decomposition reason before splitting.