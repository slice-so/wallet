// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/**
 * @param productId The ID of the product to purchase.
 * @param variantId The ID of the variant (0 for base product, >0 for specific variant).
 * @param quantity Number of units to purchase.
 */
struct ProductLineItem {
    uint32 productId;
    uint32 variantId;
    uint32 quantity;
}

/**
 * @param productId The ID of the product to purchase.
 * @param variantId The ID of the variant (0 for base product, >0 for specific variant).
 * @param quantity Number of units to purchase.
 * @param productTypeId The ID of the product type.
 */
struct ProductLineItemWithProductTypeId {
    uint32 productId;
    uint32 variantId;
    uint32 quantity;
    uint16 productTypeId;
}
