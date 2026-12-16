// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {AccountOwners} from "../../src/base/AccountOwners.sol";

/// @dev What Kernel's fallback does with an account's `accountOwners`, for contracts that stand for an account where a
///      test needs no Kernel: the validator's code, run on the caller's own storage. Any other call reverts.
library AccountRoute {
    function run(address validator) internal {
        require(msg.sig == AccountOwners.accountOwners.selector, "no such function");
        (bool ok, bytes memory answer) = validator.delegatecall(msg.data);
        assembly ("memory-safe") {
            if iszero(ok) { revert(add(answer, 0x20), mload(answer)) }
            return(add(answer, 0x20), mload(answer))
        }
    }
}

/// @dev An account that keeps `validator`'s owners, and nothing else.
contract OwnersAccount {
    address private immutable VALIDATOR;

    constructor(address validator) {
        VALIDATOR = validator;
    }

    receive() external payable {}

    fallback() external payable {
        AccountRoute.run(VALIDATOR);
    }
}
