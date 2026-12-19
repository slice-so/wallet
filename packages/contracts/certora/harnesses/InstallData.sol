// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

abstract contract InstallData {
    // All four module entrypoints read the same permission prefix before the payload.
    function installId(bytes calldata data) external pure returns (bytes32) {
        return bytes32(data[:32]);
    }
}
