// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IHook} from "./IHook.sol";
import {HookContext} from "../../types/Hook.sol";

/**
 * @title IPricingHook
 * @notice A hook in a pricing strategy list of a store, a product type, a product or a variant.
 */
interface IPricingHook is IHook {
    /**
     * @notice Prices the lines. Each hook sees the prices produced before it.
     * @param context The lines to price, what the hook is attached to and the buyer.
     * @return prices The price of all the units of each line, in order, in the purchase currency.
     */
    function productPrice(HookContext calldata context) external view returns (uint256[] memory prices);

    /**
     * @notice ABI schema of the buyer's `pricingData` element `productPrice` reads.
     */
    function productPriceSchema() external view returns (string memory);
}
