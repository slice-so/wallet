// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/**
 * @notice What's announced about a hook, shared by every store.
 * @param DEPRECATED_IS_ACTION_SET Set by any address an action paid or called, hook or not. No longer read.
 * @param isPricingStrategySet Whether the hook was announced as a pricing strategy.
 * @param actionVersion The version the hook was last announced with as an action, 0 if it never was.
 */
struct HookConfig {
    /// @custom:oz-renamed-from isActionSet
    bool DEPRECATED_IS_ACTION_SET;
    bool isPricingStrategySet;
    uint8 actionVersion;
}
