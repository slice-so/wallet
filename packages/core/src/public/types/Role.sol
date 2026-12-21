// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/**
 * @title Role
 * @notice Enum representing the permission roles in the Slice protocol.
 * @dev Each role corresponds to a specific bit position in the roles bitmask.
 *      Roles are designed to provide granular access control for different protocol operations.
 *
 * @dev - SLICE            Internal protocol role for system-level operations. Used by the protocol
 *                         itself for privileged operations that should not be accessible to regular
 *                         users.
 *                         Bit position: 0
 *
 *      - ADMIN            Administrator role with full permissions. Can grant/revoke other roles,
 *                         manage all aspects of the slicer, and override most restrictions.
 *                         Bit position: 1
 *
 *      - STORE_MANAGER    Store management role. Can open/close the store and configure
 *                         store-level settings like referral fees and the store's own
 *                         pricing and actions.
 *                         Bit position: 2
 *
 *      - PRODUCT_MANAGER  Product management role. Can add, edit, and remove products,
 *                         configure pricing, manage inventory, set product actions, and manage
 *                         product types with their actions and pricing.
 *                         Bit position: 3
 *
 *      - ORDERS_MANAGER   Orders management role. Can view and manage orders, refunds, and
 *                         cancellations.
 *                         Bit position: 4
 *
 *      - CONTENT_MANAGER  Content management role. Can edit content and images related to the
 *                         store and products.
 *                         Bit position: 5
 *
 *      - POS_OPERATOR     POS Terminal operator role. Can operate the POS terminal, view orders
 *                         and manage POS terminal settings.
 *                         Bit position: 6
 */

enum Role {
    SLICE,
    ADMIN,
    STORE_MANAGER,
    PRODUCT_MANAGER,
    ORDERS_MANAGER,
    CONTENT_MANAGER,
    POS_OPERATOR
    // TODO: Add:
    // FULFILLMENT_MANAGER
    // LOCATION_MANAGER
}

/**
 * @title RoleData
 * @notice Storage structure for an account's role assignments.
 * @dev Uses a bitmap approach where each bit represents a different role,
 *      enabling efficient storage and checks for multiple roles.
 *
 * @param rolesBitmask A bytes32 value where each bit position corresponds to a Role enum value.
 *                     If bit N is set to 1, the account has the role at position N.
 *                     This allows storing up to 256 different roles in a single storage slot,
 *                     though currently only 7 roles are defined (positions 0-6).
 *
 * Example:
 * - rolesBitmask = 0x06 (binary: 110) means the account has ADMIN (bit 1) and STORE_MANAGER (bit 2) roles
 * - rolesBitmask = 0x08 (binary: 1000) means the account only has PRODUCT_MANAGER (bit 3) role
 */
struct RoleData {
    bytes32 rolesBitmask;
}
