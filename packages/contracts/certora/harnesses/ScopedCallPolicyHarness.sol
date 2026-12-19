// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ScopedCallPolicy, ParamRule, ParamCondition} from "../../src/policies/ScopedCallPolicy.sol";
import {CALLTYPE_SINGLE} from "../../src/kernel-v3/src/types/Constants.sol";
import {InstallData} from "./InstallData.sol";

contract ScopedCallPolicyHarness is ScopedCallPolicy, InstallData {
    function absent(bytes32 id, bytes32 key) external view returns (bool) {
        return encodedPermissions(id, key, msg.sender).length == 0;
    }

    function readsPlain(bytes32 id, bytes32 key) external view returns (bool) {
        bytes memory actual = encodedPermissions(id, key, msg.sender);
        if (actual.length != 96) return false;
        (uint256 cap, uint256 offset, uint256 count) = abi.decode(actual, (uint256, uint256, uint256));
        return cap == 0 && offset == 64 && count == 0;
    }

    function keyOf(bytes1 kind, address target, bytes4 selector) external pure returns (bytes32) {
        return keccak256(abi.encodePacked(kind, target, selector));
    }

    function ruleSlot(bytes32 id, bytes32 key, address account) public pure returns (bytes32 slot) {
        assembly ("memory-safe") {
            mstore(0, id)
            mstore(32, key)
            let base := keccak256(0, 64)
            mstore(0, account)
            mstore(32, base)
            slot := keccak256(0, 64)
        }
    }

    // Read a word of the rule, including words beyond the packed selectors.
    function configuration(bytes calldata data, bytes32 id, address account, bytes32 key, uint8 word)
        external
        view
        returns (bytes32, bytes32, bytes32)
    {
        (bytes32 installed, bytes32 stored) = ruleWords(id, account, key, word);
        return (bytes32(data[:32]), installed, stored);
    }

    function ruleWords(bytes32 id, address account, bytes32 key, uint8 word)
        public
        view
        returns (bytes32 installed, bytes32 stored)
    {
        bytes32 slot = ruleSlot(id, key, account);
        assembly ("memory-safe") {
            mstore(0, id)
            mstore(32, 0)
            let base := keccak256(0, 64)
            mstore(0, account)
            mstore(32, base)
            installed := sload(keccak256(0, 64))
            stored := sload(add(slot, and(word, 127)))
        }
    }

    // The offsets point to the list, its sole permission and the empty parameter array.
    function installation(bytes32 id, bytes1 kind, address target, bytes4 selector, uint256 cap)
        external
        pure
        returns (bytes memory)
    {
        return abi.encode(id, 32, 1, 32, kind, target, selector, cap, 160, 0);
    }

    // Look up a forbidden key in both the packed and separate rule stores.
    function forbidden(bytes32 id, address target, bytes4 selector, bool delegate) external view returns (bool) {
        bytes32 key = delegate
            ? keccak256(abi.encodePacked(bytes1(0xff), target, selector))
            : keccak256(abi.encodePacked(bytes1(0), msg.sender, selector));
        bytes32 header = keccak256(abi.encode(msg.sender, keccak256(abi.encode(id, uint256(0)))));
        bytes32 slot = keccak256(abi.encode(msg.sender, keccak256(abi.encode(id, key))));
        require(slot != header);
        uint256 packed;
        uint256 length;
        assembly ("memory-safe") {
            packed := sload(header)
            length := sload(slot)
        }
        if (length != 0) return true;
        if (delegate || address(uint160(packed >> 16)) != msg.sender) return false;
        uint8 count = uint8(packed >> 8);
        return (count > 0 && bytes4(uint32(packed >> 176)) == selector)
            || (count > 1 && bytes4(uint32(packed >> 208)) == selector);
    }

    // Exercise the common check reached by a single execution and each batch element.
    function checkCall(bytes32 id, address target, uint256 value, bytes calldata input) external returns (bool) {
        return _checkPermission(msg.sender, id, CALLTYPE_SINGLE, target, input, value);
    }

    // A specific target takes priority over a wildcard.
    function authorized(bytes32 id, address target, uint256 value, bytes calldata input) external view returns (bool) {
        if (target == msg.sender || (input.length != 0 && (input.length < 4 || bytes4(input) == 0))) return false;
        bytes4 selector = bytes4(input);
        bytes memory rule = encodedPermissions(id, keccak256(abi.encodePacked(bytes1(0), target, selector)), msg.sender);
        if (rule.length == 0) {
            rule = encodedPermissions(id, keccak256(abi.encodePacked(bytes1(0), address(0), selector)), msg.sender);
        }
        if (rule.length == 0) return false;
        (uint256 cap, ParamRule[] memory conditions) = abi.decode(rule, (uint256, ParamRule[]));
        if (value > cap) return false;
        for (uint256 i; i < conditions.length; i++) {
            ParamRule memory condition = conditions[i];
            uint256 start = 4 + uint256(condition.offset);
            bytes32 actual = bytes32(input[start:start + 32]);
            if (condition.condition == ParamCondition.ONE_OF) {
                bool found;
                for (uint256 j; j < condition.params.length; j++) {
                    if (condition.params[j] == actual) found = true;
                }
                if (!found) return false;
            } else {
                bytes32 bound = condition.params[0];
                bool[6] memory matches = [actual == bound, actual > bound, actual < bound,
                    actual >= bound, actual <= bound, actual != bound];
                if (!matches[uint256(condition.condition)]) return false;
            }
        }
        return true;
    }
}
