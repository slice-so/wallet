// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @dev How many different slots `slots` names: `vm.accesses` lists every access, and one slot may take several.
function distinctSlots(bytes32[] memory slots) pure returns (uint256 count) {
    for (uint256 i; i < slots.length; i++) {
        uint256 earlier;
        while (slots[earlier] != slots[i]) earlier++;
        if (earlier == i) count++;
    }
}
