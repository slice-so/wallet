// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {AccountOwners} from "../../src/base/AccountOwners.sol";
import {KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {ScopedCallPolicy} from "../../src/policies/ScopedCallPolicy.sol";
import {TimelockPolicy} from "../../src/policies/TimelockPolicy.sol";
import {WeightedValidator} from "../../src/validators/WeightedValidator.sol";
import {CallRecorder} from "../utils/KernelV4Harness.sol";
import {GuardianSignatures} from "./GuardianSignatures.sol";
import {WeightedOwnersFixture} from "./WeightedOwnersFixture.sol";

/// @dev An account on the released Kernel as Slice creates it: BOB's passkey is its root's one owner, and one guardian
///      can recover it.
abstract contract AccountOwnersFixture is WeightedOwnersFixture {
    uint256 internal constant GUARDIAN = 0x6A01;
    bytes4 internal constant OWNERS = AccountOwners.accountOwners.selector;
    uint256 internal constant SCOPED_HOOK = 11;
    uint256 internal constant FALLBACK = 3;

    CallRecorder internal recorder;
    TimelockPolicy internal timelock;
    KernelInstall[] internal packages;
    address internal account;

    function setUp() public virtual {
        _deployKernelV4();
        _owners();
        recorder = new CallRecorder();
        timelock = new TimelockPolicy();
        _pushRoot(packages, address(validator), _config(BOB, 1));
        KernelInstall[3] memory recovery =
            _recoveryPackages(address(new ScopedCallPolicy()), address(timelock), address(signer), _guardian());
        for (uint256 i; i < recovery.length; i++) {
            packages.push(recovery[i]);
        }
        account = _accountAddress(packages, 0);
    }

    function _create() internal {
        kernelFactory.deploy(packages, 0);
    }

    function _toValidator(bytes memory data) internal view returns (bytes memory) {
        return _single(address(validator), 0, data);
    }

    function _record() internal view returns (bytes memory) {
        return _single(address(recorder), 0, abi.encodeCall(CallRecorder.record, (1, address(this))));
    }

    function _signed(uint256 key, bytes memory callData) internal view returns (PackedUserOperation memory op) {
        op = _op(account, ENTRY_POINT.getNonce(account, 0), "", callData);
        op.signature = _rootSignature(op, key, 1, validator.installHash(account));
    }

    /// @dev BOB's operation, which must run.
    function _send(bytes memory callData) internal {
        assertTrue(_runs(_signed(BOB, callData)), "the operation failed");
    }

    function _signs(uint256 key) internal returns (bool) {
        return _runs(_signed(key, _record()));
    }

    /// @dev Whether EntryPoint takes `op` and its call succeeds.
    function _runs(PackedUserOperation memory op) internal returns (bool ran) {
        vm.recordLogs();
        try this.submit(op) {}
        catch {
            return false;
        }
        Vm.Log[] memory logs = vm.getRecordedLogs();
        for (uint256 i; i < logs.length; i++) {
            if (logs[i].topics[0] != IEntryPoint.UserOperationEvent.selector) continue;
            (, ran,,) = abi.decode(logs[i].data, (uint256, bool, uint256, uint256));
        }
    }

    function submit(PackedUserOperation calldata op) external {
        _submit(op);
    }

    function _guardian() internal pure returns (bytes memory) {
        address[] memory ids = new address[](1);
        uint24[] memory weights = new uint24[](1);
        (ids[0], weights[0]) = (vm.addr(GUARDIAN), 1);
        return GuardianSignatures.config(ids, weights, 1, bytes32(0));
    }

    /// @dev The guardian proposes CAROL as the root's owner, and executes it once its delay has passed.
    function _recover() internal returns (bool) {
        address[] memory targets = new address[](2);
        bytes[] memory data = new bytes[](2);
        (targets[0], targets[1]) = (address(validator), address(validator));
        data[0] = abi.encodeCall(WeightedValidator.onUninstall, (""));
        data[1] = abi.encodeCall(WeightedValidator.onInstall, (_config(CAROL, 1)));
        PackedUserOperation memory execute =
            _op(account, _permissionNonce(PERMISSION, 1, true), "", _batch(targets, data));
        bytes memory proposal = abi.encodeCall(TimelockPolicy.createProposal, (ID, execute.callData, execute.nonce));
        PackedUserOperation memory propose =
            _op(account, _permissionNonce(PERMISSION, 0, true), "", _single(address(timelock), 0, proposal));
        if (!_runs(_byGuardian(propose))) return false;
        vm.warp(block.timestamp + 3 days + 1);
        return _runs(_byGuardian(execute));
    }

    function _byGuardian(PackedUserOperation memory op) internal view returns (PackedUserOperation memory) {
        bytes32 digest = GuardianSignatures.finalDigest(address(signer), _signingHash(op), keccak256(_guardian()), true);
        op.signature = _permissionSignature(2, GuardianSignatures.sign(GUARDIAN, digest));
        return op;
    }
}
