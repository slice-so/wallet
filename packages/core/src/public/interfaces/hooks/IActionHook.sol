// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IHook} from "./IHook.sol";
import {HookContext} from "../../types/Hook.sol";

/**
 * @title IActionHook
 * @notice A hook in an action list of a store, a product type, a product or a variant.
 */
interface IActionHook is IHook {
    /**
     * @notice Whether the purchase is allowed. Clients call it before buying; `onPurchase` enforces it.
     * @param context The lines the hook acts on, what it's attached to and the buyer.
     */
    function isPurchaseAllowed(HookContext calldata context) external view returns (bool);

    /**
     * @notice Acts on a line as it's settled, or on every line of a purchase group after they're settled for a store's
     *         hook, before the store receives its proceeds. Only the ProductsModule calls it. The purchases it records
     *         don't include a line its hooks are acting on.
     * @param context The lines the hook acts on, what it's attached to and the buyer.
     * @param currency The currency the hook is paid in, `address(0)` for ETH.
     * @param amounts What each line pays the hook. Their sum is `msg.value` for ETH, otherwise already transferred.
     */
    function onPurchase(HookContext calldata context, address currency, uint256[] calldata amounts) external payable;

    /**
     * @notice ABI schema of the buyer's `actionData` element `onPurchase` reads.
     */
    function onPurchaseSchema() external view returns (string memory);
}
