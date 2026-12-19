// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {KernelInstall} from "src/factories/Erc6492BootstrapFactory.sol";
import {TimelockPolicy} from "src/policies/TimelockPolicy.sol";
import {Status} from "src/policies/ScopedCallPolicy.sol";
import {IKernelV4Account} from "../utils/KernelV4Harness.sol";
import {RecoveryKernelFixture, RecoveryEntryPoint, IRecoveryKernel} from "./RecoveryKernelFixture.sol";

/// Guardian recovery on the released Kernel: a recovery permission (`WeightedSigner` with
/// `ScopedCallPolicy` and `TimelockPolicy`) proposes a root rotation, which executes once its window
/// opens. Every operation passes through Kernel's `validateUserOp` and execution. The guardians'
/// verifier accepts a proof each test computes, so approvals stand for any signed operation and only
/// the policies and Kernel decide. Each `check_` has a `reach_` counterpart that runs it and then
/// fails: Halmos must report a counterexample for each, showing the check's success path is
/// reachable (`--function reach_`).
/// @custom:halmos --storage-layout generic --loop 5 --ffi --solver-threads 1
contract RecoveryKernelSymbolic is RecoveryKernelFixture {
    address private constant NEW_OWNER = address(0xcafe);
    bytes4 private constant REFUSED = RecoveryEntryPoint.Refused.selector;

    function _start() private {
        vm.warp(100);
        _install(account, _method(PERMISSION, 10, 20));
    }

    function _root(address wallet, bytes memory config) private view {
        assert(IRecoveryKernel(wallet).root() == bytes21(abi.encodePacked(bytes1(0x01), address(validator))));
        assert(validator.configurationHash(wallet) == keccak256(config));
        assert(validator.installHash(wallet) == keccak256(config));
    }

    function _unchanged(address wallet) private view {
        _root(wallet, _singleOwner(ORIGINAL, 0));
        (uint24 weight, address next, bool removed) = validator.owners(ORIGINAL, wallet);
        assert(weight == 1 && next == wallet && !removed);
    }

    function _status(PackedUserOperation memory op, bytes4 id, TimelockPolicy.ProposalStatus expected) private view {
        (TimelockPolicy.ProposalStatus status,,) =
            timelock.getProposal(op.sender, op.callData, op.nonce, bytes32(id), op.sender);
        assert(status == expected);
    }

    // Give the attempted operation both approvals of its own. Only the exact proposed bytes and nonce pass.
    function check_batch(address owner, address attempted, bytes32 salt, bytes32 otherSalt, uint64 sequence) public {
        vm.assume(owner != address(0) && owner != account && attempted != address(0) && attempted != account);
        _start();
        bytes memory config = _singleOwner(owner, salt);
        PackedUserOperation memory op = _propose(PERMISSION, _rotation(config), 0);
        vm.warp(111);
        bytes memory candidate = _rotation(_singleOwner(attempted, otherSalt));
        bool matches = owner == attempted && salt == otherSalt && sequence == 1;
        _attempt(_signed(account, PERMISSION, sequence, candidate), matches ? bytes4(0) : REFUSED);
        if (!matches) {
            _unchanged(account);
            _attempt(op, 0);
        }
        _root(account, config);
    }

    // Both selectors are permitted individually. Vary order, omit the install or vary the ignored uninstall data.
    function check_calls(uint8 change, bytes32 payload) public {
        vm.assume(change < 3);
        _start();
        bytes memory config = _singleOwner(NEW_OWNER, payload);
        PackedUserOperation memory op = _propose(PERMISSION, _rotation(config), 0);
        vm.warp(111);
        Execution[] memory items = new Execution[](change == 1 ? 1 : 2);
        bytes memory extra = change == 2 ? abi.encode(payload) : bytes("");
        items[change == 0 ? 1 : 0] = Execution(address(validator), 0, abi.encodeCall(validator.onUninstall, (extra)));
        if (change != 1) {
            items[change == 0 ? 0 : 1] = Execution(address(validator), 0, abi.encodeCall(validator.onInstall, (config)));
        }
        bytes memory candidate = abi.encodeWithSelector(EXECUTE_SELECTOR, BATCH_MODE, abi.encode(items));
        // Halmos gives a concrete preimage over 128 bytes no injectivity axiom, so the concrete one-call batch could
        // otherwise share the symbolic proposal's hash. Keccak is taken as collision-free, as elsewhere in the suite.
        vm.assume(keccak256(candidate) != keccak256(op.callData));
        _attempt(_signed(account, PERMISSION, 1, candidate), REFUSED);
        _attempt(op, 0);
        _root(account, config);
    }

    // Keep even the full nonce identical across permissions: the proposed nonce may name a different ID.
    function check_scope(bool otherWallet, bytes32 salt) public {
        _start();
        address wallet = otherWallet ? _account() : account;
        bytes4 id = otherWallet ? PERMISSION : NEXT;
        _install(wallet, _method(id, 10, 20));
        bytes memory config = _singleOwner(NEW_OWNER, salt);
        bytes memory batch = _rotation(config);
        PackedUserOperation memory candidate = _signed(wallet, id, 1, batch);
        _attempt(_creation(account, PERMISSION, batch, candidate.nonce, 0), 0);
        vm.warp(111);
        _attempt(candidate, REFUSED);
        _unchanged(wallet);
        _unchanged(account);
        // The second scope can approve those exact bytes and nonce itself.
        _attempt(_creation(wallet, id, batch, candidate.nonce, 0), 0);
        vm.warp(122);
        _attempt(candidate, 0);
        _root(wallet, config);
    }

    // Both ends are timestamps. Exclude the high bit reserved for EntryPoint block ranges.
    function check_window(uint48 start, uint48 delay, uint48 duration, uint48 timestamp, bytes32 salt) public {
        uint256 afterTime = uint256(start) + delay;
        uint256 until = afterTime + duration;
        vm.assume(start > 0 && delay > 0 && duration > 0 && until < 1 << 47 && timestamp >= start);
        vm.warp(start);
        _install(account, _method(PERMISSION, delay, duration));
        bytes memory config = _singleOwner(NEW_OWNER, salt);
        PackedUserOperation memory op = _propose(PERMISSION, _rotation(config), 0);
        vm.warp(timestamp);
        bool due = timestamp > afterTime && timestamp <= until;
        _attempt(op, due ? bytes4(0) : RecoveryEntryPoint.OutsideWindow.selector);
        if (due) {
            _root(account, config);
            _status(op, PERMISSION, TimelockPolicy.ProposalStatus.Executed);
        } else {
            _unchanged(account);
            _status(op, PERMISSION, TimelockPolicy.ProposalStatus.Pending);
        }
    }

    function check_cancel(bool guardian, uint48 cancelledAt, uint48 attemptedAt, bytes32 salt) public {
        vm.assume(cancelledAt >= 100 && cancelledAt <= attemptedAt && attemptedAt < (1 << 47) - 30);
        _start();
        bytes memory config = _singleOwner(NEW_OWNER, salt);
        PackedUserOperation memory op = _propose(PERMISSION, _rotation(config), 0);
        vm.warp(cancelledAt);
        vm.prank(guardian ? CANCEL : account);
        (bool ok,) =
            address(timelock).call(abi.encodeCall(timelock.cancelProposal, (ID, account, op.callData, op.nonce)));
        assert(ok);
        vm.warp(attemptedAt);
        _attempt(op, REFUSED);
        _status(op, PERMISSION, TimelockPolicy.ProposalStatus.Cancelled);
        _unchanged(account);
        PackedUserOperation memory fresh = _propose(PERMISSION, op.callData, 1);
        vm.warp(uint256(attemptedAt) + 11);
        _attempt(fresh, 0);
        _root(account, config);
    }

    function check_once(uint48 first, uint48 second, bytes32 salt) public {
        vm.assume(first > 110 && first <= 130 && second >= first);
        _start();
        bytes memory config = _singleOwner(NEW_OWNER, salt);
        PackedUserOperation memory op = _propose(PERMISSION, _rotation(config), 0);
        vm.warp(first);
        _attempt(op, 0);
        vm.warp(second);
        _attempt(op, REFUSED);
        _status(op, PERMISSION, TimelockPolicy.ProposalStatus.Executed);
        _root(account, config);
    }

    // Kernel can remove and reappend the last policy while the signer and the call rules stay installed.
    function check_reinstall(uint32 newDelay, bytes32 salt) public {
        vm.assume(newDelay > 0);
        _start();
        bytes memory config = _singleOwner(NEW_OWNER, salt);
        PackedUserOperation memory op = _propose(PERMISSION, _rotation(config), 0);
        _remove(_method(PERMISSION, 10, 20)[1]);
        KernelInstall[] memory replacement = new KernelInstall[](1);
        replacement[0] = _method(PERMISSION, newDelay, 20)[1];
        _install(account, replacement);
        assert(timelock.currentEpoch(ID, account) == 2);
        vm.warp(111);
        _attempt(op, REFUSED);
        _unchanged(account);
        PackedUserOperation memory fresh = _propose(PERMISSION, op.callData, 1);
        vm.warp(112 + uint256(newDelay));
        _attempt(fresh, 0);
        _root(account, config);
    }

    // Full replacement retires the permission ID and its pending proposals. A proposal that named the next ID's
    // nonce before the replacement doesn't carry over: only a proposal under the next ID makes that operation due.
    function check_replace(bytes32 salt) public {
        _start();
        bytes memory config = _singleOwner(NEW_OWNER, salt);
        bytes memory batch = _rotation(config);
        PackedUserOperation memory op = _propose(PERMISSION, batch, 0);
        PackedUserOperation memory moved = _signed(account, NEXT, 1, batch);
        _attempt(_creation(account, PERMISSION, batch, moved.nonce, 2), 0);
        {
            KernelInstall[] memory old = _method(PERMISSION, 10, 20);
            _remove(old[1]);
            _remove(old[0]);
            _remove(old[2]);
            assert(calls.status(ID, account) == Status.Deprecated);
            vm.prank(account);
            (bool ok, bytes memory reason) = account.call(abi.encodeCall(IKernelV4Account.installModule, (old)));
            assert(!ok && bytes4(reason) == IRecoveryKernel.ModuleInstallFailed.selector);
        }
        _install(account, _method(NEXT, 10, 20));
        vm.warp(111);
        {
            (bool ok, bytes memory reason) =
                address(ENTRY_POINT).call(abi.encodeCall(RecoveryEntryPoint.submit, (op, _hash(op))));
            bytes21 removed = bytes21(abi.encodePacked(bytes1(0x02), PERMISSION));
            assert(
                !ok
                    && keccak256(reason)
                        == keccak256(abi.encodeWithSelector(IRecoveryKernel.InvalidVid.selector, removed))
            );
        }
        _attempt(moved, REFUSED);
        _unchanged(account);
        _attempt(_creation(account, NEXT, batch, moved.nonce, 0), 0);
        vm.warp(122);
        _attempt(moved, 0);
        _root(account, config);
    }

    function check_owners(address a, address b, uint24 x, uint24 y, uint24 threshold, bytes32 salt, address probe)
        public
    {
        vm.assume(a != address(0) && b != address(0) && a != account && b != account && a != b);
        vm.assume(x > 0 && y > 0 && uint256(x) + y <= type(uint24).max && threshold > 0 && threshold <= uint256(x) + y);
        _start();
        {
            address[] memory ids = new address[](2);
            uint24[] memory weights = new uint24[](2);
            (ids[0], ids[1], weights[0], weights[1]) = (a, b, x, y);
            bytes memory config = abi.encode(ids, weights, threshold, salt);
            PackedUserOperation memory op = _propose(PERMISSION, _rotation(config), 0);
            vm.warp(111);
            _attempt(op, 0);
            _root(account, config);
            (uint24 total, uint24 required, address head, uint16 count) = validator.weightedStorage(account);
            assert(total == x + y && required == threshold && head == b && count == 2);
        }
        (uint24 weight, address next, bool removed) = validator.owners(probe, account);
        assert(!removed);
        assert(weight == (probe == a ? x : probe == b ? y : 0));
        assert(next == (probe == a ? account : probe == b ? a : address(0)));
    }

    // Reachability: each runs its check, then fails. Every one must report a counterexample.

    function reach_batch(address owner, address attempted, bytes32 salt, bytes32 otherSalt, uint64 sequence) public {
        vm.assume(owner != attempted || salt != otherSalt || sequence != 1);
        check_batch(owner, attempted, salt, otherSalt, sequence);
        assert(false);
    }

    function reach_calls(uint8 change, bytes32 payload) public {
        check_calls(change, payload);
        assert(false);
    }

    function reach_scope(bool otherWallet, bytes32 salt) public {
        check_scope(otherWallet, salt);
        assert(false);
    }

    function reach_windowDue(uint48 start, uint48 delay, uint48 duration, uint48 timestamp, bytes32 salt) public {
        vm.assume(timestamp > uint256(start) + delay && timestamp <= uint256(start) + delay + duration);
        check_window(start, delay, duration, timestamp, salt);
        assert(false);
    }

    function reach_windowEarly(uint48 start, uint48 delay, uint48 duration, uint48 timestamp, bytes32 salt) public {
        vm.assume(timestamp <= uint256(start) + delay);
        check_window(start, delay, duration, timestamp, salt);
        assert(false);
    }

    function reach_windowLate(uint48 start, uint48 delay, uint48 duration, uint48 timestamp, bytes32 salt) public {
        vm.assume(timestamp > uint256(start) + delay + duration);
        check_window(start, delay, duration, timestamp, salt);
        assert(false);
    }

    function reach_cancel(bool guardian, uint48 cancelledAt, uint48 attemptedAt, bytes32 salt) public {
        check_cancel(guardian, cancelledAt, attemptedAt, salt);
        assert(false);
    }

    function reach_once(uint48 first, uint48 second, bytes32 salt) public {
        check_once(first, second, salt);
        assert(false);
    }

    function reach_reinstall(uint32 newDelay, bytes32 salt) public {
        check_reinstall(newDelay, salt);
        assert(false);
    }

    function reach_replace(bytes32 salt) public {
        check_replace(salt);
        assert(false);
    }

    function reach_owners(address a, address b, uint24 x, uint24 y, uint24 threshold, bytes32 salt, address probe)
        public
    {
        check_owners(a, b, x, y, threshold, salt, probe);
        assert(false);
    }

    // Exercise the same signed operations against the canonical EntryPoint, including both boundaries.
    function testRecoveryAtEntryPoint() public {
        _start();
        bytes memory config = _singleOwner(NEW_OWNER, 0);
        PackedUserOperation memory op = _signed(account, PERMISSION, 1, _rotation(config));
        _submit(_creation(account, PERMISSION, op.callData, op.nonce, 0));
        vm.warp(110);
        vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA22 expired or not due"));
        _submit(op);
        vm.warp(130);
        _submit(op);
        _root(account, config);
    }
}
