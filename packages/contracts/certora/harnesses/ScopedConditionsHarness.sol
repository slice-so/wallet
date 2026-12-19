// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ScopedCallPolicyHarness} from "./ScopedCallPolicyHarness.sol";
import {ParamCondition, ParamRule} from "../../src/policies/ScopedCallPolicy.sol";

contract ScopedConditionsHarness is ScopedCallPolicyHarness {
    // Model one installed key. Both checks read the same cap and condition.
    bytes32 private installedId;
    bytes32 private installedKey;
    address private account;
    uint256 private cap;
    ParamCondition private comparison;
    uint64 private offset;
    uint8 private count;
    bytes32 private first;
    bytes32 private second;

    function lookup(bytes32 id, bytes32 key, address owner) external view returns (bytes memory) {
        if (id != installedId || key != installedKey || owner != account) return "";
        require(comparison == ParamCondition.ONE_OF ? count <= 2 : count == 1);
        bytes32[] memory operands = new bytes32[](count);
        if (count > 0) operands[0] = first;
        if (count > 1) operands[1] = second;
        ParamRule[] memory conditions = new ParamRule[](1);
        conditions[0] = ParamRule(comparison, offset, operands);
        return abi.encode(cap, conditions);
    }
}
