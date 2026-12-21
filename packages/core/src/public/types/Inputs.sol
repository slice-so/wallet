// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Payee} from "./Payee.sol";
import {SubSlicerProduct} from "./SubSlicerProduct.sol";
import {CurrencyPrice} from "./CurrencyPrice.sol";
import {ActionType} from "./Action.sol";
import {ProductLineItem} from "./ProductLineItem.sol";

/**
 * @title Inputs
 * @notice Contains input parameter structs for slicer and product operations.
 */

/**
 * @notice Parameters for creating a new slicer.
 * @param payees Array of Payee structs containing addresses and shares of the initial payees.
 * @param minimumShares Amount of shares that gives an account access to restricted features.
 * @param currencies Array of token addresses accepted by the slicer.
 * @param releaseTimelock The timestamp when the slicer becomes releasable.
 * @param transferTimelock The timestamp when the slicer becomes transferable.
 * @param controller The address of the slicer controller.
 * @param slicerFlags Bit flags for slicer configuration (see `Slicer`).
 * @param sliceCoreFlags Bit flags for SliceCore configuration (see `SlicerParams`).
 */
struct SliceParams {
    Payee[] payees;
    uint256 minimumShares;
    address[] currencies;
    uint256 releaseTimelock;
    uint40 transferTimelock;
    address controller;
    uint8 slicerFlags;
    uint8 sliceCoreFlags;
}

/**
 * @notice Parameters for creating a new product.
 * @param subSlicerProducts Array of subproducts automatically purchased with this product.
 * @param currencyPrices Array of pricing configurations for each accepted currency.
 * @param pricingStrategies Pricing strategies to use for the product.
 * @param actions External actions / hooks to execute on purchase
 * @param productMetadata Arbitrary bytes data for product information (custom encoding).
 * @param purchaseData Instructions/data shown to buyers after purchase.
 * @param stockUnits Initial inventory count (ignored if isInfinite is true).
 * @param categoryId Global category for discovery/filtering.
 * @param productTypeId Slicer-specific product type for organization.
 * @param maxUnitsPerBuyer Purchase limit per buyer address (0 = unlimited).
 * @param packedBooleans Bit-packed configuration flags. See {Product.packedBooleans}.
 * @param referralFeeProduct Product-specific referral fee in basis points (max 10000).
 */
struct ProductParams {
    SubSlicerProduct[] subSlicerProducts;
    CurrencyPrice[] currencyPrices;
    address[] pricingStrategies;
    ActionParams[] actions;
    bytes productMetadata;
    bytes purchaseData;
    uint32 stockUnits;
    uint16 categoryId;
    uint16 productTypeId;
    uint8 maxUnitsPerBuyer;
    uint8 packedBooleans;
    uint256 referralFeeProduct;
}

/**
 * @notice Metadata-only parameters for updating an existing product.
 * @param productMetadata Arbitrary bytes data for product information (custom encoding).
 * @param purchaseData Instructions/data shown to buyers after purchase.
 */
struct ProductMetadataParams {
    bytes productMetadata;
    bytes purchaseData;
}

/**
 * @notice Parameters for creating/updating a product variant.
 * @dev Variants override product settings when active. Each variant can have:
 *      - Independent pricing per currency
 *      - Separate inventory from the product
 *      - Custom actions and metadata
 *      - Override subproducts
 *
 * @param variantIds Unique identifiers for the variants (from 1 through uint32 max).
 * @param subSlicerProducts Variant-specific subproducts (overrides product's if set).
 * @param currencyPrices Variant pricing with per-currency activation flags.
 * @param pricingStrategies Pricing strategies to use for the variant.
 * @param actions External actions / hooks to execute on purchase
 * @param purchaseData Variant-specific purchase instructions.
 * @param stockUnits Variant inventory (independent from product stock).
 * @param maxUnitsPerBuyer Variant purchase limit (0 = inherit from product).
 * @param packedBooleans Bit-packed configuration flags. See {Variant.packedBooleans}.
 */
struct VariantParams {
    uint256[] variantIds;
    SubSlicerProduct[] subSlicerProducts;
    CurrencyPrice[] currencyPrices;
    address[] pricingStrategies;
    ActionParams[] actions;
    bytes purchaseData;
    uint32 stockUnits;
    uint8 maxUnitsPerBuyer;
    uint8 packedBooleans;
}

/**
 * @notice Metadata-only parameters for updating one or more variants.
 * @param variantIds Unique identifiers for the variants (from 1 through uint32 max).
 * @param purchaseData Variant-specific purchase instructions.
 */
struct VariantMetadataParams {
    uint256[] variantIds;
    bytes purchaseData;
}

/**
 * @notice Parameters for configuring product/variant actions (multi-action support).
 * @dev Multiple actions can be configured per product/variant. Each executes sequentially
 *      during purchase with its own payment logic.
 *
 * @param value Payment amount for the action:
 *              - If isPaymentRelative: Basis points (0-10000) of base price
 *              - If !isPaymentRelative & absoluteBaseToken != 0: Amount in token units (converted to ETH via TWAP)
 *              - If !isPaymentRelative & absoluteBaseToken == 0: Fixed ETH amount in wei
 * @param hookAddress Target address for the action:
 *                    - HOOK: Contract implementing IActionHook
 *                    - SEND_TO_ADDRESS: Recipient address for direct deposit
 * @param actionType Type of action to execute:
 *                   - HOOK (0): External contract call with purchase context
 *                   - SEND_TO_ADDRESS (1): Direct fund deposit via FundsModule
 * @param isPaymentRelative If true, value represents basis points of base price (max 10000 cumulative)
 *                          Payment in checkout currency for tokens, ETH otherwise
 * @param absoluteBaseToken For absolute payments, token address for USD-based pricing (0 = ETH)
 *                          Requires Uniswap V3 pool with ETH for price conversion
 */
