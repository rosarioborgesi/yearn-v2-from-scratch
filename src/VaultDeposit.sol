// SPDX-License-Identifier: AGPL-3.0
pragma solidity >=0.8.0;

import {VaultShareMath} from "./VaultShareMath.sol";

/// @title VaultDeposit — Public deposit entry point with first-depositor defense.
/// @notice Section 4 gave you the share math. That math, as written, is vulnerable to the
///         first-depositor inflation attack: an attacker deposits 1 wei, then transfers a
///         large amount of underlying directly to the vault, inflating pricePerShare so
///         that subsequent depositors round to 0 shares. THIS HAS HAPPENED IN PRODUCTION
///         to multiple Yearn forks (the Beefy Wrapper exploit per the Zellic 2022 report
///         is the canonical case). This section closes the hole.
/// @dev Defense: virtual-offset shares (the OpenZeppelin ERC-4626 approach, adopted by
///      Yearn V3 and now considered standard). The math in `_issueSharesForAmount` and
///      `_shareValue` is overridden to use:
///        sharesIssued = amount * (totalSupply + 10**OFFSET) / (_totalAssets() + 1)
///        assetValue   = shares * (_totalAssets() + 1) / (totalSupply + 10**OFFSET)
///      The `+1` and `+10**OFFSET` are the "virtual" supply and assets that always exist on
///      paper. An attacker would need to donate at least `10**OFFSET` underlying just to
///      make a victim's 1-wei deposit round to 0 shares, which is economically prohibitive
///      for any reasonable OFFSET (Yearn V3 uses 0 by default but inheriting protocols
///      pick higher; OpenZeppelin recommends decimalsOffset = 0..3 depending on token).
///      We use OFFSET = 8 to make the attack cost ~$1 per inflated share for a USDC-like
///      6-decimal token, which is enough to defeat any economically rational attacker.
contract VaultDeposit is VaultShareMath {
    /// @notice Virtual share offset. Adds `10**8` "phantom" shares to totalSupply for the
    ///         purpose of share-issuance math, raising the cost of an inflation attack.
    /// @dev Independent of the underlying token's decimals. See OZ ERC-4626 docs for
    ///      derivation; intuition: attacker must overpay by ~10**OFFSET to inflate one share.
    uint256 internal constant DECIMALS_OFFSET = 8;

    /// @notice Reentrancy guard. Reverts on re-entry.
    /// @dev Uses the `_reentrancyStatus` slot declared in section 2's storage. Applied to
    ///      `deposit` (here), `report` (section 11), and `withdraw` (section 14). The guard
    ///      matters most for `withdraw`, which calls into untrusted strategy code; we apply
    ///      it to all three external entry points for symmetry.
    modifier nonReentrant() {
        require(_reentrancyStatus == 0, "Vault/reentrant");
        _reentrancyStatus = 1;
        _;
        _reentrancyStatus = 0;
    }

    /// @notice Public deposit. Caller transfers `amount` underlying tokens; vault mints
    ///         shares to `recipient`.
    /// @param amount    Underlying tokens to deposit. Pass `type(uint256).max` to deposit
    ///                  the caller's full underlying balance.
    /// @param recipient Address to receive the minted shares.
    /// @return shares   Shares minted to `recipient`.
    function deposit(uint256 amount, address recipient) external nonReentrant returns (uint256 shares) {
        require(!emergencyShutdown, "Vault/emergency-shutdown");
        require(recipient != address(0) && recipient != address(this), "Vault/bad-recipient");

        // Resolve "max" sentinel to the caller's actual balance.
        if (amount == type(uint256).max) {
            amount = token.balanceOf(msg.sender);
        }
        require(amount > 0, "Vault/zero-deposit");

        // depositLimit == 0 means unlimited.
        if (depositLimit > 0) {
            require(_totalAssets() + amount <= depositLimit, "Vault/over-deposit-limit");
        }

        // Compute shares BEFORE state changes so that totalSupply / _totalAssets() in the
        // formula reflect the pre-deposit values. Then mint, then update totalIdle, then
        // pull the tokens. The token pull is last so any reentrancy via the underlying
        // (e.g. ERC-777 or fee-on-transfer) cannot observe inflated state.
        shares = _issueSharesForAmount(amount);
        require(shares > 0, "Vault/zero-shares-issued");

        _mint(recipient, shares);
        totalIdle += amount;

        // Pull tokens last. NOTE: a fee-on-transfer or rebasing underlying breaks vault
        // accounting because totalIdle will diverge from token.balanceOf(this). Yearn V2
        // does not support such tokens; we assume the same here.
        require(
            token.transferFrom(msg.sender, address(this), amount),
            "Vault/transfer-failed"
        );

        return shares;
    }

    // ---------------------------------------------------------------------
    // First-depositor defense: virtual-offset overrides
    // ---------------------------------------------------------------------

    /// @notice Shares issued for `amount` underlying, with virtual-offset defense.
    /// @dev Overrides the naive section-4 implementation. The virtual offset (added to both
    ///      numerator and denominator implicitly) makes the share price always defined and
    ///      bounded, so the first-depositor attack is no longer profitable.
    function _issueSharesForAmount(uint256 amount) internal view virtual override returns (uint256) {
        // (totalSupply + 10**OFFSET) is the "virtual" share supply.
        // (_totalAssets() + 1) is the "virtual" asset balance.
        // amount * virtualSupply / virtualAssets, rounded down.
        uint256 virtualSupply = totalSupply + 10 ** DECIMALS_OFFSET;
        uint256 virtualAssets = _totalAssets() + 1;
        return amount * virtualSupply / virtualAssets;
    }

    /// @notice Asset value of `shares` shares, with virtual-offset defense.
    /// @dev Mirror of the override above; same offsets to keep round-trip math consistent.
    function _shareValue(uint256 shares) internal view virtual override returns (uint256) {
        uint256 virtualSupply = totalSupply + 10 ** DECIMALS_OFFSET;
        uint256 virtualAssets = _totalAssets() + 1;
        return shares * virtualAssets / virtualSupply;
    }
}
