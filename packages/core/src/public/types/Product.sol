// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Action, ActionStorage} from "./Action.sol";
import {PricingStrategy} from "./PricingStrategy.sol";
import {SubSlicerProduct} from "./SubSlicerProduct.sol";
import {ProductPrice} from "./ProductPrice.sol";
import {Purchases} from "./Purchases.sol";
import {Variant} from "./Variant.sol";

/**
 * @title Product
 * @notice Core data structure representing a product in the Slice marketplace.
 * @dev Products are the primary selling unit in Slice protocol. They support:
 *      - Multiple pricing strategies (fixed, dynamic via Uniswap, external contracts)
 *      - Variants for different product configurations
 *      - Hierarchical subproducts
 *      - Custom external actions on purchase
 *      - Inventory management and purchase limits
 *
 * @param purchases Mapping tracking buyer addresses to their purchase quantities.
 *                  Used for purchase validation and gating access.
 * @param basePrices Base pricing configuration for each accepted currency.
 *                   Can be overridden by variant prices.
 * @param subSlicerProducts Array of subproducts that are automatically purchased
 *                          when this product is bought. Enables product hierarchies.
 * @param metadata Arbitrary bytes data for product information (name, description, images).
 *                 Encoding is application-specific.
 * @param purchaseData Instructions or data shown to buyers after purchase.
 *                     Could include access keys, download links, etc.
 * @param creator Address that created the product. Used for permission management.
 * @param EMPTY_SLOT Reserved for future use (gas optimization via struct packing). To be cleaned before use.
 * @param stockUnits Current inventory count. Decremented on each purchase.
 * @param maxUnitsPerBuyer Purchase limit per buyer address (0 = unlimited).
 * @param packedBooleans Bit-packed configuration flags (right to left):
 *        - Bit 0: DEPRECATED_IS_FREE - Product has no cost
 *        - Bit 1: isInfinite - Unlimited inventory
 *        - Bit 2: DEPRECATED_ACTION_PREFERRED_TOKEN - External action prefers ERC20 over ETH
 *        - Bit 3: DEPRECATED_ACTION_PAYMENT_RELATIVE - External payment is percentage-based
 * @param referralFeeProduct Product-specific referral fee in basis points (overrides store default).
 * @param categoryId Global category classification for discovery/filtering.
 * @param productTypeId Slicer-specific product type for local organization.
 * @param pricingStrategies Pricing strategies to use for the product.
 * @param actions External actions / hooks to execute on purchase
 * @param variants Mapping of variant IDs to variant configurations.
 *                 Variants can override pricing, stock, and actions.
 */
struct Product {
    mapping(address => Purchases) purchases;
    mapping(address => ProductPrice) basePrices;
    SubSlicerProduct[] subSlicerProducts;
    ActionStorage DEPRECATED_ACTION;
    bytes metadata;
    bytes purchaseData;
    address creator;
    uint40 DEPRECATED_SLOT;
    uint32 stockUnits;
    uint8 maxUnitsPerBuyer;
    uint8 packedBooleans;
    uint16 referralFeeProduct;
    uint16 categoryId;
    uint16 productTypeId;
    uint208 EMPTY_SLOT;
    PricingStrategy[] pricingStrategies;
    Action[] actions;
    mapping(uint256 => Variant) variants;
}
