// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SliceParams} from "../types/Inputs.sol";
import {IERC1155Upgradeable} from "@openzeppelin-upgradeable-4.8.0/interfaces/IERC1155Upgradeable.sol";
import {IERC2981Upgradeable} from "@openzeppelin-upgradeable-4.8.0/interfaces/IERC2981Upgradeable.sol";

/**
 * @title ISliceCore
 * @author jacopo.eth
 * @notice Interface for the SliceCore contract that manages slicers and ERC1155 token operations.
 * @dev This interface defines the core functionality for:
 *      - Creating new slicers (tokenized revenue sharing contracts)
 *      - Managing ERC1155 tokens that represent ownership shares
 *      - Handling controlled transfers and reslicing operations
 *      - Setting royalty configurations for secondary markets
 *      - Managing slicer controllers and transfer restrictions
 */
interface ISliceCore is IERC1155Upgradeable, IERC2981Upgradeable {
    /**
     * @notice Creates a new slicer and mints ERC1155 tokens representing ownership shares.
     * @dev Creates a slicer contract that automatically splits revenue among token holders.
     *      The slicer address is deterministically generated and stored in the contract.
     *
     * @param params Slicer configuration including:
     *        - payees: Initial token recipients with their share amounts
     *        - minimumShares: Minimum shares required for restricted operations
     *        - currencies: Accepted ERC20 tokens for payments
     *        - releaseTimelock: Timestamp when funds become withdrawable
     *        - transferTimelock: Timestamp when tokens become transferable
     *        - controller: Address with special permissions (optional)
     *        - slicerFlags: Configuration flags for the slicer
     *        - sliceCoreFlags: Configuration flags for SliceCore
     *
     * Requirements:
     * - minimumShares must be greater than 0
     * - Total minted shares must not exceed uint32 max
     * - If no controller with reslice power, total shares must meet minimum
     * - Flags must not set non-existent bits, nor the slicer flag that accepts every currency
     */
    function slice(SliceParams calldata params) external;

    /**
     * @notice Mints or burns tokens for a controlled slicer, redistributing ownership.
     * @dev Only callable by the slicer controller when reslice flag is enabled.
     *      Triggers automatic release of accumulated funds before adjusting shares.
     *
     * @param tokenId The slicer token ID to reslice
     * @param accounts Strictly ascending array of unique addresses to adjust shares for
     * @param tokensDiffs Array of share adjustments (positive to mint, negative to burn)
     *
     * Requirements:
     * - msg.sender must be the slicer controller
     * - Reslice flag must be enabled in slicer configuration
     * - Arrays must have equal length
     * - Accounts must be unique and strictly ascending
     * - Total supply remains within valid bounds
     *
     * Effects:
     * - Releases all accumulated funds for affected accounts
     * - Mints/burns tokens according to diffs
     * - Updates total supply
     * - Updates payee list on the slicer contract
     */
    function reslice(uint256 tokenId, address payable[] calldata accounts, int32[] calldata tokensDiffs) external;

    /**
     * @notice Transfers slicer tokens from one address to multiple recipients.
     * @dev Batch transfer operation with optional fund release.
     *      Controllers can transfer on behalf of any holder if transfer flag is enabled.
     *
     * @param from Source address sending the tokens
     * @param recipients Array of addresses to receive tokens
     * @param id Token ID of the slicer
     * @param amounts Array of token amounts for each recipient
     * @param release If true, triggers fund release before transfer
     *
     * Requirements:
     * - Arrays must have equal length
     * - Caller must be token owner, approved, or controller (if flags allow)
     * - Tokens must be transferable (not locked)
     * - Cannot transfer to the slicer itself (prevents payment loops)
     */
    function slicerBatchTransfer(
        address from,
        address[] memory recipients,
        uint256 id,
        uint256[] memory amounts,
        bool release
    ) external;

    /**
     * @notice Transfers tokens without triggering automatic fund release.
     * @dev Used for gas-efficient transfers when release is not needed.
     *      Warning: Sender may lose accumulated funds if not released beforehand.
     *
     * @param from Address sending the tokens
     * @param to Address receiving the tokens
     * @param id Token ID of the slicer
     * @param amount Number of tokens to transfer
     * @param data Additional data for receiver contract
     *
     * Requirements:
     * - Cannot be used with controlled slicers
     * - Caller must be owner or approved
     * - Standard transfer restrictions apply
     *
     * @custom:security Accumulated funds are not automatically released
     */
    function safeTransferFromUnreleased(address from, address to, uint256 id, uint256 amount, bytes memory data)
        external;

    /**
     * @notice Updates the controller address for a slicer.
     * @dev Controllers have special permissions based on slicer flags:
     *      - Can reslice if flag enabled
     *      - Can transfer tokens on behalf of holders if flag enabled
     *
     * @param id Token ID of the slicer
     * @param newController New controller address (can be zero address)
     *
     * Requirements:
     * - msg.sender must be current controller
     */
    function setController(uint256 id, address newController) external;

    /**
     * @notice Configures custom royalty settings for secondary market sales.
     * @dev Implements ERC2981 royalty standard for NFT marketplaces.
     *      Default royalty is 5% if not customized.
     *
     * @param tokenId Token ID of the slicer
     * @param isSlicer If true, royalties go to slicer; if false, to creator
     * @param isActive Enables or disables custom royalty
     * @param royaltyPercentage Royalty percentage (0-100, representing 0-10%)
     *
     * Requirements:
     * - msg.sender must be controller (if exists) or creator
     * - royaltyPercentage must not exceed 100 (10%)
     * - Token must exist
     */
    function setRoyalty(uint256 tokenId, bool isSlicer, bool isActive, uint256 royaltyPercentage) external;

    /**
     * @notice Returns the slicer contract address for a given token ID.
     * @param id Token ID to query
     * @return Address of the slicer contract (zero if not created)
     */
    function slicers(uint256 id) external view returns (address);

    /**
     * @notice Returns the controller address for a slicer.
     * @param id Token ID of the slicer
     * @return Controller address (zero if no controller)
     */
    function controller(uint256 id) external view returns (address);

    /**
     * @notice Returns the total supply of tokens for a slicer.
     * @param id Token ID to query
     * @return Total number of tokens in circulation
     */
    function totalSupply(uint256 id) external view returns (uint256);

    /**
     * @notice Returns the total number of slicers created.
     * @return Current token ID counter value
     */
    function supply() external view returns (uint256);

    /**
     * @notice Checks if a slicer token exists.
     * @param id Token ID to check
     * @return True if token has been created (total supply > 0)
     */
    function exists(uint256 id) external view returns (bool);

    /**
     * @notice Returns the contract owner address.
     * @return owner Address with administrative privileges
     */
    function owner() external view returns (address owner);

    /**
     * @notice Updates the base URI for token metadata.
     * @dev Only callable by contract owner.
     * @param basePath_ New base URI path (should include {id} placeholder)
     */
    function _setBasePath(string calldata basePath_) external;

    /**
     * @notice Toggles the contract pause state.
     * @dev When paused, slice creation and transfers are disabled.
     *      Only callable by contract owner.
     */
    function _togglePause() external;

    /**
     * @notice Whether a SliceCore call is in progress, during which slicer accounting may not match share balances.
     */
    function isLocked() external view returns (bool);
}
