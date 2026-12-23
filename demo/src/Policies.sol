// SPDX-License-Identifier: CC0-1.0
pragma solidity 0.8.33;

// A wallet evaluates the policy on the results of three independent checks
// for the same payment. A caller must never supply its own approval flags.
interface Policy {
    function canWithdraw(bool phone, bool laptop, bool admin) external pure returns (bool);
}

contract OneKeyPolicy is Policy {
    function canWithdraw(bool phone, bool, bool) external pure returns (bool) {
        return phone;
    }
}

contract TwoKeyPolicy is Policy {
    function canWithdraw(bool phone, bool laptop, bool) external pure returns (bool) {
        return phone && laptop;
    }
}

contract TwoKeyOrAdminPolicy is Policy {
    function canWithdraw(bool phone, bool laptop, bool admin) external pure returns (bool) {
        return (phone && laptop) || admin;
    }
}
