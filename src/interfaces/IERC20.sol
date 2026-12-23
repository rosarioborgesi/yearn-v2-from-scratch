// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.35;

/// @title IERC20 minimal interface for the underlying asset
/// @notice The vault holds an underlying ERC-20 token. The vault itself is also an
///         ERC-20 (the share token), but its share-token interface is built in section 3.
interface IERC20 {
    function totalSupply() external view returns (uint256);
    function balanceOf(address) external view returns (uint256);
    function transfer(address, uint256) external returns (bool);
    function transferFrom(address, address, uint256) external returns (bool);
    function approve(address, uint256) external returns (bool);
    function allowance(address, address) external view returns (uint256);
}