// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.24;

import {EulerSwapTestBase, EulerSwap} from "./EulerSwapTestBase.t.sol";
import {IEulerSwap} from "../src/interfaces/IEulerSwap.sol";
import {CurveLib} from "../src/libraries/CurveLib.sol";

contract InvariantFrontierTest is EulerSwapTestBase {
    EulerSwap public eulerSwap;

    function setUp() public virtual override {
        super.setUp();
        eulerSwap = createEulerSwap(60e18, 60e18, 0, 1e18, 1e18, 0.4e18, 0.85e18);
    }

    function test_invariant_holds_and_frontier_pinned() public {
        (uint112 x, uint112 y,) = eulerSwap.getReserves();
        IEulerSwap.Params memory p = eulerSwap.getParams();

        // Initial verify must hold
        assertTrue(CurveLib.verify(p, x, y));

        // Frontier must be pinned: decrementing by 1 on any axis must fail
        if (x > 0) assertFalse(CurveLib.verify(p, x - 1, y));
        if (y > 0) assertFalse(CurveLib.verify(p, x, y - 1));
    }
}

