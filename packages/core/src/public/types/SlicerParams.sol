// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ISlicer} from "../interfaces/ISlicer.sol";

/**
 * @notice Parameters for initializing or configuring a slicer instance.
 * @param slicer The ISlicer contract instance.
 * @param controller Address of the slicer controller.
 * @param transferTimelock The timestamp when the slicer becomes transferable.
 * @param totalSupply Total supply of slices.
 * @param royaltyPercentage Percentage of royalty to claim (up to 100, corresponding to 10%).
 * @param flags Bit flags for slicer configuration (see below for order).
 *        [isCustomRoyaltyActive, isRoyaltyReceiverSlicer, isResliceAllowed, isControlledTransferAllowed]
 * @param FREE_SLOT_1 Reserved for future use.
 * @param transferAllowlist Mapping from address to permission to transfer slices during transferTimelock period.
 */
struct SlicerParams {
    ISlicer slicer;
    address controller;
    uint40 transferTimelock;
    uint32 totalSupply;
    uint8 royaltyPercentage;
    uint8 flags;
    uint8 FREE_SLOT_1;
    mapping(address => bool) transferAllowlist;
}
