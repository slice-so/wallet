// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {PackedUserOperation} from "../../src/account-abstraction/interfaces/PackedUserOperation.sol";
import {IERC7913SignatureVerifier} from "../../src/interfaces/IERC7913SignatureVerifier.sol";
import {CosignedSessionSigner} from "../../src/signers/CosignedSessionSigner.sol";
import {LeanSphincsAdapter} from "../../src/verifiers/LeanSphincsAdapter.sol";
import {LeanSphincsTestSigner} from "../utils/LeanSphincsTestSigner.sol";

/// @dev An ERC-7913 verifier double: a key's signature of `hash` is keccak256(key, hash).
contract HashKeyVerifier is IERC7913SignatureVerifier {
    function verify(bytes calldata key, bytes32 hash, bytes calldata signature) external pure returns (bytes4) {
        return keccak256(signature) == keccak256(abi.encode(keccak256(abi.encode(key, hash))))
            ? IERC7913SignatureVerifier.verify.selector
            : bytes4(0xffffffff);
    }
}

contract CosignedSessionSignerHarness is CosignedSessionSigner {
    bytes32 private constant TEST_PROPOSAL_TYPEHASH = keccak256(
        "Proposal(address account,bytes32 id,bytes callData,uint256 nonce,uint48 validUntil,uint128 maxAccountFee)"
    );
    bytes32 private constant TEST_COSIGN_TYPEHASH = keccak256("CoSign(bytes32 userOperationHash,uint48 validUntil)");

    function hashProposal(
        address account,
        bytes32 id,
        bytes calldata callData,
        uint256 nonce,
        uint48 validUntil,
        uint128 maxAccountFee
    ) external view returns (bytes32) {
        return _hashTypedData(
            keccak256(
                abi.encode(TEST_PROPOSAL_TYPEHASH, account, id, keccak256(callData), nonce, validUntil, maxAccountFee)
            )
        );
    }

    function hashCoSign(bytes32 userOperationHash, uint48 validUntil) external view returns (bytes32) {
        return _hashTypedData(keccak256(abi.encode(TEST_COSIGN_TYPEHASH, userOperationHash, validUntil)));
    }
}

