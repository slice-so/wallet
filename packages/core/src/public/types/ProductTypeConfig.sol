// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PricingStrategy} from "./PricingStrategy.sol";
import {Action} from "./Action.sol";

/**
 * @title ProductTypeConfig
 * @param actions Actions to use for the product type.
 * @param pricingStrategies Pricing strategies to use for the product type.
 */
struct ProductTypeConfig {
    Action[] actions;
    PricingStrategy[] pricingStrategies;
}
