// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.24;

import {IEulerSwap} from "../../src/interfaces/IEulerSwap.sol";
import {CurveLib} from "../../src/libraries/CurveLib.sol";

contract CurveHarness {
    function verify(IEulerSwap.Params memory p, uint256 x, uint256 y) external pure returns (bool) {
        return CurveLib.verify(p, x, y);
    }

    function f(uint256 x, uint256 px, uint256 py, uint256 x0, uint256 y0, uint256 c) external pure returns (uint256) {
        return CurveLib.f(x, px, py, x0, y0, c);
    }

    function fInverse(uint256 y, uint256 px, uint256 py, uint256 x0, uint256 y0, uint256 c)
        external
        pure
        returns (uint256)
    {
        return CurveLib.fInverse(y, px, py, x0, y0, c);
    }
}

