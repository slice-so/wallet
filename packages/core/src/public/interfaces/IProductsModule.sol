// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {
    PaymentParams,
    ProductMetadataParams,
    ProductParams,
    ProductTypeActionParams,
    ProductTypePricingStrategyParams,
    PurchaseParams,
    StoreConfigParams,
    VariantMetadataParams,
    VariantParams
} from "../types/Inputs.sol";
import {Price, Prices, ProductLineItem} from "../types.sol";

/**
 * @title IProductsModule
 * @author jacopo.eth
 * @notice Interface for the ProductsModule contract that manages products and purchases in the Slice protocol.
 * @dev This interface defines the core marketplace functionality for the Slice protocol, enabling:
 *      - Product and variant management
 *      - Multiple pricing strategies (fixed, dynamic, external)
 *      - Purchase processing in ETH and ERC20 tokens
 *      - Inventory and purchase limit management
 *      - External action execution on purchase
 *      - Product hierarchies with subproducts
 *      - Categories and product types for organization
 *      - Referral fee configuration
 */
interface IProductsModule {
    /// ===========================
    /// === Product Management ====
    /// ===========================
    /**
     * @notice Adds a product to a Slicer with optional variants.
     * @dev Creates a new product listing for a slicer. The product can have multiple variants
     *      (e.g., different sizes, colors, or configurations) each with their own pricing and inventory.
     *      Only allowed payees of the slicer can add products.
     *
     * @param slicerId ID of the slicer to add a product to
     * @param productParams Product configuration including pricing, metadata, stock, and external actions
     * @param variants Array of variant configurations, each with unique pricing and properties
     * @return productId ID of the created product
     *
     * Requirements:
     * - sender must be Role.PRODUCT_MANAGER
     * - Category ID must exist if specified
     * - Product type ID must exist if specified
     * - Referral fee must be <= 100% (10000 basis points)
     */
    function addProduct(uint256 slicerId, ProductParams memory productParams, VariantParams[] memory variants)
        external
        returns (uint256 productId);

    /**
     * @notice Updates an existing product's configuration and variants.
     * @dev Allows product owners to modify all aspects of a product including:
     *      - Pricing (fixed, dynamic, or external)
     *      - Stock levels and availability
     *      - Metadata and purchase instructions
     *      - Categories and product types
     *      - Variants with individual pricing/stock
     *      - External actions executed on purchase
     *
     * @param slicerId ID of the slicer containing the product
     * @param productId ID of the product to edit
     * @param productParams Updated product configuration
     * @param variants Updated variant configurations (replaces existing variants)
     *
     * Requirements:
     * - sender must be Role.PRODUCT_MANAGER
     * - Product must exist (have a creator address)
     * - Category/product type must exist if changed
     * - Can't be called during a purchase
     */
    function editProduct(
        uint256 slicerId,
        uint256 productId,
        ProductParams memory productParams,
        VariantParams[] memory variants
    ) external;

    /**
     * @notice Updates product and variant metadata without touching management fields.
     * @dev Allows content-oriented roles to update product metadata and buyer-facing purchase data.
     *      Product managers and admins may also use this entrypoint.
     *
     * @param slicerId ID of the slicer containing the product
     * @param productId ID of the product to edit
     * @param productMetadataParams Updated product metadata configuration
     * @param variants Updated variant metadata configurations
     *
     * Requirements:
     * - sender must be Role.CONTENT_MANAGER, Role.PRODUCT_MANAGER, or Role.ADMIN
     * - Product must exist (have a creator address)
     */
    function editProductMetadata(
        uint256 slicerId,
        uint256 productId,
        ProductMetadataParams memory productMetadataParams,
        VariantMetadataParams[] memory variants
    ) external;

    /**
     * @notice Removes a product from sale.
     * @dev Soft deletes the product by clearing key fields while preserving purchase history.
     *      Purchase data and records are retained for buyers who already purchased.
     *      This ensures buyers can still validate their purchases.
     *
     * @param slicerId ID of the slicer containing the product
     * @param productId ID of the product to remove
     *
     * Requirements:
     * - sender must be Role.PRODUCT_MANAGER
     * - Product must exist
     * - Can't be called during a purchase
     *
     * Effects:
     * - Clears: categoryId, productTypeId, stockUnits, creator, metadata
     * - Preserves: purchases, purchaseData (for validation)
     */
    function removeProduct(uint256 slicerId, uint256 productId) external;

    /// ===========================
    /// ====== Product price ======
    /// ===========================

