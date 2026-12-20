// SPDX-License-Identifier: CC0-1.0
pragma solidity 0.8.33;

import {Policy} from "./Policies.sol";

// A second implementation of the two-key rule, outside the bundled examples.
contract Twin is Policy {
    function canWithdraw(bool primary, bool second, bool) external pure returns (bool) {
        return second && primary;
    }
}
