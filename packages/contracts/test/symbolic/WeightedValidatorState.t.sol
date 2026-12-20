// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {WeightedValidatorFixture} from "./WeightedValidator.t.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {WeightedValidator} from "src/validators/WeightedValidator.sol";

/// @custom:halmos --loop 4
contract WeightedValidatorStateSymbolic is WeightedValidatorFixture {
    function owners(address owner, address account) internal view returns (uint24, address, bool) {
        return abi.decode(read(abi.encodeCall(v.owners, (owner, account)), 96), (uint24, address, bool));
    }

    function weightedStorage(address account) internal view returns (uint24, uint24, address, uint16) {
        return abi.decode(read(abi.encodeCall(v.weightedStorage, (account)), 128), (uint24, uint24, address, uint16));
    }

    function maxOwners() internal view returns (uint256) {
        return abi.decode(read(abi.encodeCall(v.MAX_OWNERS, ()), 32), (uint256));
    }

    // Removed owners lose authority permanently, and the remaining last owner cannot be removed.
    function check_removed(bytes32 hash, bool head) public {
        bytes32 epoch = install(1, 1, 1);
        uint8 key = head ? B : A;
        address owner = id(key);
        address other = id(head ? A : B);
        callAs(ACCOUNT, abi.encodeCall(v.removeOwner, (owner)), 0);
        assert(installHash(ACCOUNT) == epoch);
        expectMessage(hash, approval(key, message(hash, epoch)), false);
        PackedUserOperation memory op = operation(0, 0);
        (, bytes32 f) = leaves(op, hash, epoch);
        op.signature = approval(key, f);
        expectOp(op, hash, false, false);
        callAs(ACCOUNT, abi.encodeCall(v.addOwner, (owner, 1)), WeightedValidator.OwnerWasRemoved.selector);
        callAs(ACCOUNT, abi.encodeCall(v.removeOwner, (other)), WeightedValidator.EmptyOwners.selector);
        callAs(ACCOUNT, abi.encodeCall(v.onUninstall, ("")), 0);
        callAs(
            ACCOUNT, abi.encodeCall(v.onInstall, (config(1, 1, 1, hash))), WeightedValidator.OwnerWasRemoved.selector
        );
        (uint24 weight,, bool removed) = owners(owner, ACCOUNT);
        assert(removed && weight == 0);
    }

    // Canonical two-owner installs accept precisely positive weights and a reachable threshold without overflow.
    function check_install(uint24 a, uint24 b, uint24 t, bytes32 salt, bool padded) public {
        bytes memory data = config(a, b, t, salt);
        if (padded) data = bytes.concat(data, hex"00");
        uint256 sum = uint256(a) + b;
        bool valid = !padded && a != 0 && b != 0 && sum <= type(uint24).max && t != 0 && t <= sum;
        bytes4 expectedError;
        if (padded) expectedError = WeightedValidator.NonCanonicalConfiguration.selector;
        else if (t == 0) expectedError = WeightedValidator.ZeroThreshold.selector;
        else if (a == 0 || b == 0) expectedError = WeightedValidator.ZeroWeight.selector;
        else if (sum > type(uint24).max) expectedError = 0x4e487b71;
        else if (t > sum) expectedError = WeightedValidator.ThresholdExceedsTotalWeight.selector;
        assert(valid == (expectedError == 0));
        callAs(ACCOUNT, abi.encodeCall(v.onInstall, (data)), expectedError);
        assert(abi.decode(read(abi.encodeCall(v.isInitialized, (ACCOUNT)), 32), (bool)) == valid);
        if (valid) {
            (uint24 total, uint24 threshold, address first, uint16 count) = weightedStorage(ACCOUNT);
            assert(total == sum && threshold == t && first == id(B) && count == 2);
            assert(configurationHash(ACCOUNT) == keccak256(data) && installHash(ACCOUNT) == keccak256(data));
        }
    }

    // All three weights are needed, and only C < A < B is ascending.
    function check_threeOwners(bytes32 hash) public {
        address[] memory ids = new address[](3);
        uint24[] memory weights = new uint24[](3);
        ids[0] = id(A);
        ids[1] = id(B);
        ids[2] = id(C);
        weights[0] = 2;
        weights[1] = 3;
        weights[2] = 4;
        bytes memory data = abi.encode(ids, weights, uint24(9), bytes32(0));
        callAs(ACCOUNT, abi.encodeCall(v.onInstall, (data)), 0);
        (uint24 total, uint24 threshold, address first, uint16 count) = weightedStorage(ACCOUNT);
        assert(total == 9 && threshold == 9 && first == id(C) && count == 3);
        ownerIs(ACCOUNT, C, 4, id(B), false);
        ownerIs(ACCOUNT, B, 3, id(A), false);
        ownerIs(ACCOUNT, A, 2, ACCOUNT, false);
        bytes32 digest = message(hash, keccak256(data));
        bytes memory a = approval(A, digest);
        bytes memory b = approval(B, digest);
        bytes memory c = approval(C, digest);
        expectMessage(hash, bytes.concat(c, a), false);
        expectMessage(hash, bytes.concat(c, b), false);
        expectMessage(hash, bytes.concat(a, b), false);
        expectMessage(hash, bytes.concat(c, a, b), true);
        expectMessage(hash, bytes.concat(c, b, a), false);
        expectMessage(hash, bytes.concat(a, b, c), false);
        expectMessage(hash, bytes.concat(a, c, b), false);
        expectMessage(hash, bytes.concat(b, a, c), false);
        expectMessage(hash, bytes.concat(b, c, a), false);
    }

    struct Model {
        uint24 weight;
        uint24 threshold;
        bool removed;
        bytes32 epoch;
        bytes32 state;
    }

    // B stays installed with weight two. A starts absent and may be added, changed or permanently removed.
    function step(Model memory m, uint8 action, uint8 amount) internal {
        bytes memory data;
        bool valid;
        bool rekey;
        bytes4 expectedError;
        if (action == 0) {
            data = abi.encodeCall(v.addOwner, (id(A), amount));
            if (amount == 0) expectedError = WeightedValidator.ZeroWeight.selector;
            else if (m.weight != 0) expectedError = WeightedValidator.OwnerAlreadyEnabled.selector;
            else if (m.removed) expectedError = WeightedValidator.OwnerWasRemoved.selector;
            valid = amount > 0 && m.weight == 0 && !m.removed;
            if (valid) m.weight = amount;
        } else if (action == 1) {
            data = abi.encodeCall(v.removeOwner, (id(A)));
            if (m.weight == 0) expectedError = WeightedValidator.NotOwner.selector;
            else if (m.threshold > 2) expectedError = WeightedValidator.ThresholdExceedsTotalWeight.selector;
            valid = m.weight != 0 && m.threshold <= 2;
            if (valid) {
                m.weight = 0;
                m.removed = true;
            }
        } else if (action == 2) {
            data = abi.encodeCall(v.setWeight, (id(A), amount));
            if (amount == 0) {
                expectedError = WeightedValidator.ZeroWeight.selector;
            } else if (m.weight == 0) {
                expectedError = WeightedValidator.NotOwner.selector;
            } else if (uint24(amount) + 2 < m.threshold) {
                expectedError = WeightedValidator.ThresholdExceedsTotalWeight.selector;
            }
            valid = m.weight != 0 && amount > 0 && uint24(amount) + 2 >= m.threshold;
            rekey = amount > m.weight;
            if (valid) m.weight = amount;
        } else {
            data = abi.encodeCall(v.setThreshold, (amount));
            if (amount == 0) expectedError = WeightedValidator.ZeroThreshold.selector;
            else if (amount > m.weight + 2) expectedError = WeightedValidator.ThresholdExceedsTotalWeight.selector;
            valid = amount > 0 && amount <= m.weight + 2;
            rekey = true;
            if (valid) m.threshold = amount;
        }
        assert(valid == (expectedError == 0));
        callAs(ACCOUNT, data, expectedError);
        if (valid) {
            if (rekey) m.epoch = keccak256(abi.encode(m.epoch, keccak256(data)));
            m.state = keccak256(abi.encode(m.state, keccak256(data)));
        }
        matches(m);
    }

    function matches(Model memory m) internal view {
        (uint24 total, uint24 threshold, address first, uint16 count) = weightedStorage(ACCOUNT);
        (uint24 a, address next, bool removed) = owners(id(A), ACCOUNT);
        (uint24 b, address end,) = owners(id(B), ACCOUNT);
        assert(a == m.weight && removed == m.removed && b == 2 && end == ACCOUNT);
        assert(first == (a == 0 ? id(B) : id(A)) && next == (a == 0 ? address(0) : id(B)));
        assert(total == a + b && threshold == m.threshold && threshold > 0 && threshold <= total);
        assert(count == (a == 0 ? 1 : 2) && count <= maxOwners());
        assert(installHash(ACCOUNT) == m.epoch && configurationHash(ACCOUNT) == m.state);
    }

    function initial() internal returns (Model memory m) {
        address[] memory ids = new address[](1);
        uint24[] memory weights = new uint24[](1);
        ids[0] = id(B);
        weights[0] = 2;
        bytes memory data = abi.encode(ids, weights, uint24(1), bytes32(0));
        callAs(ACCOUNT, abi.encodeCall(v.onInstall, (data)), 0);
        m = Model(0, 1, false, keccak256(data), keccak256(data));
    }

    // With B fixed at 2 and A added at 3, check two A or threshold changes with amounts from 0 to 255.
    function check_sequence(uint8 actions, uint8 x, uint8 y) public {
        Model memory m = initial();
        step(m, 0, 3);
        step(m, actions & 3, x);
        step(m, (actions >> 2) & 3, y);
    }

    // Another account changing the same owner or uninstalling its root leaves this account untouched.
    function check_isolation(uint24 weight, bool uninstall) public {
        Model memory m = initial();
        address other = address(0xbbbb);
        bytes memory data = config(1, 2, 1, 0);
        callAs(other, abi.encodeCall(v.onInstall, (data)), 0);
        if (uninstall) {
            callAs(other, abi.encodeCall(v.onUninstall, ("")), 0);
        } else {
            bytes4 expectedError;
            if (weight == 0) expectedError = WeightedValidator.ZeroWeight.selector;
            else if (uint256(weight) + 1 > type(uint24).max) expectedError = 0x4e487b71;
            bytes memory change = abi.encodeCall(v.setWeight, (id(B), weight));
            callAs(other, change, expectedError);
            uint24 current = expectedError == 0 ? weight : 2;
            ownerIs(other, B, current, id(A), false);
            ownerIs(other, A, 1, other, false);
            (uint24 total, uint24 threshold, address first, uint16 count) = weightedStorage(other);
            assert(total == uint256(current) + 1 && threshold == 1 && first == id(B) && count == 2);
            bytes32 epoch = keccak256(data);
            bytes32 state = expectedError == 0 ? changed(epoch, change) : epoch;
            assert(installHash(other) == (current > 2 ? state : epoch) && configurationHash(other) == state);
        }
        matches(m);
    }

    function check_cap() public view {
        assert(maxOwners() == 256);
    }

    function ownerIs(address account, uint8 key, uint24 weight, address next, bool removed) internal view {
        (uint24 w, address n, bool r) = owners(id(key), account);
        assert(w == weight && n == next && r == removed);
    }

    function changed(bytes32 previous, bytes memory data) internal pure returns (bytes32) {
        return keccak256(abi.encode(previous, keccak256(data)));
    }

    // C -> B -> A -> account. Removing the tail walks past B.
    function check_unlink(bool head, bool middle, uint24 weight) public {
        vm.assume(weight > 0 && uint256(weight) + 5 <= type(uint24).max); // C must fit beside A and B.
        bytes32 epoch = install(2, 3, 1);
        bytes memory add = abi.encodeCall(v.addOwner, (id(C), weight));
        callAs(ACCOUNT, add, 0);
        uint8 key = head ? C : middle ? B : A;
        bytes memory remove = abi.encodeCall(v.removeOwner, (id(key)));
        callAs(ACCOUNT, remove, 0);
        (uint24 total, uint24 threshold, address first, uint16 count) = weightedStorage(ACCOUNT);
        assert(count == 2 && threshold == 1 && first == id(head ? B : C));
        assert(total == (head ? 5 : uint256(weight) + (middle ? 2 : 3)));
        ownerIs(ACCOUNT, key, 0, address(0), true);
        if (key != C) ownerIs(ACCOUNT, C, weight, id(middle ? A : B), false);
        if (key != B) ownerIs(ACCOUNT, B, 3, key == A ? ACCOUNT : id(A), false);
        if (key != A) ownerIs(ACCOUNT, A, 2, ACCOUNT, false);
        assert(installHash(ACCOUNT) == epoch && configurationHash(ACCOUNT) == changed(changed(epoch, add), remove));
        callAs(ACCOUNT, abi.encodeCall(v.onUninstall, ("")), 0);
        (total, threshold, first, count) = weightedStorage(ACCOUNT);
        assert(total == 0 && threshold == 0 && first == address(0) && count == 0);
        assert(installHash(ACCOUNT) == 0 && configurationHash(ACCOUNT) == 0);
        ownerIs(ACCOUNT, A, 0, address(0), key == A);
        ownerIs(ACCOUNT, B, 0, address(0), key == B);
        ownerIs(ACCOUNT, C, 0, address(0), key == C);
    }

    function check_otherChanges(uint24 amount) public {
        Model memory m = initial();
        address other = address(0xbbbb);
        bytes memory data = config(1, 2, 1, 0);
        callAs(other, abi.encodeCall(v.onInstall, (data)), 0);
        bytes32 epoch = keccak256(data);
        bytes memory add = abi.encodeCall(v.addOwner, (id(C), amount));
        bool overflow = uint256(amount) + 3 > type(uint24).max;
        bytes4 expectedError;
        if (amount == 0) expectedError = WeightedValidator.ZeroWeight.selector;
        else if (overflow) expectedError = 0x4e487b71;
        callAs(other, add, expectedError);
        matches(m);
        ownerIs(ACCOUNT, C, 0, address(0), false);
        bool added = expectedError == 0;
        bytes32 state = added ? changed(epoch, add) : epoch;
        ownerIs(other, C, added ? amount : 0, added ? id(B) : address(0), false);
        bytes memory raise = abi.encodeCall(v.setThreshold, (2));
        callAs(other, raise, 0);
        matches(m);
        bytes memory remove = abi.encodeCall(v.removeOwner, (id(A)));
        callAs(other, remove, 0);
        matches(m);
        ownerIs(other, A, 0, address(0), true);
        ownerIs(other, B, 2, other, false);
        assert(installHash(other) == changed(epoch, raise));
        assert(configurationHash(other) == changed(changed(state, raise), remove));
        (uint24 total, uint24 threshold, address first, uint16 count) = weightedStorage(other);
        assert(total == (added ? uint256(amount) + 2 : 2) && threshold == 2);
        assert(first == id(added ? C : B) && count == (added ? 2 : 1));
    }

    function reach_cap() public view {
        check_cap();
        assert(false);
    }
}
