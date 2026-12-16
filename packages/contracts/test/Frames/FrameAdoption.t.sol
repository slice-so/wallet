// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {LeanSphincsAdapter} from "../../src/verifiers/LeanSphincsAdapter.sol";
import {WeightedValidator} from "../../src/validators/WeightedValidator.sol";
import {Erc7562Trace} from "../utils/Erc7562Trace.sol";
import {
    FRAME,
    FRAME_ENTRY_POINT,
    FrameClaim,
    FrameTest,
    FrameTx,
    LEANSPHINCS_VERIFIER,
    MODE_DEFAULT,
    MODE_PROOF,
    MODE_SENDER,
    SCOPE_BOTH,
    SCOPE_EXECUTION,
    SCOPE_NONE,
    SCOPE_PAYMENT,
    SECP256K1_VERIFIER
} from "../utils/FrameTest.sol";
import {IKernelV4Account} from "../utils/KernelV4Harness.sol";
import {AccountOwnersFixture} from "../WeightedOwners/AccountOwnersFixture.sol";
import {FrameModule} from "./FrameModule.sol";

/// @notice An account that exists today takes EIP-8141's frame transactions by adding one module: the same address,
///         Kernel, root and owners, and nothing copied. The cases are the FrameTx toolkit's for any account
///         (AccountTestSuite) and for several owners (MultisigAccount), on claims instead of signature entries.
contract FrameAdoptionTest is AccountOwnersFixture, FrameTest {
    bytes32 private constant SIG_HASH = keccak256("the frame transaction");
    /// @dev Stands for a pure verifier of passkeys, which proof frames will call.
    address private constant PASSKEY_PROOFS = address(0x7a55);
    bytes private constant LEAN_KEY = abi.encodePacked(keccak256("a device's leanSPHINCS key"), bytes4(0));
    /// @dev EIP-8141's public mempool: gas for all validation, and what the protocol's leanSPHINCS proof takes of it.
    uint256 private constant MAX_VERIFY_GAS = 100_000;
    uint256 private constant LEANSPHINCS_PROOF_GAS = 21_200;

    FrameModule private frames;
    address private leanVerifier;

    function setUp() public override {
        super.setUp();
        leanVerifier = address(new LeanSphincsAdapter());
        frames = new FrameModule(COMPOSITE_KEY_VERIFIER, P256_KEY_VERIFIER, PASSKEY_PROOFS, leanVerifier);
        _create();
    }

    // ==================== adding it ====================

    /// @dev One operation of the account's own, years later if need be. No new validator, owner or account code, and
    ///      the account's ERC-4337 operations go on as before.
    function test_aModuleAddedLaterReadsTheSameOwners() public {
        _refuses(_by(BOB), "not added yet");
        _enableFrames();
        _approves(_by(BOB), "the owner it was created with");
        _refuses(_by(CAROL), "no owner");
        _send(_toValidator(abi.encodeCall(WeightedValidator.addOwner, (_owner(CAROL, 1), 1))));
        _approves(_by(CAROL), "an owner added through ERC-4337");
        _send(_toValidator(abi.encodeCall(WeightedValidator.removeOwner, (_owner(CAROL, 1)))));
        _refuses(_by(CAROL), "a removed owner");
        assertTrue(_signs(BOB));
        assertFalse(_signs(CAROL));
    }

    function test_guardiansRecoveryReachesItAtOnce() public {
        _enableFrames();
        assertTrue(_recover());
        _refuses(_by(BOB), "recovered from");
        _approves(_by(CAROL), "recovered to");
        assertEq(validator.installHash(account), _configHash(CAROL, 1));
    }

    // ==================== what it approves ====================

    /// @dev The toolkit's three roles: the account pays for itself, a paymaster pays after it, or it pays for another
    ///      sender. It approves just what its frame allows.
    function test_itApprovesTheScopeItsFrameAllows() public {
        _enableFrames();
        FrameTx memory ctx = _by(BOB);
        ctx.flags = SCOPE_BOTH;
        assertApprovesFrame(account, ctx, "runs and pays for itself");
        ctx.flags = SCOPE_EXECUTION;
        assertApprovesFrame(account, ctx, "runs while a later paymaster pays");
        ctx.flags = SCOPE_NONE;
        assertRefusesFrame(account, ctx, "a frame that may approve nothing");

        ctx.sender = makeAddr("another sender");
        ctx.flags = SCOPE_PAYMENT;
        assertApprovesFrame(account, ctx, "pays for another sender");
        ctx.flags = SCOPE_BOTH;
        assertRefusesFrame(account, ctx, "never runs another sender's transaction");
    }

    function test_onlyItsOwnVerifyFrameApproves() public {
        _enableFrames();
        FrameTx memory ctx = _by(BOB);
        uint256[3] memory modes = [MODE_DEFAULT, MODE_SENDER, MODE_PROOF];
        for (uint256 i; i < modes.length; i++) {
            ctx.mode = modes[i];
            assertRefusesFrame(account, ctx, "another mode");
        }
        ctx = _by(BOB);
        ctx.target = makeAddr("another account");
        assertRefusesFrame(account, ctx, "called from another account's frame");

        ctx = _by(BOB);
        address[3] memory callers = [address(0xBAD), account, address(ENTRY_POINT)];
        for (uint256 i; i < callers.length; i++) {
            (bool ok,) = callAccountFrame(account, ctx, callers[i]);
            assertFalse(ok, "another caller");
        }
        assertApprovesFrame(account, ctx, "its own frame");
    }

    // ==================== whose proofs count ====================

    function test_countsEachOwnerOnceUpToTheThreshold() public {
        _enableFrames();
        _send(_toValidator(abi.encodeCall(WeightedValidator.addOwner, (vm.addr(ALICE), 1))));
        _send(_toValidator(abi.encodeCall(WeightedValidator.addOwner, (_owner(CAROL, 1), 1))));
        _send(_toValidator(abi.encodeCall(WeightedValidator.setThreshold, (2))));
        FrameClaim memory alice = FrameClaim(SECP256K1_VERIFIER, bytes32(uint256(uint160(vm.addr(ALICE)))), SIG_HASH);
        (bytes[] memory signers, FrameClaim[] memory claims) = _ascending(
            _pair(abi.encodePacked(vm.addr(ALICE)), _passkeyMember(BOB)), _pair(alice, _passkeyClaim(BOB, SIG_HASH))
        );
        FrameTx memory ctx = _signedBy(signers, claims);
        assertApprovesFrame(account, ctx, "an address and a passkey, two of three");

        _refuses(_by(BOB), "one of two");
        bytes[] memory selected = _pair(signers[0], signers[0]);
        assertRefusesFrame(account, _signedBy(selected, claims), "one owner twice");
        selected = _pair(signers[1], signers[0]);
        assertRefusesFrame(account, _signedBy(selected, claims), "not in ascending order");

        for (uint256 i; i < claims.length; i++) {
            ctx = _signedBy(signers, claims);
            ctx.claims[i].message = keccak256("another transaction");
            assertRefusesFrame(account, ctx, "a proof of another message");
            ctx.claims[i] = claims[1 - i];
            assertRefusesFrame(account, ctx, "an owner without a proof");
        }
    }

    /// @dev A Slice device is one owner made of a passkey and a leanSPHINCS key, and needs both, as it does today.
    function test_aDeviceNeedsBothItsKeys() public {
        _enableFrames();
        _addDevice();
        FrameTx memory ctx = _byDevice();
        assertApprovesFrame(account, ctx, "both its keys");
        for (uint256 i; i < 2; i++) {
            ctx = _byDevice();
            ctx.claims[i] = ctx.claims[1 - i];
            assertRefusesFrame(account, ctx, "one key alone");
            ctx = _byDevice();
            ctx.claims[i].key = keccak256("another key");
            assertRefusesFrame(account, ctx, "another device's key");
            ctx = _byDevice();
            ctx.claims[i].verifier = address(0xBAD);
            assertRefusesFrame(account, ctx, "a verifier nobody chose");
        }
    }

    /// @dev An owner whose composite key asks for no member's signature: anyone would sign for it.
    function test_aKeyThatAsksForNoSignatureApprovesNothing() public {
        _enableFrames();
        bytes[] memory signers = new bytes[](1);
        signers[0] = abi.encodePacked(COMPOSITE_KEY_VERIFIER, hex"0000");
        _send(_toValidator(abi.encodeCall(WeightedValidator.addOwner, (_id(signers[0]), 1))));
        assertRefusesFrame(account, _signedBy(signers, new FrameClaim[](0)), "no signature");
    }

    // ==================== the public mempool ====================

    /// @dev EIP-8141's public mempool lets a transaction's validation read no storage but its sender's, write none,
    ///      and use no opcode that reads the block.
    function test_aFrameReadsNoStorageButTheAccounts() public {
        _enableFrames();
        _addDevice();
        FrameTx memory ctx = _byDevice();
        address sender = account;
        _startTrace();
        (bool ok,) = callAccountFrame(sender, ctx);
        Vm.DebugStep[] memory steps = vm.stopAndReturnDebugTraceRecording();
        assertTrue(ok);
        Erc7562Trace.Report memory report = Erc7562Trace.inspect(steps, sender, sender);
        assertEq(report.writes, 0);
        assertGt(report.reads, 0);
        assertFalse(report.usedBlockedOpcode, vm.toString(uint256(report.blockedOpcode)));
        assertFalse(report.touchedEmptyAccount, vm.toString(report.emptyAccount));
        // What the simulated opcodes keep in storage, the transaction itself holds.
        for (uint256 i; i < steps.length; i++) {
            if (steps[i].opcode != 0x54 || steps[i].contractAddr == sender) continue;
            assertEq(steps[i].contractAddr, address(FRAME), "another contract's storage");
        }
    }

    /// @dev Kernel, the module and the owners' storage, with the opcodes costing more here than they will.
    function test_aDevicesFrameLeavesRoomForItsProofs() public {
        _enableFrames();
        _addDevice();
        FrameTx memory ctx = _byDevice();
        callAccountFrame(account, ctx);
        uint256 used = vm.lastCallGas().gasTotalUsed;
        emit log_named_uint("a device's VERIFY frame", used);
        assertLt(used + LEANSPHINCS_PROOF_GAS, MAX_VERIFY_GAS);
    }

    // ==================== helpers ====================

    function _enableFrames() private {
        bytes4 selector = FrameModule.validate.selector;
        KernelInstall[] memory installs = new KernelInstall[](2);
        installs[0] = KernelInstall(FALLBACK, address(frames), "", abi.encodePacked(selector, bytes1(0xff)));
        installs[1] = KernelInstall(SCOPED_HOOK, address(frames), "", abi.encodePacked(bytes1(0x03), selector));
        _send(_single(account, 0, abi.encodeCall(IKernelV4Account.installModule, (installs))));
    }

    function _approves(FrameTx memory ctx, string memory reason) private {
        assertApprovesFrame(account, ctx, reason);
    }

    function _refuses(FrameTx memory ctx, string memory reason) private {
        assertRefusesFrame(account, ctx, reason);
    }

    /// @dev The account's own transaction, which the passkey `key` signed.
    function _by(uint256 key) private view returns (FrameTx memory) {
        bytes[] memory signers = new bytes[](1);
        FrameClaim[] memory claims = new FrameClaim[](1);
        (signers[0], claims[0]) = (_passkeyMember(key), _passkeyClaim(key, SIG_HASH));
        return _signedBy(signers, claims);
    }

    function _signedBy(bytes[] memory signers, FrameClaim[] memory claims) private view returns (FrameTx memory ctx) {
        ctx = verifyContext(account, SCOPE_BOTH, SIG_HASH);
        ctx.claims = new FrameClaim[](claims.length);
        for (uint256 i; i < claims.length; i++) {
            ctx.claims[i] = FrameClaim(claims[i].verifier, claims[i].key, claims[i].message);
        }
        ctx.data = abi.encodeCall(FrameModule.validate, (signers));
    }

    function _passkeyClaim(uint256 key, bytes32 message) private pure returns (FrameClaim memory) {
        return FrameClaim(PASSKEY_PROOFS, keccak256(_p256Key(key)), message);
    }

    function _addDevice() private {
        address device = _deviceOwner(CAROL, leanVerifier, LEAN_KEY);
        _send(_toValidator(abi.encodeCall(WeightedValidator.addOwner, (device, 1))));
    }

    function _byDevice() private view returns (FrameTx memory) {
        bytes[] memory signers = new bytes[](1);
        signers[0] = abi.encodePacked(COMPOSITE_KEY_VERIFIER, _deviceKey(CAROL, leanVerifier, LEAN_KEY));
        FrameClaim memory lean = FrameClaim(LEANSPHINCS_VERIFIER, keccak256(LEAN_KEY), SIG_HASH);
        return _signedBy(signers, _pair(_passkeyClaim(CAROL, SIG_HASH), lean));
    }

    function _pair(bytes memory first, bytes memory second) private pure returns (bytes[] memory pair) {
        pair = new bytes[](2);
        (pair[0], pair[1]) = (first, second);
    }

    function _pair(FrameClaim memory first, FrameClaim memory second) private pure returns (FrameClaim[] memory pair) {
        pair = new FrameClaim[](2);
        (pair[0], pair[1]) = (first, second);
    }

    /// @dev Two signers and their claims, in ascending order of the signers' ids.
    function _ascending(bytes[] memory signers, FrameClaim[] memory claims)
        private
        pure
        returns (bytes[] memory, FrameClaim[] memory)
    {
        if (_id(signers[0]) < _id(signers[1])) return (signers, claims);
        return (_pair(signers[1], signers[0]), _pair(claims[1], claims[0]));
    }

    function _id(bytes memory signer) private pure returns (address) {
        return signer.length == 20 ? address(bytes20(signer)) : address(uint160(uint256(keccak256(signer))));
    }
}
