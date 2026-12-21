// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {
    IERC1155ReceiverUpgradeable
} from "@openzeppelin-upgradeable-4.8.0/token/ERC1155/IERC1155ReceiverUpgradeable.sol";

interface ISlicer is IERC1155ReceiverUpgradeable {
    /// =====================================
    /// ========= Fund Management ===========
    /// =====================================
    /**
     * @notice Release accumulated funds for an account.
     * @param account Address to release funds for
     * @param currency Currency address (address(0) for ETH)
     * @param withdraw Whether to trigger immediate withdrawal from FundsModule
     */
    function release(address account, address currency, bool withdraw) external;

    /**
     * @notice Batch release funds for multiple accounts.
     * @param accounts Array of addresses to release funds for
     * @param currency Currency address (address(0) for ETH)
     * @param withdraw Whether to trigger immediate withdrawal from FundsModule
     */
    function batchReleaseAccounts(address[] memory accounts, address currency, bool withdraw) external;

    /**
     * @notice Calculate unreleased funds for an account.
     * @param account Address to check
     * @param currency Currency address (address(0) for ETH)
     * @return unreleasedAmount Amount available to release
     */
    function unreleased(address account, address currency) external view returns (uint256 unreleasedAmount);

    /**
     * @notice Get the fee rate for this slicer.
     * @return fee Fee rate in basis points (1/1000)
     */
    function getFee() external view returns (uint256 fee);

    /**
     * @notice Get fee rate for a specific account.
     * @param account Address to check fee for
     * @return fee Fee rate in basis points (0 for slicers)
     */
    function getFeeForAccount(address account) external view returns (uint256 fee);

    /// =====================================
    /// ========= Slicer Info Views =========
    /// =====================================

    /**
     * @notice Get the slicer's token ID.
     * @return The slicer's token ID
     */
    function slicerId() external view returns (uint128);

    /**
     * @notice Get the slicer's creator.
     * @return The address of the slicer creator
     */
    function creator() external view returns (address);

    /**
     * @notice Get comprehensive slicer information.
     * @return tokenId The slicer's token ID
     * @return minimumShares Minimum shares required for restricted features
     * @return creator Address of the slicer creator
     * @return acceptsAllCurrencies Whether slicer accepts any currency
     * @return currencies Array of accepted currency addresses
     */
    function slicerInfo()
        external
        view
        returns (
            uint256 tokenId,
            uint256 minimumShares,
            address creator,
            bool acceptsAllCurrencies,
            address[] memory currencies
        );

    /**
     * @notice Check if a currency is accepted by the slicer.
     * @param currency Currency address to check
     * @return Whether the currency is accepted
     */
    function acceptsCurrency(address currency) external view returns (bool);

    /// =====================================
    /// ====== SliceCore Functions ==========
    /// =====================================

    /**
     * @notice Update payee balances during token transfer.
     * @param sender Address transferring tokens
     * @param receiver Address receiving tokens
     * @param toRelease Whether to release funds during transfer
     * @param senderShares Sender's share balance before transfer
     * @param transferredShares Number of shares being transferred
     * @dev Only callable by SliceCore
     */
    function _updatePayees(
        address payable sender,
        address receiver,
        bool toRelease,
        uint256 senderShares,
        uint256 transferredShares
    ) external;

    /**
     * @notice Update payee balances during reslice.
     * @param accounts Array of accounts being resliced
     * @param tokensDiffs Array of share adjustments per account
     * @param totalSupply New total supply after reslice
     * @dev Only callable by SliceCore
     */
    function _updatePayeesReslice(address payable[] memory accounts, int32[] memory tokensDiffs, uint32 totalSupply)
        external;

    /**
     * @notice Register or unregister a child slicer.
     * @param id Slicer ID to register/unregister
     * @param addChildSlicerMode True to add, false to remove
     * @dev Prevents circular payment loops. Only callable by SliceCore.
     */
    function _setChildSlicer(uint256 id, bool addChildSlicerMode) external;

    /**
     * @notice Set the total shares for the slicer.
     * @param totalShares New total share count
     * @dev Only callable by SliceCore
     */
    function _setTotalShares(uint256 totalShares) external;

    /// =====================================
    /// ====== Configuration Functions ======
    /// =====================================

    /**
     * @notice Add accepted currencies to the slicer.
     * @param currencies Array of currency addresses to add
     * @dev Requires controller or payee authorization
     */
    function _addCurrencies(address[] memory currencies) external;

