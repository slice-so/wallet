// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {WeightedValidator} from "../../src/validators/WeightedValidator.sol";

contract WeightedValidatorHarness is WeightedValidator {
    // Look up a single address in the supplied arrays, independently of the linked list.
    function requested(bytes calldata data, address probe) external pure returns (uint24 weight, uint24 threshold) {
        (address[] memory ids, uint24[] memory weights, uint24 t,) =
            abi.decode(data, (address[], uint24[], uint24, bytes32));
        for (uint256 i; i < ids.length; ++i) {
            if (ids[i] == probe) weight = weights[i];
        }
        return (weight, t);
    }

    function payloadHash(bytes calldata data) external pure returns (bytes32) {
        return keccak256(data);
    }

    function nextHash(bytes32 previous, bytes32 callHash) external pure returns (bytes32) {
        return keccak256(abi.encode(previous, callHash));
    }

    function changeHash(uint8 action, address owner, uint24 amount) external pure returns (bytes32) {
        if (action == 0) return keccak256(abi.encodeCall(WeightedValidator.addOwner, (owner, amount)));
        if (action == 1) return keccak256(abi.encodeCall(WeightedValidator.removeOwner, (owner)));
        if (action == 2) return keccak256(abi.encodeCall(WeightedValidator.setWeight, (owner, amount)));
        return keccak256(abi.encodeCall(WeightedValidator.setThreshold, (amount)));
    }
}
