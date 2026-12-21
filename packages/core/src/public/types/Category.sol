// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

struct Category {
    mapping(uint256 => ProductType) EMPTY_SLOT;
    string name;
    uint16 parentCategoryId;
}

struct ProductType {
    string name;
}
