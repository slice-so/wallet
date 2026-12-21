// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/**
 * @title Action
 * @notice Defines an external action to execute during product purchase.
 * @dev Enables products to trigger custom logic like NFT transfers, access control,
 *      or integration with external systems. Supports both direct calls and deposits.
 * @dev when isPaymentRelative is false the payment is always in ETH, when true it's either ETH or the checkout currency
 *
 * @param value Payment amount for the external action:
 *              - Absolute mode: Fixed amount in `absoluteBaseToken` units
 *              - Relative mode: Basis points (1/10000) of product price
 * @param hookAddress Target contract or recipient address
 * @param version Version of the action to execute on purchase.
 * @param actionType Type of the action to execute:
 *                  - HOOK: Call to an external contract
 *                  - SEND_TO_ADDRESS: Direct deposit to an address
 * @param isPaymentRelative If true, the payment is relative to the base product price
 * @param absoluteBaseToken Token to use as base for the value for the absolute payment. Ignored when isPaymentRelative is true
 */
struct Action {
    uint256 value;
    address hookAddress;
    uint8 version;
    ActionType actionType;
    bool isPaymentRelative;
    uint72 EMPTY_SLOT;
    address absoluteBaseToken;
}

/**
 * @title SlicerAction
 * @notice Defines an external action to execute during product purchase.
 * @dev Enables products to trigger custom logic like NFT transfers, access control,
 *      or integration with external systems. Does not support payments.
 *
 * @param hookAddress Target contract or recipient address
 * @param version Version of the action to execute on purchase.
 */
struct SlicerAction {
    address hookAddress;
    uint8 version;
}

/**
 * @title ActionType
 * @notice The type of action to execute.
 * @dev - HOOK: Call to an external contract
 *      - SEND_TO_ADDRESS: Direct deposit to an address
 */
enum ActionType {
    HOOK,
    SEND_TO_ADDRESS
}

/**
 * @title ActionStorage
 * @notice The single action of products written before the June 2026 upgrade: a V0 hook call, or a deposit to
 *         `hookAddress` when there's no exec signature.
 * @dev No longer read. A product that still has one reverts at checkout until its merchant re-sets it. Kept for the
 *      storage layout.
 */
struct ActionStorage {
    bytes DEPRECATED_SLICER_DATA;
    uint256 value;
    address hookAddress;
    bytes4 DEPRECATED_CHECK_SIGNATURE;
    bytes4 DEPRECATED_EXEC_SIGNATURE;
}
