// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {distinctSlots} from "../utils/Slots.sol";
import {WeightedOwnersFixture} from "./WeightedOwnersFixture.sol";

/// @dev An only signer's record is what its permission's configuration already says, so none is stored: an account
///      recovered by one guardian doesn't pay for it.
contract SignerRecordsTest is WeightedOwnersFixture {
    uint256 private constant POOL = 5;

    function setUp() public {
        _owners();
    }

    /// @dev A permission's signers are only ever installed whole: one takes no record, more take one each.
    function testAnOnlySignerTakesNoRecord() public {
        uint256[3] memory slots = [uint256(2), 4, 5];
        for (uint256 count = 1; count <= 3; count++) {
            address[] memory ids = new address[](count);
            uint24[] memory weights = new uint24[](count);
            for (uint256 i; i < count; i++) {
                (ids[i], weights[i]) = (_pool(i), uint24(10 + i));
            }
            vm.record();
            signer.onInstall(bytes.concat(ID, abi.encode(ids, weights, uint24(1), bytes32(count))));
            (, bytes32[] memory writes) = vm.accesses(address(signer));
            assertEq(distinctSlots(writes), slots[count - 1]);
            for (uint256 i; i < POOL; i++) {
                (uint24 weight, address next) = signer.signers(_pool(i), ID, address(this));
                assertEq(weight, i < count ? 10 + i : 0);
                assertEq(next, i < count ? i == 0 ? address(this) : ids[i - 1] : address(0));
            }
            (uint24 total, uint24 threshold, address first) = signer.weightedStorage(ID, address(this));
            assertEq(total, count * 10 + count * (count - 1) / 2);
            assertEq(threshold, 1);
            assertEq(first, ids[count - 1]);

            signer.onUninstall(bytes.concat(ID));
            for (uint256 i; i < writes.length; i++) {
                assertEq(vm.load(address(signer), writes[i]), 0);
            }
            (uint24 none,) = signer.signers(ids[0], ID, address(this));
            assertEq(none, 0);
        }
    }

    function _pool(uint256 index) private pure returns (address) {
        return address(uint160(0x1000 + index));
    }
}
