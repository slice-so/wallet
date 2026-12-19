// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {GasPolicy} from "../../src/policies/GasPolicy.sol";

contract GasPolicyHarness is GasPolicy {
    function installId(bytes calldata data) external pure returns (bytes32) {
        return bytes32(data[:32]);
    }

    // Decode the 52-byte paymaster prefix independently of UserOperationLib.
    function sponsorship(bytes calldata data) external pure returns (address, uint128, uint128) {
        if (data.length < 52) return (address(0), 0, 0);
        return (address(bytes20(data)), uint128(bytes16(data[20:36])), uint128(bytes16(data[36:52])));
    }
}
