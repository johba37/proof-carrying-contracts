// SPDX-License-Identifier: CC0-1.0
pragma solidity 0.8.33;

// A wallet evaluates the policy on the results of three independent checks
// for the same payment. A caller must never supply its own approval flags.
interface Policy {
    function canWithdraw(bool primary, bool second, bool admin) external pure returns (bool);
}

contract Simple is Policy {
    function canWithdraw(bool primary, bool, bool) external pure returns (bool) {
        return primary;
    }
}

contract Hybrid is Policy {
    function canWithdraw(bool primary, bool second, bool) external pure returns (bool) {
        return primary && second;
    }
}

contract Backdoor is Policy {
    function canWithdraw(bool primary, bool second, bool admin) external pure returns (bool) {
        return (primary && second) || admin;
    }
}