    /**
     * @notice Set custom fee configuration.
     * @param customFeeActive Whether custom fee is active
     * @param customFee Fee rate in basis points (max 1000)
     * @dev Only callable by SliceCore owner
     */
    function _setCustomFee(bool customFeeActive, uint256 customFee) external;

    /// =====================================
    /// ===== Cross-Module Functions ========
    /// =====================================

    /**
     * @notice Release funds with known share balance.
     * @param account Address to release funds for
     * @param currency Currency address (address(0) for ETH)
     * @param accountSlices Account's share balance
     * @dev Only callable by SliceCore
     */
    function _releaseFromSliceCore(address account, address currency, uint256 accountSlices) external;

    /**
     * @notice Release funds for batch processing by FundsModule.
     * @param account Address to release funds for
     * @param currency Currency address (address(0) for ETH)
     * @return amount Total amount released
     * @return protocolPayment Protocol fee amount
     * @return creatorAddress Address credited with the creator fee
     * @return creatorPayment Creator fee amount
     * @dev Only callable by FundsModule
     */
    function _releaseFromFundsModule(address account, address currency)
        external
        returns (uint256 amount, uint256 protocolPayment, address creatorAddress, uint256 creatorPayment);

    /// =====================================
    /// ====== Role Management ==============
    /// =====================================

    /**
     * @notice Get the roles for an account.
     * @param account Account to get roles for
     * @return rolesBitmask The roles bitmask for the account
     */
    function roles(address account) external view returns (bytes32 rolesBitmask);

    /**
     * @notice Check if an account has a role.
     * @param rolesMask Roles to check
     * @param account Account to check
     * @return Whether the account has the role
     */
    function hasRoles(bytes32 rolesMask, address account) external view returns (bool);

    /**
     * @notice Check if an account has a role.
     * @param rolesMask Roles to check
     * @param account Account to check
     *
     * Reverts with an {NotAuthorized} error if the account does not have the role.
     */
    function checkRoles(bytes32 rolesMask, address account) external view;

    /**
     * @notice Grants roles to an account.
     * @dev Adds the specified roles to the account's existing roles using bitwise OR.
     *      Requires the caller to have ADMIN role or be a super admin.
     * @param rolesMask Bitmask of roles to grant (can grant multiple roles at once)
     * @param account The account to grant roles to
     *
     * Requirements:
     * - The caller must have ADMIN role or be a super admin
     *
     * Emits a {RolesGranted} event if roles were actually granted.
     */
    function grantRoles(bytes32 rolesMask, address account) external;

    /**
     * @notice Revokes roles from an account.
     * @dev Removes the specified roles from the account's existing roles using bitwise AND NOT.
     *      Requires the caller to have ADMIN role or be a super admin.
     * @param rolesMask Bitmask of roles to revoke (can revoke multiple roles at once)
     * @param account The account to revoke roles from
     *
     * Requirements:
     * - The caller must have ADMIN role or be a super admin
     *
     * Emits a {RolesRevoked} event if roles were actually revoked.
     */
    function revokeRoles(bytes32 rolesMask, address account) external;

    /**
     * @notice Sets the exact roles for an account, replacing all existing roles.
     * @dev This is an atomic operation that replaces the entire role set.
     *      Useful for role migrations or complete permission resets.
     * @param rolesMask The new complete roles bitmask (replaces all existing roles)
     * @param account The account to update
     *
     * Requirements:
     * - The caller must have ADMIN role or be a super admin
     *
     * Emits {RolesRevoked} for removed roles and {RolesGranted} for added roles.
     */
    function setRoles(bytes32 rolesMask, address account) external;

    /**
     * @notice Allows an account to voluntarily renounce their own roles.
     * @dev Unlike revokeRoles, this doesn't require ADMIN permission as accounts
     *      can always renounce their own roles.
     * @param rolesMask Bitmask of roles to renounce
     *
     * Emits a {RolesRevoked} event if roles were actually renounced.
     */
    function renounceRoles(bytes32 rolesMask) external;

    /**
     * @notice Check if an address can access restricted features.
     * @param account Address to check
     * @return Whether the account is allowed
     */
    function isAccountSuperAdmin(address account) external view returns (bool);

    /**
     * @notice Checks if `targetId` is a descendant in this slicer's children tree.
     * @param targetId Slicer ID to search for
     * @return True if targetId is found among descendants
     * @dev Used to prevent transitive payment loops (e.g. A→B→C→A).
     */
    function hasDescendant(uint256 targetId) external view returns (bool);
}
