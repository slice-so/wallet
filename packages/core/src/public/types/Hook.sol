// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/**
 * @notice The level a hook is attached at. `Product` covers a product's list and its variants' own lists.
 */
enum HookScope {
    Store,
    ProductType,
    Product
}

/**
 * @notice What a hook is attached to.
 * @param slicerId The store.
 * @param scope The level the hook is attached at in the store.
 * @param id The product type for `ProductType`, the product for `Product`, 0 for `Store`.
 * @param variantId For `Product`, the variant whose own list the hook is in, 0 for the product's list; otherwise 0.
 */
struct HookTarget {
    uint256 slicerId;
    HookScope scope;
    uint32 id;
    uint32 variantId;
}

/**
 * @notice A line of a purchase, as hooks see it. Hooks read what else they need of it, such as its catalog price, its
 *         product type or the buyer's past purchases, from the ProductsModule.
 * @param productId The product.
 * @param variantId The variant, 0 for the product itself.
 * @param quantity Units bought.
 * @param price The price of all the line's units after the hooks that ran before this one.
 * @param data The buyer's data for this line in this call: the next element of `pricingData` or `actionData`.
 */
struct HookLine {
    uint32 productId;
    uint32 variantId;
    uint32 quantity;
    uint256 price;
    bytes data;
}

/**
 * @notice What a hook receives on every call.
 * @param target What the hook is attached to.
 * @param buyer The account the purchase is for.
 * @param currency The purchase currency, `address(0)` for ETH.
 * @param lines The lines the hook prices or acts on, in the order they were added to the purchase: the target's own
 *              lines, one per call for an action, or all of the purchase group's for a store, without subproducts.
 */
struct HookContext {
    HookTarget target;
    address buyer;
    address currency;
    HookLine[] lines;
}
