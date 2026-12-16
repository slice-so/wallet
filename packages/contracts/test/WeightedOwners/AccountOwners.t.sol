// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {ACCOUNT_OWNERS_SLOT, AccountOwners} from "../../src/base/AccountOwners.sol";
import {KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {WeightedValidator} from "../../src/validators/WeightedValidator.sol";
import {Erc7562Trace} from "../utils/Erc7562Trace.sol";
import {FRAME_ENTRY_POINT} from "../utils/FrameTest.sol";
import {IKernelV4Account} from "../utils/KernelV4Harness.sol";
import {AccountOwnersFixture} from "./AccountOwnersFixture.sol";

/// @dev Any other root an account may take in place of WeightedValidator.
contract AnotherRoot {
    function onInstall(bytes calldata) external payable {}
    function onUninstall(bytes calldata) external payable {}
}

/// @notice An account keeps its root's owners in its own storage, the only place they are: who may change them, and what
///         its creation guarantees. `Frames/FrameAdoption.t.sol` has what else the account runs read them.
contract AccountOwnersTest is AccountOwnersFixture {
    // ==================== where the owners are ====================

    function test_theStorageSitsAtItsErc7201Slot() public pure {
        assertEq(
            ACCOUNT_OWNERS_SLOT,
            keccak256(abi.encode(uint256(keccak256("slice.wallet.owners")) - 1)) & ~bytes32(uint256(0xff))
        );
    }

    /// @dev From the account's creation on, through each kind of change and a recovery.
    function test_theValidatorNeverUsesStorage() public {
        vm.record();
        PackedUserOperation memory op = _op(account, 0, _initCode(packages, 0), _record());
        op.signature = _rootSignature(op, BOB, 1, _configHash(BOB, 1));
        _submit(op);
        _send(_toValidator(abi.encodeCall(WeightedValidator.addOwner, (_owner(CAROL, 1), 1))));
        _send(_toValidator(abi.encodeCall(WeightedValidator.setWeight, (_owner(CAROL, 1), 2))));
        _send(_toValidator(abi.encodeCall(WeightedValidator.setThreshold, (2))));
        vm.startPrank(account);
        validator.setThreshold(1);
        validator.removeOwner(_owner(CAROL, 1));
        validator.onUninstall("");
        validator.onInstall(_config(ALICE, 0));
        vm.stopPrank();
        (bytes32[] memory reads, bytes32[] memory writes) = vm.accesses(address(validator));
        assertEq(reads.length + writes.length, 0);
        (reads, writes) = vm.accesses(account);
        assertGt(writes.length, 0);
    }

    /// @dev An account that never changed its owners pays for no slot of its state: its install hash is its state too.
    function test_theStateTakesASlotFromTheFirstChangeOn() public {
        bytes32 slot = bytes32(uint256(ACCOUNT_OWNERS_SLOT) + 2);
        _create();
        bytes32 installed = _configHash(BOB, 1);
        assertEq(vm.load(account, slot), 0);
        assertEq(validator.configurationHash(account), installed);

        bytes memory change = abi.encodeCall(WeightedValidator.addOwner, (_owner(CAROL, 1), 1));
        _send(_toValidator(change));
        bytes32 state = keccak256(abi.encode(installed, keccak256(change)));
        assertEq(vm.load(account, slot), state);
        assertEq(validator.configurationHash(account), state);
        assertEq(validator.installHash(account), installed);

        change = abi.encodeCall(WeightedValidator.setThreshold, (2));
        _send(_toValidator(change));
        assertEq(validator.configurationHash(account), keccak256(abi.encode(state, keccak256(change))));
        assertEq(validator.installHash(account), keccak256(abi.encode(installed, keccak256(change))));
    }

    /// @dev A first change that also moves the install hash hashes the one both were, for both.
    function test_aFirstChangeThatRekeysMovesBothHashesAlike() public {
        _create();
        bytes memory change = abi.encodeCall(WeightedValidator.setThreshold, (1));
        _send(_toValidator(change));
        bytes32 moved = keccak256(abi.encode(_configHash(BOB, 1), keccak256(change)));
        assertEq(validator.installHash(account), moved);
        assertEq(validator.configurationHash(account), moved);
    }

    /// @dev An uninstall names the state it ends, and leaves none of it to a later install.
    function test_anUninstallEndsTheState() public {
        _create();
        _send(_toValidator(abi.encodeCall(WeightedValidator.addOwner, (_owner(CAROL, 1), 1))));
        vm.startPrank(account);
        vm.expectEmit(address(validator));
        emit WeightedValidator.ConfigurationRemoved(account, validator.configurationHash(account));
        validator.onUninstall("");
        assertEq(validator.configurationHash(account), 0);
        validator.onInstall(_config(ALICE, 1));
        assertEq(validator.configurationHash(account), _configHash(ALICE, 1));
        vm.expectEmit(address(validator));
        emit WeightedValidator.ConfigurationRemoved(account, _configHash(ALICE, 1));
        validator.onUninstall("");
        vm.stopPrank();
    }

    /// @dev ERC-7562 for the account itself, which now runs the validator's code: creation, then an operation.
    function test_theAccountsOwnFramesKeepToErc7562() public {
        PackedUserOperation memory op = _op(account, 0, _initCode(packages, 0), _record());
        op.signature = _rootSignature(op, BOB, 1, _configHash(BOB, 1));
        for (uint256 i; i < 2; i++) {
            Erc7562Trace.Report memory report = Erc7562Trace.inspect(_traceValidation(op), account, account);
            assertGt(report.reads, 0);
            assertFalse(report.usedBlockedOpcode, vm.toString(uint256(report.blockedOpcode)));
            assertFalse(report.touchedEmptyAccount, vm.toString(report.emptyAccount));
            op = _op(account, 0, "", _record());
            op.signature = _rootSignature(op, BOB, 1, _configHash(BOB, 1));
        }
    }

    /// @dev What an account without them answers: one not deployed, and a contract that is no account of this root.
    function test_anAddressWithoutOwnersHasNone() public {
        address[3] memory others = [account, address(recorder), makeAddr("key")];
        for (uint256 i; i < others.length; i++) {
            assertFalse(validator.isInitialized(others[i]));
            assertEq(validator.installHash(others[i]), 0);
            assertEq(validator.configurationHash(others[i]), 0);
            (uint24 weight,, bool removed) = validator.owners(_owner(BOB, 1), others[i]);
            assertEq(weight, 0);
            assertFalse(removed);
            (uint24 total, uint24 threshold,, uint16 count) = validator.weightedStorage(others[i]);
            assertEq(uint256(total) + threshold + count, 0);
        }
    }

    // ==================== who changes them ====================

    /// @dev Anyone reads them, and nobody but the validator changes them, which acts for its caller alone: not a
    ///      stranger, the account calling itself, EntryPoint, the frame entry point or another validator.
    function test_onlyTheValidatorChangesThem() public {
        _create();
        bytes[3] memory changes = [
            abi.encodeCall(WeightedValidator.addOwner, (_owner(CAROL, 1), 1)),
            abi.encodeCall(WeightedValidator.onUninstall, ("")),
            abi.encodeCall(WeightedValidator.onInstall, (_config(CAROL, 1)))
        ];
        address[5] memory callers =
            [address(0xBAD), account, address(ENTRY_POINT), FRAME_ENTRY_POINT, address(new WeightedValidator())];
        for (uint256 i; i < callers.length; i++) {
            for (uint256 j; j < changes.length; j++) {
                vm.prank(callers[i]);
                vm.expectRevert(AccountOwners.OnlyValidator.selector);
                AccountOwners(account).accountOwners(address(0), changes[j]);
            }
            vm.prank(callers[i]);
            (bool ok,) = account.call(abi.encodeCall(AccountOwners.accountOwners, (_owner(BOB, 1), "")));
            assertTrue(ok, "anyone reads them");
        }
        // Through the validator, a stranger reaches its own account only, and has none.
        vm.prank(address(0xBAD));
        vm.expectRevert();
        validator.addOwner(_owner(CAROL, 1), 1);
        assertEq(validator.configurationHash(account), _configHash(BOB, 1));
    }

    function test_onlyTheOwnersKeysOperate() public {
        _create();
        assertFalse(_signs(CAROL));
        assertTrue(_signs(BOB));
        _send(_toValidator(abi.encodeCall(WeightedValidator.addOwner, (_owner(CAROL, 1), 1))));
        assertTrue(_signs(CAROL));
        _send(_toValidator(abi.encodeCall(WeightedValidator.removeOwner, (_owner(CAROL, 1)))));
        assertFalse(_signs(CAROL));
    }

    /// @dev One approval, as a device's is, takes one read of the account's owners.
    function test_oneApprovalReadsTheOwnersOnce() public {
        _create();
        PackedUserOperation memory op = _signed(BOB, _record());
        bytes32 hash = ENTRY_POINT.getUserOpHash(op);
        vm.expectCall(account, abi.encodePacked(OWNERS), 1);
        vm.prank(address(ENTRY_POINT));
        assertEq(IKernelV4Account(account).validateUserOp(op, hash, 0), 0);
    }

    // ==================== creation ====================

    /// @dev Whatever gas its creator gives, an account exists with its owners or doesn't exist: nobody can leave one
    ///      without them at the address it will always have. With many owners and no recovery, an owners' install that
    ///      runs out of gas leaves enough for the rest of the creation, which must fail with it.
    function test_anAccountIsNeverCreatedWithoutItsOwners() public {
        delete packages;
        _pushRoot(packages, address(validator), _manyOwners(150));
        account = _accountAddress(packages, 0);
        uint256 enough = 8_000_000;
        uint256 short = 30_000;
        while (enough - short > 1) {
            uint256 middle = (enough + short) / 2;
            if (_createsWith(middle)) enough = middle;
            else short = middle;
        }
        // From half the gas the creation takes to a little more than all of it.
        for (uint256 gasGiven = enough / 2; gasGiven < enough + 50_000; gasGiven += 24_001) {
            assertEq(_createsWith(gasGiven), gasGiven >= enough);
        }
    }

    /// @dev Whether `gasGiven` creates the account, which then has its owners.
    function _createsWith(uint256 gasGiven) private returns (bool created) {
        uint256 snapshot = vm.snapshotState();
        (created,) = _deployWith(gasGiven);
        assertEq(validator.isInitialized(account), created);
        assertEq(account.code.length != 0, created);
        vm.revertToState(snapshot);
    }

    function _manyOwners(uint256 count) private pure returns (bytes memory) {
        address[] memory owners = new address[](count);
        uint24[] memory weights = new uint24[](count);
        for (uint256 i; i < count; i++) {
            (owners[i], weights[i]) = (address(uint160(0x10000 + i)), 1);
        }
        return abi.encode(owners, weights, uint24(1), bytes32(0));
    }

    function test_ownersTheValidatorRefusesCreateNoAccount() public {
        packages[3].moduleData = hex"c0ffee";
        (bool created, bytes memory reason) = _deployWith(2_000_000);
        assertFalse(created);
        assertEq(bytes4(reason), bytes4(keccak256("ModuleInstallFailed()")));
    }

    /// @dev The wallet SDK simulates an account's first operation with the validator's code replaced by one that answers
    ///      zero to every call (`sliceWalletSimulationValidatorCode`): the four installs must run on it too.
    function test_theSdksSimulationStillCreatesTheAccount() public {
        vm.etch(address(validator), hex"600060005260206000f3");
        _submit(_op(account, 0, _initCode(packages, 0), _record()));
        assertGt(account.code.length, 0);
        assertEq(recorder.callCount(), 1);
    }

    /// @dev The owners' install takes the selector of a function Kernel itself has, so that fallback is never reached.
    function test_nothingReachesTheOwnersInstallFallback() public {
        _create();
        bytes memory call = abi.encodeCall(IKernelV4Account.initialize, (packages));
        address[3] memory callers = [address(0xBAD), account, address(ENTRY_POINT)];
        vm.expectCall(address(validator), abi.encodePacked(IKernelV4Account.initialize.selector), 0);
        for (uint256 i; i < callers.length; i++) {
            vm.prank(callers[i]);
            (bool ok,) = account.call(call);
            assertFalse(ok);
        }
    }

    /// @dev The one thing an account must never do: taken off its `accountOwners`, it reads no owner, so nothing
    ///      validates and its guardians can't install others. The SDK refuses to sign it.
    function test_anAccountWithoutItsOwnersFallbackIsLocked() public {
        _create();
        KernelInstall[] memory root = _rootInstalls(address(validator), "");
        address[] memory targets = new address[](2);
        bytes[] memory data = new bytes[](2);
        (targets[0], targets[1]) = (account, account);
        data[0] = _uninstall(SCOPED_HOOK, root[2].internalData);
        data[1] = _uninstall(FALLBACK, abi.encodePacked(OWNERS));
        _send(_batch(targets, data));
        assertFalse(_signs(BOB));
        assertFalse(_recover());
    }

    // ==================== leaving the root and returning to it ====================

    /// @dev Kernel ignores an uninstall that fails, so an account that leaves this root with too little gas to remove
    ///      its owners keeps them all. No later install gives them the root back without naming them, at any gas.
    function test_ownersARemovalLeftBehindNeverReturnUnnamed() public {
        delete packages;
        _pushRoot(packages, address(validator), _manyOwners(200));
        account = _accountAddress(packages, 0);
        _create();
        bytes memory leave = _setRoot(address(new AnotherRoot()), "");
        uint256 gasGiven = 200_000;
        while (!_calls(leave, gasGiven)) gasGiven += 20_000;
        assertEq(validator.installHash(account), keccak256(_manyOwners(200)), "nothing was left behind");

        bytes memory unnamed = _setRoot(address(validator), "");
        for (gasGiven = 20_000; gasGiven < 600_000; gasGiven += 5_000) {
            assertFalse(_calls(unnamed, gasGiven));
        }
        bytes memory named = _setRoot(address(validator), _config(CAROL, 1));
        assertFalse(_calls(named, 10_000_000), "others join them");
        vm.prank(account);
        validator.onUninstall("");
        assertTrue(_calls(named, 10_000_000));
        assertTrue(_signs(CAROL));
    }

    /// @dev The account keeps its `accountOwners` when it leaves this root, so it returns through the validator alone,
    ///      with its new owners, and never without any.
    function test_anAccountReturnsToThisRootWithOwners() public {
        _create();
        assertTrue(_calls(_setRoot(address(new AnotherRoot()), ""), 10_000_000));
        assertFalse(validator.isInitialized(account));
        assertFalse(_calls(_setRoot(address(validator), ""), 10_000_000));
        assertTrue(_calls(_setRoot(address(validator), _config(CAROL, 1)), 10_000_000));
        assertFalse(_signs(BOB));
        assertTrue(_signs(CAROL));
    }

    // ==================== helpers ====================

    /// @dev `root` alone as the root, in place of the current one, which Kernel uninstalls.
    function _setRoot(address root, bytes memory data) private pure returns (bytes memory) {
        KernelInstall[] memory installs = new KernelInstall[](1);
        installs[0] = KernelInstall({moduleType: 1, module: root, moduleData: data, internalData: ""});
        return abi.encodeWithSignature("setRoot((uint256,address,bytes,bytes)[],bool,bytes)", installs, true, "");
    }

    /// @dev Whether the account's call to itself succeeds with `gasGiven`.
    function _calls(bytes memory data, uint256 gasGiven) private returns (bool ok) {
        vm.prank(account);
        (ok,) = account.call{gas: gasGiven}(data);
    }

    function _deployWith(uint256 gasGiven) private returns (bool created, bytes memory answer) {
        return address(kernelFactory).call{gas: gasGiven}(abi.encodeCall(kernelFactory.deploy, (packages, 0)));
    }

    function _uninstall(uint256 moduleType, bytes memory internalData) private view returns (bytes memory) {
        return abi.encodeWithSignature(
            "uninstallModule(uint256,address,bytes)",
            moduleType,
            address(validator),
            abi.encode(bytes(""), internalData)
        );
    }
}
