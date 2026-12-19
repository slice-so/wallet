// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {
    Erc6492BootstrapFactory,
    IKernelFactoryDeploy,
    KernelInstall
} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {requestChunk} from "./BootstrapAccount.sol";

contract Erc6492BootstrapFactoryHarness is Erc6492BootstrapFactory {
    function chunk(bytes calldata input, uint256 i, bool deploymentCall) external pure returns (bytes32) {
        return requestChunk(input, i, deploymentCall);
    }

    // Reuse the same calldataarg as deploy. Preserve padding, offsets and trailing bytes.
    function deployment(KernelInstall[] calldata, uint256) external payable returns (bytes memory) {
        return msg.data;
    }

    function preparation(KernelInstall[] calldata packages, uint256 nonce, bytes calldata data)
        external
        pure
        returns (bytes memory, bytes memory)
    {
        return (abi.encodeCall(IKernelFactoryDeploy.deploy, (packages, nonce)), data);
    }
}
