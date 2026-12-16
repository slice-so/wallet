// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ACCOUNT_OWNERS_SLOT, AccountOwners} from "../../src/base/AccountOwners.sol";
import {distinctSlots} from "../utils/Slots.sol";
import {WeightedOwnersFixture} from "./WeightedOwnersFixture.sol";

/// @dev An only owner's record, in the root and in a permission alike, is what its configuration already says, so none is
///      stored: an account with one device, recovered by one guardian, pays for neither. This test contract is the
///      account.
contract OwnerRecordsTest is WeightedOwnersFixture {
    uint256 private constant OWNERS_FIELD = uint256(ACCOUNT_OWNERS_SLOT) + 3;
    uint256 private constant POOL = 5;

    /// @dev What the root's owners should be: the newest first, and those ever removed.
    address[] private list;
    mapping(address => uint24) private weightOf;
    mapping(address => bool) private removed;

    function setUp() public {
        _owners();
    }

    /// @dev Any changes of any owners, from one to five and back to one, read as a plain list that stores every record.
    function testFuzzChangesReadAsAPlainList(uint256 seed, uint8 changes) public {
        _install(_pool(seed % POOL), uint24(1 + seed % 7));
        _assertList();
        for (uint256 i; i < uint256(changes) % 24; i++) {
            seed = uint256(keccak256(abi.encode(seed)));
            address owner = _pool(seed % POOL);
            uint24 weight = uint24(1 + (seed >> 8) % 7);
            uint256 action = (seed >> 16) % 8;
            if (action < 3) _add(owner, weight);
            else if (action < 6) _remove(owner);
            else if (action == 6) _reweigh(owner, weight);
            else _reinstall(owner, weight, bytes32(seed));
            _assertList();
        }
    }

    function testAnOnlyOwnersRecordIsStoredFromTheSecondOwnerOn() public {
        validator.onInstall(_config(ALICE, 0));
        address alice = _owner(ALICE, 0);
        address bob = _owner(BOB, 1);
        assertEq(_stored(alice), 0);
        (uint24 weight, address next, bool gone) = validator.owners(alice, address(this));
        assertEq(weight, 1);
        assertEq(next, address(this));
        assertFalse(gone);

        validator.addOwner(bob, 3);
        assertEq(uint24(_stored(alice)), 1);
        assertEq(uint24(_stored(bob)), 3);
        // Alone again, an owner may change without its record: what is stored is out of date, and never read.
        validator.removeOwner(alice);
        validator.setWeight(bob, 5);
        assertEq(uint24(_stored(bob)), 3);
        (weight, next,) = validator.owners(bob, address(this));
        assertEq(weight, 5);
        assertEq(next, address(this));
        validator.addOwner(_owner(CAROL, 2), 1);
        assertEq(uint24(_stored(bob)), 5);

        validator.onUninstall("");
        assertEq(_stored(bob), 0);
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

    // ==================== helpers ====================

    function _pool(uint256 index) private pure returns (address) {
        return address(uint160(0x1000 + index));
    }

    /// @dev `owner`'s slot as it is in the account, whatever it reads as.
    function _stored(address owner) private view returns (uint256) {
        return uint256(vm.load(address(this), keccak256(abi.encode(owner, OWNERS_FIELD))));
    }

    function _install(address owner, uint24 weight) private {
        _install(owner, weight, 0);
    }

    function _install(address owner, uint24 weight, bytes32 salt) private {
        address[] memory owners = new address[](1);
        uint24[] memory weights = new uint24[](1);
        (owners[0], weights[0]) = (owner, weight);
        if (removed[owner]) vm.expectRevert(AccountOwners.OwnerWasRemoved.selector);
        else (weightOf[owner], list) = (weight, owners);
        validator.onInstall(abi.encode(owners, weights, uint24(1), salt));
    }

    function _reinstall(address owner, uint24 weight, bytes32 salt) private {
        if (list.length != 0) {
            validator.onUninstall("");
            for (uint256 i; i < list.length; i++) {
                weightOf[list[i]] = 0;
            }
            delete list;
        }
        _install(owner, weight, salt);
    }

    function _add(address owner, uint24 weight) private {
        bool refused = true;
        if (list.length == 0) {
            vm.expectRevert(abi.encodeWithSelector(AccountOwners.NotInitialized.selector, address(this)));
        } else if (weightOf[owner] != 0) {
            vm.expectRevert(AccountOwners.OwnerAlreadyEnabled.selector);
        } else if (removed[owner]) {
            vm.expectRevert(AccountOwners.OwnerWasRemoved.selector);
        } else {
            refused = false;
        }
        validator.addOwner(owner, weight);
        if (refused) return;
        weightOf[owner] = weight;
        list.push();
        for (uint256 i = list.length - 1; i > 0; i--) {
            list[i] = list[i - 1];
        }
        list[0] = owner;
    }

    function _remove(address owner) private {
        bool refused = true;
        if (list.length == 0) {
            vm.expectRevert(abi.encodeWithSelector(AccountOwners.NotInitialized.selector, address(this)));
        } else if (weightOf[owner] == 0) {
            vm.expectRevert(AccountOwners.NotOwner.selector);
        } else if (list.length == 1) {
            vm.expectRevert(AccountOwners.EmptyOwners.selector);
        } else {
            refused = false;
        }
        validator.removeOwner(owner);
        if (refused) return;
        (weightOf[owner], removed[owner]) = (0, true);
        uint256 at;
        while (list[at] != owner) at++;
        for (; at + 1 < list.length; at++) {
            list[at] = list[at + 1];
        }
        list.pop();
    }

    function _reweigh(address owner, uint24 weight) private {
        bool refused = list.length == 0 || weightOf[owner] == 0;
        if (refused) vm.expectRevert();
        validator.setWeight(owner, weight);
        if (!refused) weightOf[owner] = weight;
    }

    function _assertList() private view {
        (uint24 total,, address first, uint16 count) = validator.weightedStorage(address(this));
        uint256 sum;
        assertEq(count, list.length);
        if (list.length != 0) assertEq(first, list[0]);
        for (uint256 i; i < POOL; i++) {
            address owner = _pool(i);
            (uint24 weight, address next, bool gone) = validator.owners(owner, address(this));
            assertEq(weight, weightOf[owner]);
            assertEq(gone, removed[owner]);
            if (weight == 0) assertEq(next, address(0));
            sum += weight;
        }
        assertEq(total, sum);
        for (uint256 i; i < list.length; i++) {
            (, address next,) = validator.owners(list[i], address(this));
            assertEq(next, i + 1 < list.length ? list[i + 1] : address(this));
        }
    }
}
