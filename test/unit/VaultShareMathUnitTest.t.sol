// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.35;

import {Test} from "forge-std/Test.sol";
import {VaultShareMath} from "../../src/VaultShareMath.sol";

contract VaultShareMathUnitTest is Test, VaultShareMath {
    function setUp() public {
        decimals = 18;
        totalIdle = 500e18;
        totalDebt = 700e18;
        _mint(makeAddr("shareholder"), 1_000e18);
    }

    ////////////////////////////////
    //        _shareValue         //
    ////////////////////////////////
    function test_ShareValue() public view {
        // _shareValue = (shares x total assets) / total supply 
        //             = (shares x (total idle + total debt)) / total supply 
        //             = 100 shares * 1,200 DAI / 1,000 shares 
        //             = 120 DAI.
        assertEq(_shareValue(100e18), 120e18);
    }

    //////////////////////////////////////////
    //        _issueSharesForAmount         //
    //////////////////////////////////////////
    function test_IssueSharesForAmount() public view {
        // _issueSharesForAmount = amout x totalSupply / totalAssets
        //                       = 300 DAI * 1,000 shares / 1,200 DAI 
        //                       = 250 shares.
        assertEq(_issueSharesForAmount(300e18), 250e18);
    }

    /////////////////////////////////
    //        _totalAssets         //
    /////////////////////////////////
    function test_TotalAssets() public view {
        // 500 idle DAI + 700 DAI allocated to strategies = 1,200 DAI.
        assertEq(_totalAssets(), 1_200e18);
    }

    //////////////////////////////////
    //        pricePerShare         //
    //////////////////////////////////
    function test_PricePerShare() public view {
        // total assets / total supply
        // One whole share (1e18 units) is worth 1,200 / 1,000 = 1.2 DAI.
        assertEq(this.pricePerShare(), 1.2e18);
    }
}
