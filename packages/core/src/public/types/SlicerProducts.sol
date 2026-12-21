// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {CountersUpgradeable} from "@openzeppelin-upgradeable-4.8.0/utils/CountersUpgradeable.sol";
import {PricingStrategy} from "./PricingStrategy.sol";
import {Product} from "./Product.sol";
import {SlicerAction} from "./Action.sol";
import {ProductTypeConfig} from "./ProductTypeConfig.sol";

/**
 * @title SlicerProducts
 * @notice Manages product catalog and store configuration for a slicer.
 * @dev This struct contains all product-related data for a single slicer,
 *      including the product catalog, store settings, and accumulated balances.
 *      Each slicer maintains its own instance of this struct.
 *
 * @param productCounter Counter to track the next product ID to be assigned.
 *                       Ensures unique, sequential product IDs within each slicer.
 * @param products Mapping from product ID to Product struct containing product details.
 *                 Stores the complete catalog of products offered by this slicer.
 * @param ethBalance ETH balance accumulated from product sales for this slicer.
 *                   Tracks revenue before distribution to shareholders.
 * @param slicerAddress Address of the slicer contract this products struct belongs to.
 *                      Links the product catalog to its parent slicer.
 * @param isStoreClosed Flag indicating whether the slicer's store is closed (true) or open (false).
 *                      When closed, no new purchases can be made.
 * @param referralFeeStore Referral fee percentage for the store in basis points.
 *                         Example: 500 = 5% fee on referred purchases.
 * @param pricingStrategies Pricing strategies to use for the slicer.
 * @param productTypeConfigs Mapping from product type ID to ProductTypeConfig struct containing actions and pricing strategies for the product type.
 */
struct SlicerProducts {
    CountersUpgradeable.Counter productCounter;
    mapping(uint256 => Product) products;
    uint256 ethBalance;
    address slicerAddress;
    bool isStoreClosed;
    uint16 referralFeeStore;
    uint72 EMPTY_SLOT;
    SlicerAction[] actions;
    PricingStrategy[] pricingStrategies;
    mapping(uint256 => ProductTypeConfig) productTypeConfigs;
}
