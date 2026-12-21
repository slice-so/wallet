// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

struct TaxParams {
    uint256 jurisdictionId;
    bytes32 taxCode;
    uint256 rate;
    uint256 taxableAmount;
    uint256 amount;
}
