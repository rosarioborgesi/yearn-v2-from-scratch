// SPDX-License-Identifier: AGPL-3.0
pragma solidity >=0.8.0;

import {VaultStorage} from "./VaultStorage.sol";

/// @title VaultShareToken — ERC-20 + EIP-2612 permit for the vault's share token.
/// @notice The share token is the vault's internal accounting unit. Holders own a pro-rata
///         claim on totalAssets() (built in section 6). Share supply changes on deposit and
///         withdraw; share *value* changes on strategy report() (built in section 11) and
///         management-fee accrual (section 16).
/// @dev We build ERC-20 from scratch (no OpenZeppelin) to keep the module self-contained
///      and to expose every state mutation. Storage variables (balanceOf, allowance, etc.)
///      live in VaultStorage so later sections can reason about them without having to
///      cross the inheritance boundary.
contract VaultShareToken is VaultStorage {
    /// @notice Move shares from the caller to `to`.
    /// @return success Always true on success (reverts on failure).
    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /// @notice Move shares from `from` to `to`, consuming the caller's allowance.
    /// @dev Allowance of type(uint256).max is treated as infinite (no decrement) to match
    ///      conventional ERC-20 implementations and avoid storage writes on the hot path.
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "Vault/insufficient-allowance");
            unchecked {
                allowance[from][msg.sender] = allowed - amount;
            }
            emit Approval(from, msg.sender, allowance[from][msg.sender]);
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @notice Approve `spender` to move up to `amount` of the caller's shares.
    /// @dev Standard ERC-20 approve. No double-spend defense (no increase/decrease helpers).
    ///      Callers should approve to 0 before re-approving for safety, or use permit().
    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /// @notice EIP-2612 gasless approval via off-chain signed message.
    /// @dev Computes the EIP-712 typed-data digest and recovers the signer; reverts if the
    ///      signer is not `owner` or if the deadline has passed. nonces[owner] is incremented
    ///      to prevent replay.
    function permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        require(deadline >= block.timestamp, "Vault/permit-expired");
        require(owner != address(0), "Vault/zero-owner");

        bytes32 structHash = keccak256(
            abi.encode(PERMIT_TYPEHASH, owner, spender, value, nonces[owner]++, deadline)
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR(), structHash)
        );
        address recovered = ecrecover(digest, v, r, s);
        require(recovered == owner, "Vault/invalid-signature");

        allowance[owner][spender] = value;
        emit Approval(owner, spender, value);
    }

    /// @notice EIP-712 domain separator for permit.
    /// @dev Computed lazily so it stays correct if the chain forks (rebuilt from chainid).
    ///      Yearn V2 caches this; we recompute every call for clarity at modest gas cost.
    function DOMAIN_SEPARATOR() public view returns (bytes32) {
        return keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes("1")),
                block.chainid,
                address(this)
            )
        );
    }

    // ---------------------------------------------------------------------
    // Internal share-token primitives
    // ---------------------------------------------------------------------

    /// @notice Move shares without allowance checks.
    /// @dev Used by transfer / transferFrom / and (in later sections) deposit / withdraw / fees.
    function _transfer(address from, address to, uint256 amount) internal {
        require(to != address(0), "Vault/transfer-to-zero");
        require(to != address(this), "Vault/transfer-to-self");

        uint256 fromBalance = balanceOf[from];
        require(fromBalance >= amount, "Vault/insufficient-balance");
        unchecked {
            balanceOf[from] = fromBalance - amount;
            balanceOf[to] += amount;
        }
        emit Transfer(from, to, amount);
    }

    /// @notice Mint shares to `to`, increasing totalSupply.
    /// @dev Internal-only. Public entry points (deposit, fee minting) gate access.
    function _mint(address to, uint256 amount) internal {
        require(to != address(0), "Vault/mint-to-zero");
        totalSupply += amount;
        unchecked {
            balanceOf[to] += amount;
        }
        emit Transfer(address(0), to, amount);
    }

    /// @notice Burn shares from `from`, decreasing totalSupply.
    /// @dev Internal-only. Public entry points (withdraw) gate access.
    function _burn(address from, uint256 amount) internal {
        uint256 fromBalance = balanceOf[from];
        require(fromBalance >= amount, "Vault/burn-exceeds-balance");
        unchecked {
            balanceOf[from] = fromBalance - amount;
            totalSupply -= amount;
        }
        emit Transfer(from, address(0), amount);
    }
}