contract CosignedSessionSignerTest is Test {
    uint256 private constant SECP256K1_N = 0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141;

    bytes32 private constant PERMISSION_ID = bytes32(bytes4(0x01020304));
    bytes32 private constant OTHER_PERMISSION_ID = bytes32(bytes4(0x05060708));
    address private constant KERNEL = address(0x1234);
    bytes32 private constant SESSION_KEY = keccak256("session");
    bytes32 private constant OTHER_SESSION_KEY = keccak256("other session");
    uint256 private constant COSIGNER_PRIVATE_KEY = 0xB0B;
    uint256 private constant WRONG_PRIVATE_KEY = 0xCAFE;
    bytes32 private constant USER_OP_HASH = keccak256("slice-user-op");
    uint48 private constant VALID_UNTIL = 2_000_000_000;
    /// @dev The test operation's most possible cost: (3 + 4 + 5) gas at 7 wei.
    uint128 private constant MAX_ACCOUNT_FEE = 84;
    bytes4 private constant ERC1271_INVALID = 0xffffffff;
    address private constant PINNED_CREATE2_ADDRESS = 0x33aDD413E552D9F691a3DDD229C9CFFD210F9c40;

    CosignedSessionSignerHarness private signer;
    address private verifier;
    bytes private sessionSigner;
    address private coSigner;

    function setUp() public {
        signer = new CosignedSessionSignerHarness();
        verifier = address(new HashKeyVerifier());
        sessionSigner = abi.encodePacked(verifier, SESSION_KEY);
        coSigner = vm.addr(COSIGNER_PRIVATE_KEY);
        install(PERMISSION_ID, sessionSigner, coSigner);
    }

    /// @dev The session key and the co-signer sign in this EIP-712 domain.
    function testSigningDomainNamesTheSigner() public view {
        (, string memory name, string memory version,,,,) = signer.eip712Domain();
        assertEq(name, "CosignedSessionSigner");
        assertEq(version, "0.0.1");
    }

    function testValidSplitSignature() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        PackedUserOperation memory signedUserOp = userOperation(splitSignature(PERMISSION_ID, unsignedUserOp));

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, signedUserOp, USER_OP_HASH), uint256(VALID_UNTIL) << 160);
    }

    function testSessionOnlyFails() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        PackedUserOperation memory signedUserOp = userOperation(proposalSignature(PERMISSION_ID, unsignedUserOp));

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, signedUserOp, USER_OP_HASH), 1);
    }

    function testWrongSessionKeyFails() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        bytes32 digest = proposalDigest(PERMISSION_ID, unsignedUserOp, VALID_UNTIL, MAX_ACCOUNT_FEE);
        bytes memory coSignature = ecdsaSignature(COSIGNER_PRIVATE_KEY, signer.hashCoSign(USER_OP_HASH, VALID_UNTIL));

        // The installed key, with another key's signature.
        bytes memory signature = abi.encodePacked(
            sessionPart(sessionSigner, keySignature(OTHER_SESSION_KEY, digest)),
            coSignature,
            bytes6(VALID_UNTIL),
            bytes16(MAX_ACCOUNT_FEE)
        );
        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(signature), USER_OP_HASH), 1);

        // Another key, with its own valid signature: only the installed key counts.
        signature = abi.encodePacked(
            sessionPart(abi.encodePacked(verifier, OTHER_SESSION_KEY), keySignature(OTHER_SESSION_KEY, digest)),
            coSignature,
            bytes6(VALID_UNTIL),
            bytes16(MAX_ACCOUNT_FEE)
        );
        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(signature), USER_OP_HASH), 1);
    }

    function testWrongCoSignerFails() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        bytes memory signature = abi.encodePacked(
            proposalSignature(PERMISSION_ID, unsignedUserOp),
            ecdsaSignature(WRONG_PRIVATE_KEY, signer.hashCoSign(USER_OP_HASH, VALID_UNTIL)),
            bytes6(VALID_UNTIL),
            bytes16(MAX_ACCOUNT_FEE)
        );

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(signature), USER_OP_HASH), 1);
    }

    function testHighSCoSignatureFails() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        bytes32 coSignDigest = signer.hashCoSign(USER_OP_HASH, VALID_UNTIL);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(COSIGNER_PRIVATE_KEY, coSignDigest);
        uint8 malleatedV = v == 27 ? 28 : 27;
        bytes32 highS = bytes32(SECP256K1_N - uint256(s));
        assertEq(ecrecover(coSignDigest, malleatedV, r, highS), coSigner);

        bytes memory signature = abi.encodePacked(
            proposalSignature(PERMISSION_ID, unsignedUserOp),
            r,
            highS,
            malleatedV,
            bytes6(VALID_UNTIL),
            bytes16(MAX_ACCOUNT_FEE)
        );

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(signature), USER_OP_HASH), 1);
    }

    function testDummySignatureSoftFails() public {
        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(new bytes(135)), USER_OP_HASH), 1);

        // The installed key with zeroed signatures, as a gas estimate sends it.
        bytes memory stub = abi.encodePacked(
            sessionPart(sessionSigner, new bytes(32)), new bytes(65), bytes6(VALID_UNTIL), bytes16(MAX_ACCOUNT_FEE)
        );
        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(stub), USER_OP_HASH), 1);
    }

    function testPermissionIsolation() public {
        install(OTHER_PERMISSION_ID, abi.encodePacked(verifier, OTHER_SESSION_KEY), vm.addr(WRONG_PRIVATE_KEY));
        PackedUserOperation memory unsignedUserOp = userOperation("");
        PackedUserOperation memory signedUserOp = userOperation(splitSignature(PERMISSION_ID, unsignedUserOp));

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(OTHER_PERMISSION_ID, signedUserOp, USER_OP_HASH), 1);
    }

    function testCheckSignatureIsDisabled() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        vm.prank(KERNEL);
        assertEq(
            signer.checkSignature(
                PERMISSION_ID, address(0xbeef), keccak256("slice-1271"), splitSignature(PERMISSION_ID, unsignedUserOp)
            ),
            ERC1271_INVALID
        );
    }

    function testRejectsZeroDeadline() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        bytes memory signature = abi.encodePacked(
            proposalSignatureFor(PERMISSION_ID, unsignedUserOp, 0, MAX_ACCOUNT_FEE),
            ecdsaSignature(COSIGNER_PRIVATE_KEY, signer.hashCoSign(USER_OP_HASH, 0)),
            bytes6(0),
            bytes16(MAX_ACCOUNT_FEE)
        );

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(signature), USER_OP_HASH), 1);
    }

    function testCoSignatureBindsDeadline() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        bytes memory signature = abi.encodePacked(
            proposalSignatureFor(PERMISSION_ID, unsignedUserOp, VALID_UNTIL + 1, MAX_ACCOUNT_FEE),
            ecdsaSignature(COSIGNER_PRIVATE_KEY, signer.hashCoSign(USER_OP_HASH, VALID_UNTIL)),
            bytes6(VALID_UNTIL + 1),
            bytes16(MAX_ACCOUNT_FEE)
        );

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(signature), USER_OP_HASH), 1);
    }

    function testSessionSignatureBindsDeadline() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        bytes memory signature = abi.encodePacked(
            proposalSignature(PERMISSION_ID, unsignedUserOp),
            ecdsaSignature(COSIGNER_PRIVATE_KEY, signer.hashCoSign(USER_OP_HASH, VALID_UNTIL + 1)),
            bytes6(VALID_UNTIL + 1),
            bytes16(MAX_ACCOUNT_FEE)
        );

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(signature), USER_OP_HASH), 1);
    }

    function testSessionSignatureBindsFeeCeiling() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        bytes memory signature = abi.encodePacked(
            proposalSignature(PERMISSION_ID, unsignedUserOp),
            ecdsaSignature(COSIGNER_PRIVATE_KEY, signer.hashCoSign(USER_OP_HASH, VALID_UNTIL)),
            bytes6(VALID_UNTIL),
            bytes16(MAX_ACCOUNT_FEE + 1)
        );

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(signature), USER_OP_HASH), 1);
    }

    /// @dev Whoever forges the co-signer can reprice an operation the session key signed, but not past what it
    ///      allowed: the client's ceiling caps what EntryPoint can take from the account.
    function testFeeCeilingRefusesARaisedCost() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        bytes memory signature = splitSignature(PERMISSION_ID, unsignedUserOp);

        PackedUserOperation memory raised = userOperation(signature);
        raised.gasFees = gasFees(1, 8);
        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, raised, USER_OP_HASH), 1);

        raised = userOperation(signature);
        raised.accountGasLimits = accountGasLimits(3, 5);
        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, raised, USER_OP_HASH), 1);

        raised = userOperation(signature);
        raised.preVerificationGas = 6;
        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, raised, USER_OP_HASH), 1);
    }

    function testFeeCeilingAllowsRepricingBelowIt() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        bytes memory signature = splitSignature(PERMISSION_ID, unsignedUserOp);

        // (3 + 4 + 6) gas at 6 wei, under the 84 wei ceiling.
        PackedUserOperation memory repriced = userOperation(signature);
        repriced.preVerificationGas = 6;
        repriced.gasFees = gasFees(1, 6);
        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, repriced, USER_OP_HASH), uint256(VALID_UNTIL) << 160);
    }

    /// @dev With a paymaster the account pays EntryPoint nothing, so the ceiling doesn't apply.
    function testPaymasterLiftsFeeCeiling() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        PackedUserOperation memory sponsored = userOperation(splitSignature(PERMISSION_ID, unsignedUserOp));
        sponsored.gasFees = gasFees(1, 1_000);
        sponsored.paymasterAndData = abi.encodePacked(address(0xFEE));

        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, sponsored, USER_OP_HASH), uint256(VALID_UNTIL) << 160);
    }

    function testRejectsMalformedInstallData() public {
        vm.expectRevert();
        vm.prank(KERNEL);
        signer.onInstall(abi.encodePacked(OTHER_PERMISSION_ID, new bytes(95)));

        vm.expectRevert();
        vm.prank(KERNEL);
        signer.onInstall(abi.encodePacked(OTHER_PERMISSION_ID, abi.encode(uint256(1) << 64, coSigner)));
    }

    function testRejectsInvalidInstallValues() public {
        expectInvalidPublicKey("");
        expectInvalidPublicKey(abi.encodePacked(verifier));

        vm.expectRevert(CosignedSessionSigner.InvalidCoSigner.selector);
        install(OTHER_PERMISSION_ID, sessionSigner, address(0));
    }

    /// @dev Kernel passes `bytes32(bytes4 permissionId)`, so an id with low bytes set is refused.
    function testRefusesIdsKernelCannotReach() public {
        bytes32 unreachable = bytes32(uint256(2));
        vm.expectRevert(abi.encodeWithSelector(CosignedSessionSigner.InvalidPermissionId.selector, unreachable));
        install(unreachable, sessionSigner, coSigner);
        unreachable = bytes32(bytes.concat(bytes4(0x12345678), bytes28(uint224(1))));
        vm.expectRevert(abi.encodeWithSelector(CosignedSessionSigner.InvalidPermissionId.selector, unreachable));
        install(unreachable, sessionSigner, coSigner);
    }

    function testReinstallAndUninstall() public {
        assertTrue(signer.isInitialized(KERNEL));

        vm.expectRevert(abi.encodeWithSignature("AlreadyInitialized(address)", KERNEL));
        install(PERMISSION_ID, sessionSigner, coSigner);

        vm.prank(KERNEL);
        signer.onUninstall(abi.encodePacked(PERMISSION_ID));
        assertFalse(signer.isInitialized(KERNEL));

        PackedUserOperation memory unsignedUserOp = userOperation("");
        vm.prank(KERNEL);
        assertEq(
            signer.checkUserOpSignature(
                PERMISSION_ID, userOperation(splitSignature(PERMISSION_ID, unsignedUserOp)), USER_OP_HASH
            ),
            1
        );
    }

    function testKernelV4LifecycleTracksMultiplePermissions() public {
        install(OTHER_PERMISSION_ID, abi.encodePacked(verifier, OTHER_SESSION_KEY), vm.addr(WRONG_PRIVATE_KEY));

        vm.prank(KERNEL);
        signer.onUninstall(abi.encodePacked(PERMISSION_ID));
        assertTrue(signer.isInitialized(KERNEL));

        vm.prank(KERNEL);
        signer.onUninstall(abi.encodePacked(OTHER_PERMISSION_ID));
        assertFalse(signer.isInitialized(KERNEL));
    }

    function testCreate2AddressIsPinned() public pure {
        assertEq(
            vm.computeCreate2Address(
                keccak256("slice.kernel.cosigned-session-signer.v1"),
                keccak256(type(CosignedSessionSigner).creationCode),
                CREATE2_FACTORY
            ),
            PINNED_CREATE2_ADDRESS
        );
    }

    function testFuzzMalformedSignatureLength(bytes calldata signature) public {
        vm.prank(KERNEL);
        assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOperation(signature), USER_OP_HASH), 1);
    }

    /// @dev A signer length past the signature fails like a wrong signature, up to the most two bytes state.
    function testSignerLengthPastTheSignatureFails() public {
        bytes memory rest = new bytes(108);
        uint16[3] memory lengths = [uint16(0xfffd), 0xfffe, 0xffff];
        for (uint256 i; i < lengths.length; i++) {
            PackedUserOperation memory userOp = userOperation(abi.encodePacked(lengths[i], rest));
            vm.prank(KERNEL);
            assertEq(signer.checkUserOpSignature(PERMISSION_ID, userOp, USER_OP_HASH), 1);
        }
    }

    function expectInvalidPublicKey(bytes memory configuredSessionSigner) private {
        vm.expectRevert(CosignedSessionSigner.InvalidSessionPublicKey.selector);
        install(OTHER_PERMISSION_ID, configuredSessionSigner, coSigner);
    }

    function install(bytes32 permissionId, bytes memory configuredSessionSigner, address configuredCoSigner) private {
        vm.prank(KERNEL);
        signer.onInstall(abi.encodePacked(permissionId, abi.encode(configuredSessionSigner, configuredCoSigner)));
    }

    /// @dev Costs at most (3 + 4 + 5) gas at 7 wei: MAX_ACCOUNT_FEE.
    function userOperation(bytes memory signature) private pure returns (PackedUserOperation memory) {
        return PackedUserOperation({
            sender: KERNEL,
            nonce: 9,
            initCode: "",
            callData: hex"1234",
            accountGasLimits: accountGasLimits(3, 4),
            preVerificationGas: 5,
            gasFees: gasFees(1, 7),
            paymasterAndData: "",
            signature: signature
        });
    }

    function accountGasLimits(uint128 verificationGasLimit, uint128 callGasLimit) private pure returns (bytes32) {
        return bytes32(uint256(verificationGasLimit) << 128 | callGasLimit);
    }

    function gasFees(uint128 maxPriorityFeePerGas, uint128 maxFeePerGas) private pure returns (bytes32) {
        return bytes32(uint256(maxPriorityFeePerGas) << 128 | maxFeePerGas);
    }

    function splitSignature(bytes32 permissionId, PackedUserOperation memory unsignedUserOp)
        private
        view
        returns (bytes memory)
    {
        return abi.encodePacked(
            proposalSignature(permissionId, unsignedUserOp),
            ecdsaSignature(COSIGNER_PRIVATE_KEY, signer.hashCoSign(USER_OP_HASH, VALID_UNTIL)),
            bytes6(VALID_UNTIL),
            bytes16(MAX_ACCOUNT_FEE)
        );
    }

    function proposalSignature(bytes32 permissionId, PackedUserOperation memory unsignedUserOp)
        private
        view
        returns (bytes memory)
    {
        return proposalSignatureFor(permissionId, unsignedUserOp, VALID_UNTIL, MAX_ACCOUNT_FEE);
    }

    /// @dev The session part: the installed key and its signature of the proposal.
    function proposalSignatureFor(
        bytes32 permissionId,
        PackedUserOperation memory unsignedUserOp,
        uint48 validUntil,
        uint128 maxAccountFee
    ) private view returns (bytes memory) {
        return sessionPart(
            sessionSigner,
            keySignature(SESSION_KEY, proposalDigest(permissionId, unsignedUserOp, validUntil, maxAccountFee))
        );
    }

    function proposalDigest(
        bytes32 permissionId,
        PackedUserOperation memory unsignedUserOp,
        uint48 validUntil,
        uint128 maxAccountFee
    ) private view returns (bytes32) {
        return signer.hashProposal(
            KERNEL, permissionId, unsignedUserOp.callData, unsignedUserOp.nonce, validUntil, maxAccountFee
        );
    }

    function sessionPart(bytes memory configuredSessionSigner, bytes memory signature)
        private
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(uint16(configuredSessionSigner.length), configuredSessionSigner, signature);
    }

    /// @dev HashKeyVerifier's signature of `digest` by `key`.
    function keySignature(bytes32 key, bytes32 digest) private pure returns (bytes memory) {
        return abi.encode(keccak256(abi.encode(abi.encodePacked(key), digest)));
    }

    function ecdsaSignature(uint256 privateKey, bytes32 digest) private pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(privateKey, digest);
        return abi.encodePacked(r, s, v);
    }
}