    /**
     * @notice Calculates the base price for a product/variant without action costs.
     * @dev Returns the base price before any action costs are added.
     *      Handles multiple pricing strategies:
     *      - Fixed pricing: Direct amount in currency
     *      - Dynamic ETH pricing: USD6 converted to ETH via Uniswap TWAP
     *      - Dynamic ERC20 pricing: ETH wei converted to the token, optionally inheriting the ETH configuration
     *
     * @param slicerId ID of the slicer containing the product
     * @param productId ID of the product
     * @param variantId ID of the variant (0 for base product)
     * @param currency Token address for payment (address(0) for ETH)
     * @param quantity Number of units to calculate price for
     * @return amount Base price in selected currency
     */
    function basePrice(uint256 slicerId, uint256 productId, uint256 variantId, address currency, uint256 quantity)
        external
        view
        returns (uint256 amount);

    /**
     * @notice Calculates the total and individual prices for a list of `productLineItems`.
     *
     * @param slicerId ID of the slicer containing the products
     * @param currency Token address for payment (address(0) for ETH)
     * @param buyer Address of the purchaser
     * @param productLineItems Array of products to calculate the price for
     * @param pricingData Optional data passed by the buyer to pricing hooks, one element per line in each call
     * @return totalPrice Total price (includes action costs, excluding subproducts)
     * @return productPrices Prices breakdown for each `productLineItems`
     */
    function productPrice(
        uint256 slicerId,
        address currency,
        address buyer,
        ProductLineItem[] memory productLineItems,
        bytes[] memory pricingData
    ) external view returns (Price memory totalPrice, Prices[] memory productPrices);

    /**
     * @notice Calculates the total and individual prices for a list of `productLineItems`, including platform splits.
     *
     * @param slicerId ID of the slicer containing the products
     * @param currency Token address for payment (address(0) for ETH)
     * @param buyer Address of the purchaser
     * @param referrer Address of the referrer (if applicable)
     * @param platform Address of the platform processing the purchase (if applicable)
     * @param productLineItems Array of products to calculate the price for
     * @param pricingData Optional data passed by the buyer to pricing hooks, one element per line in each call
     * @return totalPrice Total price (includes action costs, excluding subproducts)
     * @return productPrices Prices breakdown for each `productLineItems`
     */
    function productPrice(
        uint256 slicerId,
        address currency,
        address buyer,
        address referrer,
        address platform,
        ProductLineItem[] memory productLineItems,
        bytes[] memory pricingData
    ) external view returns (Price memory totalPrice, Prices[] memory productPrices);

    /// ===========================
    /// ========= Payment =========
    /// ===========================

    /**
     * @notice Purchases multiple products using standard ERC20 allowances.
     * @dev Main entry point for purchasing products. Handles:
     *      - Multiple products in a single transaction
     *      - Mixed currency payments (ETH + ERC20)
     *      - Automatic subproduct purchases
     *      - Referral fee distribution
     *      - External action execution
     *      - Payments (shipping, tax, etc.)
     *
     * @param buyer Address receiving the products
     * @param purchases Array of products to purchase with quantities
     * @param paymentParams Additional payments to be made (e.g., shipping, tax)
     * @param referrer Address to receive referral fees (if applicable)
     * @param platform Address of the platform processing the purchase (if applicable)
     * @param orderData Order notes and metadata
     *
     * Payment handling:
     * - Slicer recipients (paymentParams.recipient == address(0)): Direct transfer
     * - External recipients: Routed through FundsModule with protocol fees
     *
     * Requirements:
     * - msg.value must cover all ETH costs
     * - Payer must have approved sufficient ERC20 tokens
     * - Store must be open
     * - Products must be in stock
     */
    function buy(
        address buyer,
        PurchaseParams[] memory purchases,
        PaymentParams[] memory paymentParams,
        address referrer,
        address platform,
        bytes[] memory orderData
    ) external payable;

    /**
     * @notice Makes payments using standard ERC20 allowances.
     * @dev Variant of the buy function without products.
     *
     * @param buyer Address receiving the products
     * @param paymentParams Additional costs to be paid (e.g., shipping, tax)
     * @param orderData Order notes and metadata
     */
    function pay(address buyer, PaymentParams[] memory paymentParams, bytes[] memory orderData) external payable;

    /// ===========================
    /// ==== Store Management =====
    /// ===========================

    /**
     * @notice Configures store settings for a slicer.
     * @dev Allows toggling store availability and setting referral fees.
     *      When a store is closed, no products can be purchased.
     *
     * @param slicerId ID of the slicer to configure
     * @param params Configuration parameters:
     *        - isClosed: true to close store, false to open
     *        - referralFeeStore: Default referral fee in basis points (max 10000)
     *        - slicerActions: Action hooks of the store, run once per purchase
     *        - slicerPricingStrategies: Pricing hooks of the store
     *
     * Requirements:
     * - msg.sender must be an admin or store manager of the slicer
     * - referralFeeStore must be <= 10000 (100%)
     * - Can't be called during a purchase
     */
    function setStoreConfig(uint256 slicerId, StoreConfigParams memory params) external;

