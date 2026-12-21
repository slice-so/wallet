// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

struct Price {
    uint256 eth;
    uint256 currency;
}

struct Prices {
    Price totalPrice; // Final amount buyer pays (gross priced base + absolute actions)
    uint256 basePrice; // Base product/variant price, before actions, in the selected currency.
    uint256 adjustedBasePrice; // Gross priced base after pricing strategies, before platform/referral/relative actions.
    uint256 slicerAmount; // Net amount slicer receives after platform, referral, and relative actions.
    uint256 referralAmount; // Referral fee extracted after platform, in the selected currency.
    uint256 platformAmount; // Platform fee extracted from the gross priced base, in the selected currency.
}