struct ActionParams {
    uint256 value;
    address hookAddress;
    ActionType actionType;
    bool isPaymentRelative;
    address absoluteBaseToken;
}

/**
 * @notice Parameters for purchasing products.
 * @param slicerId The ID of the slicer containing the product.
 * @param currency Payment currency address (address(0) for ETH).
 * @param data Custom data for external pricing strategies and actions.
 * @param products Array of products to purchase.
 */
struct PurchaseParams {
    uint128 slicerId;
    address currency;
    PurchaseParamsData data;
    ProductLineItem[] products;
}

/**
 * @notice The buyer's data for hooks in one `PurchaseParams`: for each hook call, in call order, one element per line
 *         the hook covers, in line order.
 * @dev Each array is consumed independently and counters reset for every `PurchaseParams`. A missing element
 *      passes empty data.
 *      `pricingData`: first the group's pricing hooks, each list once: product or variant lists in the order of
 *      their first line, then product-type lists the same way, then the store list, each hook in list order.
 *      Then, while settling, each subproduct's product or variant list and product-type list, depth-first.
 *      `actionData`: each line's action hooks, as the line is paid: its product or variant list, then its
 *      product-type list, then its subproducts' the same way, depth-first. Then the store list.
 * @param pricingData Sequential data for pricing hooks.
 * @param actionData Sequential data for action hooks.
 */
struct PurchaseParamsData {
    bytes[] pricingData;
    bytes[] actionData;
}

/**
 * @notice Parameters for purchasing a product.
 * @param slicerAddress The address of the slicer containing the product.
 * @param slicerId The ID of the slicer containing the product.
 * @param productId The ID of the product to purchase.
 * @param variantId The ID of the variant (0 for base product, >0 for specific variant).
 * @param productTypeId The ID of the product type.
 * @param currency Payment currency address (address(0) for ETH).
 * @param quantity Number of units to purchase.
 * @param data Custom data for external pricing strategies and actions.
 */
struct ProductPurchase {
    address slicerAddress;
    uint128 slicerId;
    uint32 productId;
    uint32 variantId;
    uint16 productTypeId;
    address currency;
    uint32 quantity;
    PurchaseParamsData data;
}

/**
 * @notice Tracks the position in `pricingData` and `actionData` during purchase processing.
 * @dev Initialized to 0 for each `PurchaseParams` and moved past the elements of each hook call, one per line.
 * @param pricingDataCounter Current index in the pricingData array
 * @param actionDataCounter Current index in the actionData array
 */
struct InternalDataCounters {
    uint256 pricingDataCounter;
    uint256 actionDataCounter;
}

/**
 * @notice Internal parameters for a purchase operation.
 * @param buyer The address of the buyer purchasing the product.
 * @param payer The address funding the purchase.
 * @param referrer The address of the referrer, if any.
 * @param platform The address of the platform processing the purchase, if any.
 * @param slicerProtocolFee The protocol fee for the slicer.
 * @param parentSlicerId The ID of the parent slicer, if any.
 * @param parentProductId The ID of the parent product, if any.
 * @param parentVariantId The ID of the parent variant, if any.
 * @param dataCounters Tracks the position in the pricing and action data arrays
 */
struct InternalPurchaseParams {
    address buyer;
    address payer;
    address referrer;
    address platform;
    uint256 slicerProtocolFee;
    uint256 parentSlicerId;
    uint256 parentProductId;
    uint256 parentVariantId;
    InternalDataCounters dataCounters;
}

/**
 * @notice Payment parameters for a purchase.
 * @param recipient The address receiving the payment.
 * @param slicerId The ID of the slicer associated with the payment.
 * @param amount The payment amount.
 * @param currency The currency address for the payment.
 * @param description Payment description.
 * @param data Arbitrary extra data (custom encoding).
 */
struct PaymentParams {
    address recipient;
    uint128 slicerId;
    uint128 amount;
    address currency;
    bytes[] data;
}

/**
 * @notice Parameters for configuring the store.
 * @param isClosed Whether the store is closed.
 * @param referralFeeStore Referral fee for the store.
 * @param slicerActions Actions for the slicer.
 * @param slicerPricingStrategies Pricing strategies for the slicer.
 */
struct StoreConfigParams {
    bool isClosed;
    uint16 referralFeeStore;
    address[] slicerActions;
    address[] slicerPricingStrategies;
}

/**
 * @notice Parameters for configuring the product type pricing strategies.
 * @param productTypeId The ID of the product type.
 * @param pricingStrategies Pricing strategies for the product type.
 */
struct ProductTypePricingStrategyParams {
    uint16 productTypeId;
    address[] pricingStrategies;
}

/**
 * @notice Parameters for configuring the product type pricing strategies.
 * @param productTypeId The ID of the product type.
 * @param actionParams Actions for the product type.
 */
struct ProductTypeActionParams {
    uint16 productTypeId;
    ActionParams[] actionParams;
}