    /**
     * @notice Attaches actions and pricing strategies to product types.
     * @dev Product types that aren't listed keep theirs. A hook's own settings are configured on the hook.
     *
     * @param slicerId ID of the slicer
     * @param productTypeActions Actions of each product type to update
     * @param productTypePricingStrategies Pricing strategies of each product type to update
     *
     * Requirements:
     * - msg.sender must be an admin or product manager of the slicer
     * - Product type ids must not be 0, the id of products without a type
     * - Can't be called during a purchase
     */
    function setProductTypeHooks(
        uint256 slicerId,
        ProductTypeActionParams[] memory productTypeActions,
        ProductTypePricingStrategyParams[] memory productTypePricingStrategies
    ) external;

    /// ===========================
    /// ======== Category =========
    /// ===========================

    function categories(uint256 categoryId) external view returns (string memory name, uint16 parentCategoryId);

    function productTypes(uint256 slicerId, uint256 productTypeId) external view returns (string memory name);

    /**
     * @notice Sets or updates a product type for a slicer.
     * @dev Product types provide slicer-specific categorization.
     *      Each slicer can define its own product types for organization.
     *
     * @param slicerId ID of the slicer defining the product type
     * @param productTypeId Unique identifier within the slicer, from 1 through uint16 max
     * @param name Human-readable product type name
     *
     * Requirements:
     * - msg.sender must be an admin or product manager of the slicer
     */
    function setProductType(uint256 slicerId, uint16 productTypeId, string memory name) external;

    /**
     * @notice Sets or updates a product category.
     * @dev Categories provide hierarchical organization for products.
     *      Used for filtering, discovery, and pricing strategies.
     *
     * @param categoryId Unique identifier for the category
     * @param parentCategoryId Parent category for hierarchy (0 for root)
     * @param name Human-readable category name
     *
     * Requirements:
     * - Only contract owner can set categories
     * - Parent category must exist if specified
     */
    function _setCategory(uint256 categoryId, uint16 parentCategoryId, string memory name) external;

    /// ===========================
    /// ========== Views ==========
    /// ===========================

    /**
     * @notice Validates and returns purchase history for an account.
     * @dev Used to gate access or verify ownership of digital products.
     *      Returns both product-level and variant-level purchase data.
     *      External contracts can use this to implement token-gated features.
     *
     * @param account Address to check purchases for
     * @param slicerId ID of the slicer containing the product
     * @param productId ID of the product
     * @param variantId ID of the variant (0 to check base product only)
     *
     * @return purchasedUnits Total units purchased for the specified variant
     * @return purchaseData Custom data for the buyer for the specified variant
     */
    function getPurchases(address account, uint256 slicerId, uint256 productId, uint256 variantId)
        external
        view
        returns (uint256 purchasedUnits, bytes memory purchaseData);

    /**
     * @notice Returns inventory information for a product or variant.
     * @dev Checks stock at variant level first, falls back to product level.
     *      Infinite products have unlimited stock.
     *
     * @param slicerId ID of the slicer containing the product
     * @param productId ID of the product
     * @param variantId ID of the variant (0 for base product)
     *
     * @return units Number of units available for purchase
     * @return isInfinite True if product has unlimited stock
     */
    function stockUnits(uint256 slicerId, uint256 productId, uint256 variantId)
        external
        view
        returns (uint32 units, bool isInfinite);

    /**
     * @notice Returns the category and product type for a product.
     * @dev Used for filtering, discovery, and pricing strategies.
     *
     * @param slicerId ID of the slicer containing the product
     * @param productId ID of the product
     *
     * @return categoryId Category ID
     * @return productTypeId Product type ID
     */
    function productCategory(uint256 slicerId, uint256 productId)
        external
        view
        returns (uint16 categoryId, uint16 productTypeId);

    /**
     * @notice Validates that a product exists by checking for a valid creator.
     * @dev Products are considered to exist if they have a non-zero creator address.
     *      This check is used before any product operations to ensure the product was properly initialized.
     * @param slicerId ID of the slicer containing the product
     * @param productId ID of the product
     * @custom:throws InexistentProduct if product has no creator (address(0))
     */
    function productExists(uint256 slicerId, uint256 productId) external view;

    /**
     * @notice Checks if an account has a role.
     * @param slicerId ID of the slicer containing the product
     * @param rolesMask Role to check
     * @param account Account to check
     * @return Whether the account has the roles
     */
    function hasRoles(uint256 slicerId, bytes32 rolesMask, address account) external view returns (bool);

    /**
     * @notice Checks if an account has a role.
     * @param slicerId ID of the slicer containing the product
     * @param rolesMask Role to check
     * @param account Account to check
     *
     * Reverts with an {NotAuthorized} error if the account does not have the role.
     */
    function checkRoles(uint256 slicerId, bytes32 rolesMask, address account) external view;

    function owner() external view returns (address owner);

    /**
     * @notice Toggles the contract pause state.
     * @dev When paused, purchases are disabled.
     *      Only callable by contract owner.
     */
    function _togglePause() external;
}
