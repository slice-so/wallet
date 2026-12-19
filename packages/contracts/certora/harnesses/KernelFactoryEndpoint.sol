// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IKernelFactoryDeploy, KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {BootstrapAccount} from "./BootstrapAccount.sol";

// Use the same recorder for the typed deployment as for raw calldata.
contract KernelFactoryEndpoint is BootstrapAccount, IKernelFactoryDeploy {
    function deploy(KernelInstall[] calldata, uint256) external payable returns (address) {
        _respond();
    }
}
