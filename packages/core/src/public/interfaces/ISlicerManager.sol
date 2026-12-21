// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SliceParams} from "../types/Inputs.sol";

interface ISlicerManager {
    /**
     * @notice Get the current slicer implementation address.
     * @return The implementation contract address
     */
    function implementation() external view returns (address);

    /**
     * @notice Create and initialize a new slicer beacon proxy.
     * @param creator Address creating the slicer
     * @param id Token ID for the new slicer
     * @param params Slicer configuration parameters
     * @return Address of the deployed slicer proxy
     * @dev Only callable by SliceCore
     */
    function _createSlicer(address creator, uint256 id, SliceParams calldata params) external returns (address);

    /**
     * @notice Upgrade all slicer proxies to a new implementation.
     * @param newLogicImpl Address of the new implementation contract
     * @dev Only callable by owner
     */
    function _upgradeSlicers(address newLogicImpl) external;

    /**
     * @notice Get the owner of the SlicerManager.
     * @return owner The owner address
     */
    function owner() external view returns (address owner);
}
