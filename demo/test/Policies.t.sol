// SPDX-License-Identifier: CC0-1.0
pragma solidity 0.8.33;

import {Simple, Hybrid, Backdoor} from "../src/Policies.sol";
import {Twin} from "../src/Twin.sol";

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
        checkRuntime(address(new Simple()), "Simple");
        checkRuntime(address(new Hybrid()), "Hybrid");
        checkRuntime(address(new Twin()), "Twin");
        require(keccak256(type(Twin).runtimeCode) != keccak256(type(Hybrid).runtimeCode));
        checkRuntime(address(new Backdoor()), "Backdoor");
    }

    function testAdminAlone() public {
        require(!new Hybrid().canWithdraw(false, false, true));
        require(new Backdoor().canWithdraw(false, false, true));
    }

    function testAll32Decisions() public {
        Simple simple = new Simple();
        Hybrid hybrid = new Hybrid();
        Twin twin = new Twin();
        Backdoor backdoor = new Backdoor();
        for (uint256 i = 0; i < 8; ++i) {
            bool p = i & 1 != 0;
            bool s = i & 2 != 0;
            bool a = i & 4 != 0;
            require(simple.canWithdraw(p, s, a) == p);
            require(hybrid.canWithdraw(p, s, a) == (p && s));
            require(twin.canWithdraw(p, s, a) == (p && s));
            require(backdoor.canWithdraw(p, s, a) == ((p && s) || a));
        }
    }
}
