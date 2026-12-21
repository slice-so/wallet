// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/**
 * @title PricingStrategy
 * @notice Defines an external pricing strategy to fetch during product purchase.
 * @dev Enables products to use custom pricing strategies to fetch the price of the product.
 *
 * @param hookAddress Target contract implementing IPricingHook.
 * @param version Version of the pricing strategy to execute on purchase.
 */
struct PricingStrategy {
    address hookAddress;
    uint8 version;
}
