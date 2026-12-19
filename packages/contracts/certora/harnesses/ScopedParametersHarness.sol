// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ScopedCallPolicyHarness} from "./ScopedCallPolicyHarness.sol";
import {Permission} from "../../src/policies/ScopedCallPolicy.sol";

contract ScopedParametersHarness is ScopedCallPolicyHarness {
    // Only non-plain entries use the separate writer.
    function requested(bytes calldata data) external pure returns (bytes32 id, bytes32 key, bytes memory rule) {
        Permission[] memory list = abi.decode(data[32:], (Permission[]));
        require(list.length == 1);
        Permission memory item = list[0];
        require(item.valueLimit != 0 || item.rules.length != 0);
        require(item.rules.length == 0 || (item.rules.length == 1 && item.rules[0].params.length == 1));
        id = bytes32(data[:32]);
        key = keccak256(abi.encodePacked(item.callType, item.target, item.selector));
        rule = abi.encode(item.valueLimit, item.rules);
    }

    // The writer accepts the encoded rule as a byte string.
    function store(bytes32 id, bytes32 key, bytes calldata rule) external {
        setPermission(id, key, msg.sender, rule);
    }

    // Compare the length and any one supplied word with the reader's answer.
    function sameWord(bytes32 id, bytes32 key, bytes calldata rule, uint256 i) external view returns (bool) {
        bytes memory actual = encodedPermissions(id, key, msg.sender);
        bytes32 stored;
        bytes32 supplied;
        assembly ("memory-safe") {
            let start := mul(i, 32)
            stored := mload(add(add(actual, 32), start))
            supplied := calldataload(add(rule.offset, start))
        }
        return actual.length == rule.length && stored == supplied;
    }
}
