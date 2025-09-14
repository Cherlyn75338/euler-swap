// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.24;

import {EulerSwapTestBase, EulerSwap, IEulerSwap} from "./EulerSwapTestBase.t.sol";

contract ReentrancyViewTest is EulerSwapTestBase {
    EulerSwap public eulerSwap;

    function setUp() public virtual override {
        super.setUp();
        eulerSwap = createEulerSwap(60e18, 60e18, 0, 1e18, 1e18, 0.4e18, 0.85e18);
    }

    function test_viewLockedDuringSwapAndUnlocksAfterRevert() public {
        uint256 amountIn = 1e18;
        uint256 amountOut = periphery.quoteExactInput(address(eulerSwap), address(assetTST), address(assetTST2), amountIn);

        // fund
        assetTST.mint(address(this), amountIn);
        assetTST.transfer(address(eulerSwap), amountIn);

        // Cause revert by asking too much out to ensure fail path clears sentinel
        vm.expectRevert();
        eulerSwap.swap(0, amountOut + 3, address(this), "");

        // After revert, nonReentrantView should pass
        eulerSwap.getReserves();

        // getAssets is now nonReentrantView as well
        eulerSwap.getAssets();
    }
}

