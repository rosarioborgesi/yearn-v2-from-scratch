// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.35;

import {IERC20} from "./interfaces/IERC20.sol";

/// @title VaultStorage — All Yearn V2 vault state in one place.
/// @notice Every later section inherits from this contract. Storage layout is intentionally
///         declared up front so the rest of the module can focus on logic, and so that the
///         cross-section reasoning (e.g. "totalDebt is summed across all strategies") has a
///         single canonical home.
/// @dev Solidity 0.8.x reconstruction of yearn/yearn-vaults Vault.vy.
///      Original is Vyper; semantics preserved, idioms translated. Mantissa scaling is 1e18
///      to match Yearn V2 conventions and most ERC-20 decimals.
contract VaultStorage {
    // ---------------------------------------------------------------------
    // Constants
    // ---------------------------------------------------------------------

    /// @notice Maximum number of strategies in the withdrawal queue.
    /// @dev Yearn V2 fixes this at 20. Bounded to keep withdraw() iteration cost constant.
    uint256 internal constant MAXIMUM_STRATEGIES = 20;

    /// @notice Basis points denominator (100% = 10_000 BPS).
    uint256 internal constant MAX_BPS = 10_000;

    /// @notice Seconds per year used in management-fee accrual.
    /// @dev 365.2425 * 24 * 3600. Matches Yearn V2 exactly.
    uint256 internal constant SECS_PER_YEAR = 31_556_952;

    /// @notice 1e18 scaling factor used by lockedProfitDegradation.
    /// @dev A degradation rate of `DEGRADATION_COEFFICIENT` per second would unlock
    ///      everything in 1 second. The default rate (set in constructor) unlocks
    ///      lockedProfit linearly over ~6 hours.
    uint256 internal constant DEGRADATION_COEFFICIENT = 1e18;

    /// @notice Permit (EIP-2612) typehash.
    /// @dev keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)")
    bytes32 internal constant PERMIT_TYPEHASH =
        0x6e71edae12b1b97f4d1f60370fef10105fa2faae0126114a169c64845d6126c9;

    // ---------------------------------------------------------------------
    // Types
    // ---------------------------------------------------------------------

    /// @notice Per-strategy bookkeeping.
    /// @dev Keys map address(strategy) => StrategyParams in the `strategies` mapping below.
    ///      `activation == 0` means the strategy is not registered.
    struct StrategyParams {
        /// @notice Performance fee on reported gain, in BPS. Per-strategy override.
        uint256 performanceFee;
        /// @notice Block timestamp when the strategy was added.
        uint256 activation;
        /// @notice Strategy's allocation of the vault's debt, in BPS of total vault debt.
        uint256 debtRatio;
        /// @notice Lower bound of debt change accepted on a single harvest report.
        uint256 minDebtPerHarvest;
        /// @notice Upper bound of debt change accepted on a single harvest report.
        uint256 maxDebtPerHarvest;
        /// @notice Block timestamp of strategy's last report.
        uint256 lastReport;
        /// @notice Underlying tokens currently allocated to (held by + earned by) the strategy.
        uint256 totalDebt;
        /// @notice Cumulative gain reported by the strategy.
        uint256 totalGain;
        /// @notice Cumulative loss reported by the strategy.
        uint256 totalLoss;
    }

    // ---------------------------------------------------------------------
    // Immutables (set in constructor of section 17 emergency-and-roles)
    // ---------------------------------------------------------------------

    /// @notice The underlying ERC-20 the vault holds and accounts in.
    /// @dev `immutable` not used because Yearn V2 treats it as set-once-at-init.
    ///      Keeping it as a regular state variable matches the original semantics.
    IERC20 public token;

    /// @notice Activation timestamp of the vault itself (used by management-fee accrual).
    uint256 public activation;

    // ---------------------------------------------------------------------
    // ERC-20 share-token state (built in section 3)
    // ---------------------------------------------------------------------

    /// @notice Display name of the share token (e.g. "Yearn USDC Vault").
    string public name;

    /// @notice Display symbol (e.g. "yvUSDC").
    string public symbol;

    /// @notice Decimals of the share token. Set to match the underlying asset.
    uint8 public decimals;

    /// @notice Total share supply.
    uint256 public totalSupply;

    /// @notice Per-account share balance.
    mapping(address => uint256) public balanceOf;

    /// @notice Per-(owner, spender) share allowance.
    mapping(address => mapping(address => uint256)) public allowance;

    /// @notice EIP-2612 permit nonces.
    mapping(address => uint256) public nonces;

    // ---------------------------------------------------------------------
    // Vault accounting (built in sections 4, 5, 6, 11)
    // ---------------------------------------------------------------------

    /// @notice Underlying tokens held directly by the vault and not allocated to any strategy.
    /// @dev MUST be incremented on deposit and decremented on withdraw / strategy credit.
    ///      Kept as an explicit accumulator (rather than reading token.balanceOf(this)) to
    ///      defend against the donation attack: a direct ERC-20 transfer to the vault by a
    ///      third party would otherwise inflate totalAssets() and dilute existing depositors.
    uint256 public totalIdle;

    // Underlying used in strategies
    /// @notice Sum of currentDebt across all registered strategies.
    /// @dev MUST equal Σ strategies[s].totalDebt. Maintained on report() and addStrategy().
    uint256 public totalDebt;

    /// @notice Cumulative debt allocation across strategies, in BPS of vault.
    /// @dev MUST be ≤ MAX_BPS. Sum of strategies[s].debtRatio.
    uint256 public debtRatio;

    /// @notice Cap on total deposited assets. 0 = unlimited.
    uint256 public depositLimit;

    /// @notice Block timestamp of the most recent strategy report.
    uint256 public lastReport;

    // ---------------------------------------------------------------------
    // Locked-profit degradation (built in section 13)
    // ---------------------------------------------------------------------

    /// @notice Currently-locked profit (linearly released over time after each harvest).
    /// @dev Just-in-time defense: a depositor who arrives moments after a profitable
    ///      harvest report should not be able to claim the freshly-reported gain pro-rata.
    uint256 public lockedProfit;

    /// @notice Per-second decay rate of lockedProfit, scaled by DEGRADATION_COEFFICIENT.
    /// @dev Default (~6h unlock) = DEGRADATION_COEFFICIENT / (6 * 3600) = 46_296_296_296_296.
    uint256 public lockedProfitDegradation;

    // ---------------------------------------------------------------------
    // Fees (built in section 16)
    // ---------------------------------------------------------------------

    /// @notice Vault-wide performance fee on strategy gains, in BPS.
    /// @dev Charged in addition to per-strategy performanceFee.
    uint256 public performanceFee;

    /// @notice Vault management fee, in BPS per year, accrued continuously on totalAssets.
    uint256 public managementFee;

    /// @notice Recipient of vault fees (typically the treasury / governance multisig).
    address public rewards;

    // ---------------------------------------------------------------------
    // Strategy registry (built in section 9)
    // ---------------------------------------------------------------------

    /// @notice Per-strategy params.
    /// @dev `strategies[address(0)]` is invalid; activation == 0 indicates unregistered.
    mapping(address => StrategyParams) public strategies;

    /// @notice Ordered withdrawal queue. The vault pulls from strategies in this order on withdraw().
    /// @dev Length always == MAXIMUM_STRATEGIES. Address(0) entries are unused slots.
    address[MAXIMUM_STRATEGIES] public withdrawalQueue;

    // ---------------------------------------------------------------------
    // Roles and emergency state (built in section 17)
    // ---------------------------------------------------------------------

    /// @notice Top-level admin. Can change every parameter, replace itself via 2-step transfer.
    address public governance;

    /// @notice Pending governance for the 2-step `setGovernance` -> `acceptGovernance` flow.
    address public pendingGovernance;

    /// @notice Day-to-day operator. Can do anything except transfer governance and set rewards.
    address public management;

    /// @notice Emergency-only role. Can trigger emergencyShutdown but cannot change parameters.
    address public guardian;

    /// @notice When true, deposits are blocked, all strategies are force-recalled on harvest,
    ///         and creditAvailable() returns 0. Withdrawals remain enabled.
    bool public emergencyShutdown;

    // ---------------------------------------------------------------------
    // Reentrancy guard (used in section 5)
    // ---------------------------------------------------------------------

    /// @notice Reentrancy guard slot. 0 = unlocked, 1 = locked.
    /// @dev Default value (0) is the unlocked state, so no initializer is needed. The
    ///      `nonReentrant` modifier is defined in section 5 (`VaultDeposit`) and applied to
    ///      `deposit`, `report`, and `withdraw`. The guard matters because `withdraw()` calls
    ///      into untrusted strategy code: a malicious strategy could otherwise re-enter the
    ///      vault during its own `withdraw` callback and observe inconsistent state.
    uint256 internal _reentrancyStatus;

    // ---------------------------------------------------------------------
    // Events
    // ---------------------------------------------------------------------

    /// @notice ERC-20 standard transfer.
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice ERC-20 standard approval.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /// @notice Emitted whenever a strategy reports a gain or loss.
    event StrategyReported(
        address indexed strategy,
        uint256 gain,
        uint256 loss,
        uint256 debtPaid,
        uint256 totalGain,
        uint256 totalLoss,
        uint256 totalDebt,
        uint256 debtAdded,
        uint256 debtRatio
    );

    /// @notice Emitted when a strategy is added to the registry.
    event StrategyAdded(
        address indexed strategy,
        uint256 debtRatio,
        uint256 minDebtPerHarvest,
        uint256 maxDebtPerHarvest,
        uint256 performanceFee
    );

    /// @notice Emitted when a strategy is revoked (debtRatio set to 0).
    event StrategyRevoked(address indexed strategy);

    /// @notice Emitted when emergency shutdown is toggled.
    event EmergencyShutdown(bool active);
}
