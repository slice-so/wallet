// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Action} from "./Action.sol";
import {PricingStrategy} from "./PricingStrategy.sol";
import {SubSlicerProduct} from "./SubSlicerProduct.sol";
import {VariantPrice} from "./ProductPrice.sol";
import {Purchases} from "./Purchases.sol";

/**
 * @notice Struct related to variant info.
 *
 * @param purchases Mapping of quantity bought by addresses
 * @param variantPrices Mapping with prices set for the variant for each allowed currency.
 *        They override the base prices set for the product.
 * @param subSlicerProducts Mapping with Array of SubSlicerProducts. They override the SubSlicerProducts set for the product.
 * @param pricingStrategies Pricing strategies to use for the variant.
 * @param actions External actions / hooks to execute on purchase
 * @param purchaseData Metadata containing the purchase information/procedure for the buyers
 * @param stockUnits Number of available units on sale
 * @param maxUnitsPerBuyer Maximum amount of units allowed to purchase for a buyer
 * @param packedBooleans Bit-packed configuration flags (right to left):
 *        - Bit 0: isVariantActive
 *        - Bit 1: isInfinite
 *        - Bit 2: isPricingStrategiesActive
 *        - Bit 3: isActionsActive
 *        - Bit 4: isSubSlicerProductsActive
 */
struct Variant {
    mapping(address => Purchases) purchases;
    mapping(address => VariantPrice) variantPrices;
    SubSlicerProduct[] subSlicerProducts;
    PricingStrategy[] pricingStrategies;
    Action[] actions;
    bytes purchaseData;
    uint32 stockUnits;
    uint8 maxUnitsPerBuyer;
    uint8 packedBooleans;
}
