// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SlicerRegistryHook} from "../../src/hooks/SlicerRegistryHook.sol";

contract SlicerRegistryHookHarness is SlicerRegistryHook {
    function permission(bytes calldata data) external pure returns (bytes32) {
        return bytes32(data[:32]);
    }
}
