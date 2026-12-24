// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.35;

import {VaultShareToken} from "./VaultShareToken.sol";

/// @title VaultShareMath — pricePerShare, share issuance, and share-to-asset conversion.
/// @notice Two questions every vault must answer:
///         (1) "If I have N shares, how much underlying do I own?" — `_shareValue(N)`
///         (2) "If I deposit X underlying, how many shares should I receive?" — `_issueSharesForAmount(X)`
///         These are mirror images of each other and they BOTH depend on totalAssets().
///         Get the rounding wrong on either and the vault either dilutes existing depositors
///         or gives the new depositor more than they deserve. Both have happened in production.
/// @dev `_totalAssets()` here equals `totalIdle + totalDebt` (the safe accumulator design).
///      Section 6 (`vault-totalassets`) exposes the public view and explains why we use the
///      accumulator instead of `token.balanceOf(this)` (donation defense).
contract VaultShareMath is VaultShareToken {
    // How much a given number of shares is worth in the underlying token?
    /// @notice Asset value of `shares` worth of vault shares.
    /// @dev `shares * totalAssets() / totalSupply`. Rounds down (default Solidity integer division)
    ///      so the vault never owes more than it holds: a withdrawal that asks for the full
    ///      balance receives at most what `_totalAssets()` reports.
    function _shareValue(uint256 shares) internal view virtual returns (uint256) {
        // Edge case: no shares minted yet means each share is "worth" 0 by convention.
        // (This branch matters during the very first deposit, before _mint runs.)
        if (totalSupply == 0) {
            return 0;
        }
        return shares * _totalAssets() / totalSupply;
    }

    /// @notice Number of shares to issue for a deposit of `amount` underlying.
    /// @dev `amount * totalSupply / totalAssets()`. Rounds down: the new depositor never
    ///      receives more shares than the math justifies, which means the existing depositors
    ///      are never diluted by rounding.
    ///
    ///      First-deposit branch: when `totalSupply == 0` the ratio is undefined, so we
    ///      hand out shares 1:1 with the deposit amount. THIS IS THE FIRST-DEPOSITOR ATTACK
    ///      SURFACE. A naive 1:1 first deposit lets an attacker deposit 1 wei, transfer a
    ///      large amount of underlying directly to the vault, and inflate pricePerShare so
    ///      that subsequent depositors round to 0 shares. Section 5 (`vault-deposit`)
    ///      addresses this at the deposit-flow layer.
    function _issueSharesForAmount(uint256 amount) internal view virtual returns (uint256) {
        if (totalSupply == 0) {
            return amount;
        }
        uint256 totalAssets_ = _totalAssets();
        // If the vault holds nothing on paper but has share supply, the math is undefined.
        // (This can only happen via a complete loss event handled in section 11; guard here.)
        require(totalAssets_ > 0, "Vault/zero-assets-with-supply");
        return amount * totalSupply / totalAssets_;
    }

    /// @notice Internal totalAssets accumulator. Equals `totalIdle + totalDebt`.
    /// @dev Implemented here (section 4) to keep the share-math self-contained. Section 6
    ///      adds the public `totalAssets()` and the documentation rationale: this MUST NOT
    ///      read `token.balanceOf(this)` because that lets anyone inflate the share price
    ///      by sending tokens directly to the contract.
    function _totalAssets() internal view virtual returns (uint256) {
        return totalIdle + totalDebt;
    }

    // Price of 1 share in underlying
    /// @notice Public price-per-share, in units of underlying per 1.0 share (scaled by `decimals`).
    /// @dev Yearn V2's canonical view: 1 share is worth `pricePerShare()` underlying.
    ///      The exact formula is `_shareValue(10 ** decimals)` so the result is in the same
    ///      decimal unit as the underlying. Returns 10**decimals when no shares exist (the
    ///      "starting price" convention).
    function pricePerShare() external view returns (uint256) {
        if (totalSupply == 0) {
            return 10 ** decimals;
        }
        return _shareValue(10 ** decimals);
    }
}
