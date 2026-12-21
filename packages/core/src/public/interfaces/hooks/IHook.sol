// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC165} from "@openzeppelin-4.8.0/utils/introspection/IERC165.sol";
import {HookScope, HookTarget} from "../../types/Hook.sol";

/**
 * @title IHook
 * @notice What every hook shares, whether it prices (`IPricingHook`), acts on purchases (`IActionHook`) or both, and
 *         whether it's attached to a store, a product type, a product or a variant: its settings.
 * @dev A pricing hook is called once per purchase group with every line its list covers, so it sees all the units it
 *      prices at once, and no others, except subproducts, which are priced one at a time as they're settled. Lists run
 *      in this order: each line's variant or product list, in the order of their first line, then product-type lists,
 *      then the store's list.
 *
 *      An action hook is called for each line its list covers as the line is settled, after its stock is taken and
 *      before its purchase is recorded, in the same order for each line. The store's is called once per purchase group
 *      with every line, after they're settled and before the store receives its proceeds.
 */
interface IHook is IERC165 {
    /**
     * @notice Sets the hook's settings for a target.
     * @dev Store targets need the store manager role, product-type, product and variant targets the product manager
     *      role. Reverts at scopes where the hook has no settings, and for targets with an id their scope doesn't use.
     */
    function configure(HookTarget calldata target, bytes calldata params) external;

    /**
     * @notice ABI schema of the `configure` params for targets of `scope`, empty when the hook has no settings there.
     */
    function configureSchema(HookScope scope) external view returns (string memory);
}
