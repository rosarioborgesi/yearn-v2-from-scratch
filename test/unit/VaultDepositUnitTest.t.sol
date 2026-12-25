// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.35;

import {Test} from "forge-std/Test.sol";
import {VaultDeposit} from "../../src/VaultDeposit.sol";
import {IERC20} from "../../src/interfaces/IERC20.sol";
import {MockERC20} from "../mocks/MockERC20.sol";

contract VaultDepositHarness is VaultDeposit {
    constructor(IERC20 asset) {
        token = asset;
    }

    function seedAccounting(address shareholder, uint256 shares, uint256 idleAssets, uint256 debtAssets) external {
        _mint(shareholder, shares);
        totalIdle = idleAssets;
        totalDebt = debtAssets;
    }

    function issueSharesForAmount(uint256 amount) external view returns (uint256) {
        return _issueSharesForAmount(amount);
    }

    function shareValue(uint256 shares) external view returns (uint256) {
        return _shareValue(shares);
    }
}

contract VaultDepositUnitTest is Test {
    address depositor;
    address secondDepositor;

    MockERC20 asset;
    VaultDepositHarness vault;

    function setUp() public {
        depositor = makeAddr("depositor");
        secondDepositor = makeAddr("secondDepositor");

        asset = new MockERC20("Mock Asset", "ASSET", 18);
        vault = new VaultDepositHarness(asset);
    }

    ////////////////////////////
    //        deposit         //
    ////////////////////////////
    // One deposit
    function test_Deposit_FirstDepositMintsSharesToDepositor() public {
        uint256 startingBalance = 250;
        uint256 amount = 100;

        // The depositor receives 250 underlying tokens
        asset.mint(depositor, startingBalance);

        // The depositor deposits 100 underlying tokens in the vault
        vm.startPrank(depositor);
        asset.approve(address(vault), amount);
        uint256 shares = vault.deposit(amount, depositor);
        vm.stopPrank();

        // The empty vault issues 
        // shares = amount * (totalSupply + 10**OFFSET) / (_totalAssets() + 1)
        //        = 100 * (0 + 10**8) / (0 + 1) 
        //        = 10,000,000,000 share units.
        uint256 expectedShares = amount * 1e8;
        assertEq(shares, expectedShares);
        assertEq(vault.balanceOf(depositor), expectedShares);
        assertEq(vault.totalSupply(), expectedShares);

        // The depositor pays the underlying, which the vault records as idle assets.
        assertEq(asset.balanceOf(depositor), startingBalance - amount); // 250 - 100 = 150 underlying tokens
        assertEq(asset.balanceOf(address(vault)), amount);
        assertEq(vault.totalIdle(), amount);
    }

    // 2 Deposits
    function test_Deposit_TwoDepositorsEachReceiveShares() public {        
        uint256 firstAmount = 100;
        uint256 secondAmount = 50;

        // Mint 250 underlying tokens to depositor
        asset.mint(depositor, 250);
        // Mint 200 underlying tokens to secondDepositor
        asset.mint(secondDepositor, 200);

        // depositor deposits 100 underlying tokens
        vm.startPrank(depositor);
        asset.approve(address(vault), firstAmount);
        uint256 firstShares = vault.deposit(firstAmount, depositor);
        vm.stopPrank();

        // secondDepositor deposits 50 underlying tokens
        vm.startPrank(secondDepositor);
        asset.approve(address(vault), secondAmount);
        uint256 secondShares = vault.deposit(secondAmount, secondDepositor);
        vm.stopPrank();

        // First deposit 
        // shares = amount * (totalSupply + 10**OFFSET) / (_totalAssets() + 1)
        //        = 100 * 10**8 
        //        = 10_000_000_000
        assertEq(firstShares, 10_000_000_000);

        // The second deposit uses the first deposit's assets and shares in its calculation.
        // shares = amount * (totalSupply + 10**OFFSET) / (_totalAssets() + 1)
        //        = 50 * (10_000_000_000 + 10**8) / (100 + 1) 
        //        = 5_000_000_000 share units.
        assertEq(secondShares, 5_000_000_000);
        assertEq(vault.balanceOf(depositor), firstShares);
        assertEq(vault.balanceOf(secondDepositor), secondShares);
        assertEq(vault.totalSupply(), firstShares + secondShares);

        assertEq(asset.balanceOf(depositor), 150); // 250 - 100 = 150 underlying 
        assertEq(asset.balanceOf(secondDepositor), 150); // 200 - 50 = 150 underlying
        assertEq(asset.balanceOf(address(vault)), firstAmount + secondAmount); // 100 + 50 = 150 underlying
        assertEq(vault.totalIdle(), firstAmount + secondAmount); // No asset has been used
    }

    //////////////////////////////////////////
    //        _issueSharesForAmount         //
    //////////////////////////////////////////
    function test_IssueSharesForAmount_UsesVirtualOffsetsAndRoundsDown() public {
        vault.seedAccounting(depositor, 100_000_000, 2, 3);

        // shares = amount * (total supply + 10**8) / (_totalAssets() + 1)
        //        = 2 * (100_000_000 + 10**8) / (2 + 3 + 1)
        //        = 66,666,666
        assertEq(vault.issueSharesForAmount(2), 66_666_666);
    }

    ////////////////////////////////
    //        _shareValue         //
    ////////////////////////////////
    function test_ShareValue_UsesVirtualOffsetsAndRoundsDown() public {
        vault.seedAccounting(depositor, 100_000_000, 2, 3);

        // _shareValue = shares * ( _totalAssets() + 1) / (totalSupply + 10 ** 8)
        //             = 70_000_000 * (2 + 3 + 1) / (100_000_000 + 10**8) 
        //             = 2.1, rounded down to 2.
        assertEq(vault.shareValue(70_000_000), 2);
    }
}
