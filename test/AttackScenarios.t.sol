// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.24;

import {EulerSwapTestBase, EulerSwap} from "./EulerSwapTestBase.t.sol";
import {IEulerSwap} from "../src/interfaces/IEulerSwap.sol";
import {CurveLib} from "../src/libraries/CurveLib.sol";

contract AttackScenariosTest is EulerSwapTestBase {
    EulerSwap public eulerSwap;

    function setUp() public virtual override {
        super.setUp();
        eulerSwap = createEulerSwap(60e18, 60e18, 0.001e18, 1e18, 1e18, 0.4e18, 0.85e18);
    }

    // Rounding bypass: try to pass verify while misaligning reserves by 1–3 wei around equilibrium
    function test_rounding_envelope_near_equilibrium() public {
        IEulerSwap.Params memory p = eulerSwap.getParams();
        (uint112 x, uint112 y,) = eulerSwap.getReserves();
        // small exact-out to move minimally
        uint256 qIn = 1;
        uint256 qOut = 1;

        // Transfer 1 wei in and try request 1 wei out more than quote
        assetTST.mint(address(this), qIn);
        assetTST.transfer(address(eulerSwap), qIn);

        uint256 amountOut = p.fee == 0 ? qOut : qOut; // placeholder; invariant check is decisive below
        bool ok;
        try eulerSwap.swap(0, amountOut + 3, address(this), "") { ok = true; } catch { ok = false; }
        assertFalse(ok); // should fail due to frontier and rounding envelope
    }
}

