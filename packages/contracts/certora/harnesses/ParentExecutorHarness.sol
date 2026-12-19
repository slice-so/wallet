// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ParentExecutor} from "../../src/executors/ParentExecutor.sol";

contract ParentExecutorHarness is ParentExecutor {
    function requested(bytes calldata data) external pure returns (address, uint256) {
        return abi.decode(data, (address, uint256));
    }

    function chain() external view returns (uint256) {
        return block.chainid;
    }
}
