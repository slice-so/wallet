// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/**
 * @title SubSlicerProduct
 * @notice Defines a subproduct: a product automatically purchased with another.
 * @dev Enables hierarchical product structures where purchasing a parent product
 *      automatically triggers purchases of child products. Common uses:
 *      - Products made of others (e.g., album with all songs)
 *      - Tiered offerings (e.g., premium includes basic features)
 *      - Cross-selling (e.g., warranty with product)
 *      - Revenue sharing (multiple slicers benefit from one purchase)
 *
 * @param subSlicerId ID of the slicer containing the subproduct.
 *                    Can be the parent's slicer or another one.
 * @param subProductId ID of the product to be automatically purchased.
 *                     Must exist and be available for purchase.
 * @param subVariantId ID of the specific variant to purchase (0 for base product).
 *                     The buyer cannot choose the variant - it's predetermined.
 *
 * Behavior:
 * - Subproducts are purchased with the same quantity as the parent
 * - Payment currency matches the parent product's currency
 * - Subproducts can have their own subproducts (recursive)
 * - Stock is checked and decremented for each subproduct
 * - Each subproduct's actions are executed independently
 * - Variant subproducts completely replace product subproducts (no merging)
 */
struct SubSlicerProduct {
    uint128 subSlicerId;
    uint32 subProductId;
    uint32 subVariantId;
}
