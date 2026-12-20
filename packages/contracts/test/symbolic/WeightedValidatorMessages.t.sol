// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {WeightedValidatorFixture} from "./WeightedValidator.t.sol";
import {MODULE_TYPE_VALIDATOR} from "src/kernel-7579-plugins/src/types/Constants.sol";

/// @custom:halmos --loop 4
contract WeightedValidatorMessagesSymbolic is WeightedValidatorFixture {
    // C and A each weigh four. Repeating C must not substitute for A.
    function check_messagePrefix(bytes32 hash) public {
        install(4, 3, 7);
        callAs(ACCOUNT, abi.encodeCall(v.addOwner, (id(C), 4)), 0);
        callAs(ACCOUNT, abi.encodeCall(v.setThreshold, (9)), 0);
        bytes32 digest = message(hash, installHash(ACCOUNT));
        bytes memory c = approval(C, digest);
        bytes memory b = approval(B, digest);
        expectMessage(hash, bytes.concat(c, c, b), false);
        expectMessage(hash, bytes.concat(c, approval(A, digest), b), true);
    }

    function check_moduleType(uint8 moduleType) public view {
        bytes memory result = read(abi.encodeCall(v.isModuleType, (moduleType)), 32);
        assert(uint256(bytes32(result)) == (moduleType == MODULE_TYPE_VALIDATOR ? 1 : 0));
    }

    function reach_moduleType(uint8 moduleType) public view {
        check_moduleType(moduleType);
        assert(false);
    }
}
