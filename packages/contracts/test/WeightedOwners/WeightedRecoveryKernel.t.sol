// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {WeightedValidator} from "../../src/validators/WeightedValidator.sol";
import {WeightedSigner} from "../../src/signers/WeightedSigner.sol";
import {TimelockPolicy} from "../../src/policies/TimelockPolicy.sol";
import {ScopedCallPolicy} from "../../src/policies/ScopedCallPolicy.sol";
import {LeanSphincsAdapter} from "../../src/verifiers/LeanSphincsAdapter.sol";
import {LeanSphincsTestSigner} from "../utils/LeanSphincsTestSigner.sol";
import {GuardianSignatures} from "./GuardianSignatures.sol";
import {WeightedOwnersFixture} from "./WeightedOwnersFixture.sol";

/// @dev Slice ID's recovery permission on Kernel v4: ScopedCallPolicy admitting the proposal and
///      the root's rotation, TimelockPolicy, and WeightedSigner holding the guardians, Ethereum
///      keys, under the salt of the setup's generation (zero for the first).
contract WeightedRecoveryKernelTest is WeightedOwnersFixture {
    uint256 private constant GUARDIAN_A = 0x6a01;
    uint256 private constant GUARDIAN_B = 0x6a02;
    uint256 private constant GUARDIAN_C = 0x6a03;

    TimelockPolicy private timelock;
    ScopedCallPolicy private calls;
    KernelInstall[] private packages;
    address private account;
    LeanSphincsAdapter private leanVerifier;
    /// @dev The recovery code guardian's leanSPHINCS key.
    LeanSphincsTestSigner private lean;

    function setUp() public {
        _deployKernelV4();
        _owners();
        timelock = new TimelockPolicy();
        calls = new ScopedCallPolicy();
        _create(_config(ALICE, 0));
    }

    function testExistingGuardiansRecoverWeightedRootAfterDelayOnTwoChains() public {
        (PackedUserOperation memory propose, PackedUserOperation memory execute) = _recovery(true);
        _finalize(propose, ALICE, _configHash(ALICE, 0));
        _finalize(execute, ALICE, _configHash(ALICE, 0));
        uint256 snapshot = vm.snapshotState();
        uint256[2] memory chains = [uint256(1), uint256(8453)];
        for (uint256 i; i < chains.length; i++) {
            vm.revertToState(snapshot);
            vm.chainId(chains[i]);
            _submit(propose);
            (TimelockPolicy.ProposalStatus status, uint256 afterTime,) =
                timelock.getProposal(account, execute.callData, execute.nonce, ID, account);
            assertEq(uint256(status), uint256(TimelockPolicy.ProposalStatus.Pending));
            assertEq(afterTime, block.timestamp + 3 days);
            vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA22 expired or not due"));
            _submit(execute);
            vm.warp(afterTime + 1);
            _submit(execute);
            assertEq(validator.configurationHash(account), _configHash(CAROL, 1));
            (uint24 oldWeight,,) = validator.owners(_owner(BOB, 1), account);
            (uint24 newWeight,,) = validator.owners(_owner(CAROL, 1), account);
            assertEq(oldWeight, 0);
            assertEq(newWeight, 1);
            PackedUserOperation memory op = _op(account, 0, "", _single(address(0xBEEF), 0, ""));
            op.signature = _rootSignature(op, BOB, 1, _configHash(CAROL, 1));
            vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA24 signature error"));
            _submit(op);
            op.signature = _rootSignature(op, CAROL, 1, _configHash(CAROL, 1));
            _submit(op);
        }
    }

    /// @dev A root left empty (here by a lone `onUninstall` of its own) still recovers with one
    ///      proposal: the rotation's `onUninstall` of the empty configuration is a no-op.
    function testRecoveryRestoresARootLeftEmpty() public {
        kernelFactory.deploy(packages, 0);
        PackedUserOperation memory empty =
            _op(account, 0, "", _single(address(validator), 0, abi.encodeCall(WeightedValidator.onUninstall, (""))));
        empty.signature = _rootSignature(empty, BOB, 1, _configHash(BOB, 1));
        _submit(empty);
        assertFalse(validator.isInitialized(account));

        (PackedUserOperation memory propose, PackedUserOperation memory execute) = _recovery(false);
        _finalize(propose, ALICE, _configHash(ALICE, 0));
        _finalize(execute, ALICE, _configHash(ALICE, 0));
        _submit(propose);
        vm.warp(block.timestamp + 3 days + 1);
        _submit(execute);

        assertEq(validator.configurationHash(account), _configHash(CAROL, 1));
        (uint24 weight,,) = validator.owners(_owner(CAROL, 1), account);
        assertEq(weight, 1);
        PackedUserOperation memory op = _op(account, _rootNonce(1, false), "", _single(address(0xBEEF), 0, ""));
        op.signature = _rootSignature(op, CAROL, 1, _configHash(CAROL, 1));
        _submit(op);
    }

    /// @dev Two of three guardians recover a counterfactual account on every chain: one approves
    ///      each operation's proposal, the other signs it last, binding its hash, and the same two
    ///      replayable operations run on both chains.
    function testTwoOfThreeGuardiansRecoverOnTwoChains() public {
        bytes memory guardians = _threeGuardians(2, bytes32(0));
        _create(guardians);
        bytes32 configuration = keccak256(guardians);
        (PackedUserOperation memory propose, PackedUserOperation memory execute) = _recovery(true);
        _approveAndFinalize(propose, GUARDIAN_A, GUARDIAN_C, configuration);
        _approveAndFinalize(execute, GUARDIAN_A, GUARDIAN_C, configuration);

        uint256 snapshot = vm.snapshotState();
        uint256[2] memory chains = [uint256(1), uint256(8453)];
        for (uint256 i; i < chains.length; i++) {
            vm.revertToState(snapshot);
            vm.chainId(chains[i]);
            _submit(propose);
            assertEq(signer.configurationHash(ID, account), configuration);
            vm.warp(block.timestamp + 3 days + 1);
            _submit(execute);
            assertEq(validator.configurationHash(account), _configHash(CAROL, 1));
        }
    }

    /// @dev Whoever signs an execution last, it charges the account nothing. Guardian A asked and B approved, and
    ///      their execution ran on one chain. On another, C completes B's same approval with a fee of its own: it is
    ///      refused, the account keeps its ETH and A's execution runs. So too where one guardian is enough.
    function testNoGuardianFinishesARecoveryAtTheAccountsExpense() public {
        _finishBeforeTheOthers(2);
        _finishBeforeTheOthers(1);
    }

    function _finishBeforeTheOthers(uint24 threshold) private {
        bytes memory guardians = _threeGuardians(threshold, bytes32(0));
        _create(guardians);
        (PackedUserOperation memory propose, PackedUserOperation memory execute) = _recovery(true);
        (, PackedUserOperation memory charging) = _recovery(true);
        _withFees(charging, 100 gwei, 100 gwei);
        _signLast(propose, threshold, GUARDIAN_A, keccak256(guardians));
        _signLast(execute, threshold, GUARDIAN_A, keccak256(guardians));
        _signLast(charging, threshold, GUARDIAN_C, keccak256(guardians));

        uint256 snapshot = vm.snapshotState();
        vm.chainId(1);
        _submit(propose);
        vm.warp(block.timestamp + 3 days + 1);
        _submit(execute);
        vm.revertToState(snapshot);

        vm.chainId(8453);
        vm.deal(account, 1 ether);
        _submit(propose);
        vm.warp(block.timestamp + 3 days + 1);
        vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA24 signature error"));
        _submit(charging);
        _submit(execute);
        assertEq(validator.configurationHash(account), _configHash(CAROL, 1));
        assertEq(account.balance, 1 ether);
    }

    /// @dev `last` signs `op` last, after B's approval where the threshold takes two.
    function _signLast(PackedUserOperation memory op, uint24 threshold, uint256 last, bytes32 configuration)
        private
        view
    {
        if (threshold == 2) _approveAndFinalize(op, GUARDIAN_B, last, configuration);
        else _finalize(op, last, configuration);
    }

    /// @dev One guardian's weight below the threshold proposes nothing, alone or approving twice
    ///      under the final signature: the final signer counts once.
    function testOneGuardianBelowTheThresholdCannotPropose() public {
        bytes memory guardians = _threeGuardians(2, bytes32(0));
        _create(guardians);
        bytes32 configuration = keccak256(guardians);
        (PackedUserOperation memory propose,) = _recovery(true);

        _finalize(propose, GUARDIAN_B, configuration);
        vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA24 signature error"));
        _submit(propose);

        _approveAndFinalize(propose, GUARDIAN_B, GUARDIAN_B, configuration);
        vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA24 signature error"));
        _submit(propose);
    }

    /// @dev A guardian that is a recovery code, as Slice ID sets one up: its leanSPHINCS key alone, an ERC-7913
    ///      signer under the leanSPHINCS verifier, at weight 1 under the threshold 1. It signs each operation's final
    ///      hash in its one approval, and it recovers; a secp256k1 key's approval, another leanSPHINCS key's
    ///      signature under its signer, or its own signature of another hash doesn't.
    function testARecoveryCodeGuardianRecoversWithItsLeanSphincsKeyAlone() public {
        bytes32 configuration = _createWithRecoveryCode();
        (PackedUserOperation memory propose, PackedUserOperation memory execute) = _recovery(true);
        bytes memory key = abi.encodePacked(lean.publicKey());
        bytes32 finalHash = GuardianSignatures.finalDigest(address(signer), _signingHash(propose), configuration, true);
        LeanSphincsTestSigner other = _leanSphincsKey(keccak256("another recovery code"));
        bytes[3] memory refused = [
            GuardianSignatures.sign(GUARDIAN_A, finalHash),
            _keyApproval(address(leanVerifier), key, _leanSphincsSignature(other, finalHash)),
            _keyApproval(address(leanVerifier), key, _leanSphincsSignature(lean, keccak256("another hash")))
        ];
        for (uint256 i; i < refused.length; i++) {
            propose.signature = _permissionSignature(2, refused[i]);
            vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA24 signature error"));
            _submit(propose);
        }

        propose.signature =
            _permissionSignature(2, _keyApproval(address(leanVerifier), key, _leanSphincsSignature(lean, finalHash)));
        _submit(propose);
        finalHash = GuardianSignatures.finalDigest(address(signer), _signingHash(execute), configuration, true);
        execute.signature =
            _permissionSignature(2, _keyApproval(address(leanVerifier), key, _leanSphincsSignature(lean, finalHash)));
        vm.warp(block.timestamp + 3 days + 1);
        _submit(execute);
        assertEq(validator.configurationHash(account), _configHash(CAROL, 1));
    }

    /// @dev Creates the account with the recovery code guardian alone, returning the guardians' configuration hash.
    function _createWithRecoveryCode() private returns (bytes32) {
        vm.pauseGasMetering();
        leanVerifier = new LeanSphincsAdapter();
        lean = new LeanSphincsTestSigner(keccak256("recovery code"));
        vm.resumeGasMetering();
        address[] memory guardians = new address[](1);
        uint24[] memory weights = new uint24[](1);
        (guardians[0], weights[0]) = (_keyId(address(leanVerifier), abi.encodePacked(lean.publicKey())), 1);
        bytes memory guardianConfig = GuardianSignatures.config(guardians, weights, 1, bytes32(0));
        _create(guardianConfig);
        return keccak256(guardianConfig);
    }

    /// @dev Approvals bind the configuration hash: the same guardians under another generation's
    ///      salt sign for another configuration, which this account doesn't hold. An approval
    ///      before the last then recovers no guardian, and the signer reverts; a last one alone
    ///      fails softly.
    function testApprovalsForAnotherGenerationOfTheSameGuardiansFail() public {
        bytes memory guardians = _threeGuardians(2, bytes32(0));
        _create(guardians);
        bytes32 other = keccak256(_threeGuardians(2, bytes32(uint256(1))));
        (PackedUserOperation memory propose,) = _recovery(true);
        _approveAndFinalize(propose, GUARDIAN_A, GUARDIAN_C, other);
        vm.expectRevert(
            abi.encodeWithSelector(
                IEntryPoint.FailedOpWithRevert.selector,
                0,
                "AA23 reverted",
                abi.encodeWithSelector(WeightedSigner.ZeroWeightSigner.selector)
            )
        );
        _submit(propose);

        _create(_config(ALICE, 0));
        (propose,) = _recovery(true);
        _finalize(propose, ALICE, keccak256(_config(ALICE, 0, bytes32(uint256(1)))));
        vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA24 signature error"));
        _submit(propose);
    }

    /// @dev The wallet SDK's guardian approvals (`protocol/recoveryGuardians.test.ts`) for the same
    ///      inputs: keys 0xA11CE, 0xB0B and 0xC0C at weight 1 and threshold 2 under the first
    ///      generation's salt, permission 0x5ec0e7ed of account 0xacc0, a replayable nonce, on
    ///      chain 8453 and WeightedSigner's manifest address.
    function testGuardianDigestsAreTheSdks() public {
        vm.chainId(8453);
        address module =
            vm.parseJsonAddress(vm.readFile("deployments/addresses.json"), ".contracts.weightedSigner.address");
        uint256[] memory keys = new uint256[](3);
        (keys[0], keys[1], keys[2]) = (0xA11CE, 0xB0B, 0xC0C);
        keys = GuardianSignatures.sortByAddress(keys);
        address[] memory guardians = new address[](3);
        uint24[] memory weights = new uint24[](3);
        for (uint256 i; i < keys.length; i++) {
            guardians[i] = vm.addr(keys[i]);
            weights[i] = 1;
        }
        bytes32 configuration = keccak256(GuardianSignatures.config(guardians, weights, 2, bytes32(0)));
        assertEq(configuration, 0xa5abc3874b84660be9cfd22be90794258e9fba85dc5d23902dc3a69dee8b99b1);
        uint256 nonce = uint256(0x40) << 248 | uint256(0x02) << 240 | uint256(0x5ec0e7ed) << 208 | 7;
        assertEq(
            GuardianSignatures.proposalDigest(
                module, address(0xacc0), bytes32(bytes4(0x5ec0e7ed)), hex"e9ae5c53", nonce, configuration
            ),
            0x9dbb8951a516eb1abd2a8df26d2e66ded8d1f15125f87edaab29fe177af67be4
        );
        assertEq(
            GuardianSignatures.finalDigest(module, keccak256("operation"), configuration, true),
            0x0a95cc7446f99757897c9f0123cf35ff6a9d75644f8e75c312f7babb7282148b
        );
    }

    /// @dev The account `packages` create, with BOB's passkey as its root and `guardianConfig`'s
    ///      guardians as its recovery.
    function _create(bytes memory guardianConfig) private {
        delete packages;
        packages.push(_rootInstall(address(validator), _config(BOB, 1)));
        KernelInstall[3] memory recovery =
            _recoveryPackages(address(calls), address(timelock), address(signer), guardianConfig);
        for (uint256 i; i < recovery.length; i++) {
            packages.push(recovery[i]);
        }
        account = _accountAddress(packages, 0);
    }

    /// @dev The three guardians at weight 1 each, in ascending order, as the SDK installs them.
    function _threeGuardians(uint24 threshold, bytes32 salt) private pure returns (bytes memory) {
        uint256[] memory keys = new uint256[](3);
        (keys[0], keys[1], keys[2]) = (GUARDIAN_A, GUARDIAN_B, GUARDIAN_C);
        keys = GuardianSignatures.sortByAddress(keys);
        address[] memory guardians = new address[](3);
        uint24[] memory weights = new uint24[](3);
        for (uint256 i; i < keys.length; i++) {
            guardians[i] = vm.addr(keys[i]);
            weights[i] = 1;
        }
        return GuardianSignatures.config(guardians, weights, threshold, salt);
    }

    /// @dev The creation (deploying the account when `deploy`) and the execution, unsigned, both
    ///      replayable on the recovery permission's own nonces.
    function _recovery(bool deploy)
        private
        view
        returns (PackedUserOperation memory propose, PackedUserOperation memory execute)
    {
        execute = _op(account, _permissionNonce(PERMISSION, 1, true), "", _rotation());
        propose = _op(
            account,
            _permissionNonce(PERMISSION, 0, true),
            deploy ? _initCode(packages, 0) : bytes(""),
            _single(
                address(timelock),
                0,
                abi.encodeCall(TimelockPolicy.createProposal, (ID, execute.callData, execute.nonce))
            )
        );
    }

    function _rotation() private view returns (bytes memory) {
        address[] memory targets = new address[](2);
        targets[0] = address(validator);
        targets[1] = address(validator);
        bytes[] memory data = new bytes[](2);
        data[0] = abi.encodeCall(WeightedValidator.onUninstall, (""));
        data[1] = abi.encodeCall(WeightedValidator.onInstall, (_config(CAROL, 1)));
        return _batch(targets, data);
    }

    /// @dev `key` alone signs `op` last, under `configuration`.
    function _finalize(PackedUserOperation memory op, uint256 key, bytes32 configuration) private view {
        op.signature = _permissionSignature(
            2,
            GuardianSignatures.sign(
                key, GuardianSignatures.finalDigest(address(signer), _signingHash(op), configuration, true)
            )
        );
    }

    /// @dev `approver` approves `op`'s proposal, then `finalizer` signs it last, under `configuration`.
    function _approveAndFinalize(
        PackedUserOperation memory op,
        uint256 approver,
        uint256 finalizer,
        bytes32 configuration
    ) private view {
        op.signature = _permissionSignature(
            2,
            bytes.concat(
                GuardianSignatures.sign(
                    approver,
                    GuardianSignatures.proposalDigest(
                        address(signer), op.sender, ID, op.callData, op.nonce, configuration
                    )
                ),
                GuardianSignatures.sign(
                    finalizer, GuardianSignatures.finalDigest(address(signer), _signingHash(op), configuration, true)
                )
            )
        );
    }
}
