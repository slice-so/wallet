// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/**
 * @title CurrencyPrice
 * @notice Defines pricing configuration for a specific currency.
 * @dev Supports fixed prices and oracle-converted prices. The unit of `value` depends on both
 *      `currency` and the dynamic-pricing flag.
 *
 * @param value Price amount with currency-specific interpretation:
 *              - Fixed ETH: ETH wei
 *              - Fixed ERC20: The token's smallest unit
 *              - Dynamic ETH: USD with 6 decimals, converted from USDC to ETH
 *              - Dynamic ERC20: ETH wei, converted to the token; zero inherits the ETH price configuration, and
 *                doesn't sell while the ETH price is switched off
 * @param packedBooleans Bit-packed configuration flags (right to left):
 *        - Bit 0: dynamicPricing - Enables the oracle conversion described above.
 *        - Bit 1: isActive - On the product, it sells in this currency only while set. On a variant, a set bit
 *          overrides the product's price in this currency; an unset one falls back to it.
 * @param currency Token contract address (address(0) for ETH).
 *                 Must be accepted by the slicer.
 */
struct CurrencyPrice {
    uint248 value;
    uint8 packedBooleans;
    address currency;
}