/// @notice End-to-end check with a real leanSPHINCS session key through Slice's `LeanSphincsAdapter` (no double).
contract CosignedSessionSignerLeanSphincsTest is Test {
    bytes32 private constant PERMISSION_ID = bytes32(bytes4(0x01020304));
    address private constant KERNEL = address(0x1234);
    uint256 private constant COSIGNER_PRIVATE_KEY = 0xB0B;
    bytes32 private constant USER_OP_HASH = keccak256("slice-user-op");
    uint48 private constant VALID_UNTIL = 2_000_000_000;
    uint128 private constant MAX_ACCOUNT_FEE = 84;

    CosignedSessionSignerHarness private signer;
    LeanSphincsTestSigner private sessionKey;
    bytes private sessionSigner;

    function setUp() public {
        signer = new CosignedSessionSignerHarness();
        vm.pauseGasMetering();
        sessionKey = new LeanSphincsTestSigner(keccak256("session"));
        vm.resumeGasMetering();
        sessionSigner = abi.encodePacked(address(new LeanSphincsAdapter()), sessionKey.publicKey());
        vm.prank(KERNEL);
        signer.onInstall(abi.encodePacked(PERMISSION_ID, abi.encode(sessionSigner, vm.addr(COSIGNER_PRIVATE_KEY))));
    }

    function testRealVerifierAcceptsValidRejectsTampered() public {
        PackedUserOperation memory unsignedUserOp = userOperation("");
        vm.pauseGasMetering();
        bytes memory sessionSignature = sessionKey.sign(
            signer.hashProposal(
                KERNEL, PERMISSION_ID, unsignedUserOp.callData, unsignedUserOp.nonce, VALID_UNTIL, MAX_ACCOUNT_FEE
            )
        );
        vm.resumeGasMetering();
        assertEq(sessionSignature.length, 6_772);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(COSIGNER_PRIVATE_KEY, signer.hashCoSign(USER_OP_HASH, VALID_UNTIL));
        bytes memory tail = abi.encodePacked(r, s, v, bytes6(VALID_UNTIL), bytes16(MAX_ACCOUNT_FEE));
        bytes memory prefix = abi.encodePacked(uint16(sessionSigner.length), sessionSigner);

        // A static call, so the gas read is the signer's own, without a transaction's call data (`isolate`).
        vm.prank(KERNEL);
        (bool success, bytes memory validation) = address(signer)
            .staticcall(
                abi.encodeCall(
                    CosignedSessionSigner.checkUserOpSignature,
                    (PERMISSION_ID, userOperation(abi.encodePacked(prefix, sessionSignature, tail)), USER_OP_HASH)
                )
            );
        uint256 used = vm.lastCallGas().gasTotalUsed;
        assertTrue(success);
        assertEq(abi.decode(validation, (uint256)), uint256(VALID_UNTIL) << 160);
        emit log_named_uint("signer gas: a leanSPHINCS session key and the co-signature", used);
        emit log_named_uint("signature bytes", prefix.length + sessionSignature.length + tail.length);
        assertLt(used, 140_000);

        sessionSignature[100] ^= 0x01;
        vm.prank(KERNEL);
        assertEq(
            signer.checkUserOpSignature(
                PERMISSION_ID, userOperation(abi.encodePacked(prefix, sessionSignature, tail)), USER_OP_HASH
            ),
            1
        );
    }

    function userOperation(bytes memory signature) private pure returns (PackedUserOperation memory) {
        return PackedUserOperation({
            sender: KERNEL,
            nonce: 9,
            initCode: "",
            callData: hex"1234",
            accountGasLimits: bytes32(uint256(3) << 128 | 4),
            preVerificationGas: 5,
            gasFees: bytes32(uint256(1) << 128 | 7),
            paymasterAndData: "",
            signature: signature
        });
    }
}
