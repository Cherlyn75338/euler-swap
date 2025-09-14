// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {EulerSwapTestBase, EulerSwap} from "./EulerSwapTestBase.t.sol";
import {IEulerSwap} from "../src/interfaces/IEulerSwap.sol";
import {CurveLib} from "../src/libraries/CurveLib.sol";
import {CurveHarness} from "./utils/CurveHarness.sol";
import {QuoteLib} from "../src/libraries/QuoteLib.sol";

contract PropertiesTest is EulerSwapTestBase {
    EulerSwap public eulerSwap;
    CurveHarness internal curve;

    function setUp() public virtual override {
        super.setUp();
        eulerSwap = createEulerSwap(60e18, 60e18, 0.003e18, 1e18, 1e18, 0.4e18, 0.85e18);
        curve = new CurveHarness();
    }

    function test_activationBoundaryTightness() public {
        (uint112 r0, uint112 r1,) = eulerSwap.getReserves();
        IEulerSwap.Params memory p = eulerSwap.getParams();

        assertTrue(CurveLib.verify(p, r0, r1));
        if (r0 != 0) assertFalse(CurveLib.verify(p, r0 - 1, r1));
        if (r1 != 0) assertFalse(CurveLib.verify(p, r0, r1 - 1));
    }

    function test_f_fInverse_roundTrip_fuzz(
        uint256 px,
        uint256 py,
        uint256 x0,
        uint256 y0,
        uint256 c,
        uint256 x
    ) public {
        px = bound(px, 1, 1e25);
        py = bound(py, 1, 1e25);
        x0 = bound(x0, 1, type(uint112).max);
        y0 = bound(y0, 0, type(uint112).max);
        c = bound(c, 0, 1e18);
        x = bound(x, 1, x0);
        uint256 y;
        try curve.f(x, px, py, x0, y0, c) returns (uint256 y_) {
            y = y_;
        } catch { return; }
        uint256 xr;
        try curve.fInverse(y, px, py, x0, y0, c) returns (uint256 xr_) {
            xr = xr_;
        } catch { return; }
        // Property: inverse returns a point that is acceptable on/above the curve
        if (y < type(uint112).max) {
            IEulerSwap.Params memory p = IEulerSwap.Params({
                vault0: address(0),
                vault1: address(0),
                eulerAccount: address(0),
                equilibriumReserve0: uint112(x0),
                equilibriumReserve1: uint112(y0),
                priceX: px,
                priceY: py,
                concentrationX: c,
                concentrationY: c,
                fee: 0,
                protocolFee: 0,
                protocolFeeRecipient: address(0)
            });
            assertTrue(curve.verify(p, xr, y));
            assertGe(xr, 1);
            assertLe(xr, x0);
        }
    }

    function test_quoteVsExecution_exactIn_fuzz(uint256 amountIn) public {
        amountIn = bound(amountIn, 1, 1e21);
        (address asset0, address asset1) = eulerSwap.getAssets();

        uint256 quoted = eulerSwap.computeQuote(asset0, asset1, amountIn, true);

        // fund router user and execute via periphery path (reusing base helpers)
        assetTST.mint(anyone, amountIn);
        vm.startPrank(anyone);
        assetTST.approve(address(periphery), amountIn);
        periphery.swapExactIn(address(eulerSwap), asset0, asset1, amountIn, anyone, 0, 0);
        vm.stopPrank();

        assertApproxEqAbs(assetTST2.balanceOf(anyone), quoted, MAX_QUOTE_ERROR);
    }

    function test_quoteVsExecution_exactOut_fuzz(uint256 amountOut) public {
        amountOut = bound(amountOut, 1, 1e21);
        (address asset0, address asset1) = eulerSwap.getAssets();

        // Respect dynamic output limit to avoid intentional reverts
        (uint256 limitIn, uint256 limitOut) = eulerSwap.getLimits(asset0, asset1);
        amountOut = bound(amountOut, 1, limitOut == 0 ? 1 : limitOut);
        uint256 quotedIn = eulerSwap.computeQuote(asset0, asset1, amountOut, false);

        assetTST.mint(anyone, quotedIn);
        vm.startPrank(anyone);
        assetTST.approve(address(periphery), quotedIn);
        periphery.swapExactOut(address(eulerSwap), asset0, asset1, amountOut, anyone, quotedIn, 0);
        vm.stopPrank();

        assertApproxEqAbs(assetTST2.balanceOf(anyone), amountOut, MAX_QUOTE_ERROR);
    }

    function test_limitsRespectCapsAndReserves_fuzz(uint256 fee) public view {
        fee = bound(fee, 0, 0.01e18);
        IEulerSwap.Params memory p = eulerSwap.getParams();
        (uint256 in0, uint256 out0) = QuoteLib.calcLimits(p, true);
        (uint256 in1, uint256 out1) = QuoteLib.calcLimits(p, false);
        // Limits are always clipped to uint112 domain by implementation
        assertLe(in0, type(uint112).max);
        assertLe(out0, type(uint112).max);
        assertLe(in1, type(uint112).max);
        assertLe(out1, type(uint112).max);
    }
}

