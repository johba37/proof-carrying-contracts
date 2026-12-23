// SPDX-License-Identifier: CC0-1.0
pragma solidity 0.8.33;

import {OneKeyPolicy, TwoKeyPolicy, TwoKeyOrAdminPolicy} from "../src/Policies.sol";
import {ReorderedTwoKeyPolicy} from "../src/ReorderedTwoKeyPolicy.sol";

interface Vm {
    function readFile(string calldata path) external view returns (string memory);
    function parseBytes(string calldata text) external pure returns (bytes memory);
}

contract PoliciesTest {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    function checkRuntime(address deployed, string memory name) private view {
        string memory hexText = vm.readFile(string.concat("runtime/", name, ".hex"));
        bytes memory checked = vm.parseBytes(string.concat("0x", hexText));
        require(keccak256(deployed.code) == keccak256(checked), string.concat(name, " bytecode changed"));
    }

    function testExactRuntimeBytes() public {
        checkRuntime(address(new OneKeyPolicy()), "OneKeyPolicy");
        checkRuntime(address(new TwoKeyPolicy()), "TwoKeyPolicy");
        checkRuntime(address(new ReorderedTwoKeyPolicy()), "ReorderedTwoKeyPolicy");
        require(keccak256(type(ReorderedTwoKeyPolicy).runtimeCode) != keccak256(type(TwoKeyPolicy).runtimeCode));
        checkRuntime(address(new TwoKeyOrAdminPolicy()), "TwoKeyOrAdminPolicy");
    }

    function testAdminAlone() public {
        require(!new TwoKeyPolicy().canWithdraw(false, false, true));
        require(new TwoKeyOrAdminPolicy().canWithdraw(false, false, true));
    }

    function testAll32Decisions() public {
        OneKeyPolicy oneKeyPolicy = new OneKeyPolicy();
        TwoKeyPolicy twoKeyPolicy = new TwoKeyPolicy();
        ReorderedTwoKeyPolicy reorderedTwoKeyPolicy = new ReorderedTwoKeyPolicy();
        TwoKeyOrAdminPolicy twoKeyOrAdminPolicy = new TwoKeyOrAdminPolicy();
        for (uint256 i = 0; i < 8; ++i) {
            bool p = i & 1 != 0;
            bool s = i & 2 != 0;
            bool a = i & 4 != 0;
            require(oneKeyPolicy.canWithdraw(p, s, a) == p);
            require(twoKeyPolicy.canWithdraw(p, s, a) == (p && s));
            require(reorderedTwoKeyPolicy.canWithdraw(p, s, a) == (p && s));
            require(twoKeyOrAdminPolicy.canWithdraw(p, s, a) == ((p && s) || a));
        }
    }
}
