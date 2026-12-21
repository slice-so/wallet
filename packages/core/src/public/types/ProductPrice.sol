// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/**
 * @title ProductPrice
 * @notice Stores pricing configuration for a product in a specific currency.
 * @dev This is the stored/configured price, not the calculated final price.
 *      Used as the base for price calculations.
 *
 * @param value Base price amount:
 *              - Fixed ETH entry: ETH wei
 *              - Fixed ERC20 entry: The token's smallest unit
 *              - Dynamic ETH entry: USD with 6 decimals, converted from USDC to ETH
 *              - Dynamic ERC20 entry: ETH wei, converted to the token; zero inherits the ETH entry, which must
 *                be active
 * @param packedBooleans Bit-packed configuration flags (right to left):
 *        - Bit 0: dynamicPricing - Enables the currency-specific oracle conversion described above
 *        - Bit 1: isActive - Currency is active.
 * @param DEPRECATED_HOOK_ADDRESS The V0 price hook of products written before the June 2026 upgrade. No longer read:
 *        a product that still has one reverts at checkout until its merchant re-sets it.
 */
struct ProductPrice {
    uint248 value;
    uint8 packedBooleans;
    address DEPRECATED_HOOK_ADDRESS;
}

/**
 * @title VariantPrice
 * @notice Variant-specific pricing that overrides product base prices.
 * @dev Similar to ProductPrice but includes activation flag.
 *      When active, completely replaces the product's price for that currency.
 *
 * @param value Variant-specific price (same interpretation as ProductPrice)
 * @param packedBooleans Bit-packed configuration flags (right to left):
 *        - Bit 0: dynamicPricing - Enables the currency-specific oracle conversion described above
 *        - Bit 1: isActive - If true, this price overrides the product's base price.
 */
struct VariantPrice {
    uint248 value;
    uint8 packedBooleans;
}
