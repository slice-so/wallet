// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {WebAuthnSigner} from "../../src/kernel-7579-plugins/src/signers/WebAuthnSigner.sol";
import {WeightedValidator} from "../../src/validators/WeightedValidator.sol";
import {OwnersAccount} from "../utils/AccountRoute.sol";
import {KernelV4Harness} from "../utils/KernelV4Harness.sol";
import {LibClone} from "solady/utils/LibClone.sol";

/// @dev kernel-7579-plugins PR #61's WebAuthnSigner, the signer of the permissions a passkey or a
///      browser key holds (app grants run it through Kernel v4 in test/AppGrant), and the
///      one-passkey WeightedValidator root Slice ID creates accounts with (whose own tests are in
///      test/WeightedOwners): how the wallet SDK's estimation stubs fare against them, and what
///      the account's creation logs.
contract WebAuthnModulesKernelTest is KernelV4Harness {
    bytes4 private constant SESSION_ID = 0x5e551001;
    uint256 private constant ROOT_KEY = 0xA11CE;
    uint256 private constant SESSION_KEY = 0x5E5510;

    WeightedValidator private rootValidator;
    WebAuthnSigner private webAuthnSigner;
    KernelInstall[] private packages;
    address private account;

    function setUp() public {
        _deployKernelV4();
        rootValidator = new WeightedValidator();
        webAuthnSigner = new WebAuthnSigner();

        _pushRoot(packages, address(rootValidator), _passkeyRootData(ROOT_KEY));
        account = _accountAddress(packages, 0);
    }

    // ==================== Logs for the indexer ====================

    /// @dev KernelFactory deploys every account behind Solady's ERC-1967 proxy before it initializes
    ///      it, and that code is what modules log for (src/utils/SliceAccount.sol): the account's
    ///      creation logs its root's owner and configuration.
    function testAnAccountsCreationLogsItsRoot() public {
        vm.expectEmit(address(rootValidator));
        emit WeightedValidator.OwnerAdded(_passkeyOwner(ROOT_KEY), account, 1);
        vm.expectEmit(address(rootValidator));
        emit WeightedValidator.ConfigurationInstalled(account, keccak256(_passkeyRootData(ROOT_KEY)), 1, 1);
        kernelFactory.deploy(packages, 0);
        assertEq(account.codehash, LibClone.ERC1967_CODE_HASH);
    }

    // ==================== Gas estimation ====================

    /// @dev `@slicekit/wallet` estimates the operations of a WebAuthnSigner permission with a stub
    ///      assertion over another challenge (`sliceWalletWebAuthnDummySignature`). The signer
    ///      rejects it without reverting, so estimating such an operation doesn't fail.
    function testTheSdkStubAssertionFailsWithoutReverting() public {
        webAuthnSigner.onInstall(bytes.concat(bytes32(SESSION_ID), _webAuthnInstallData(SESSION_KEY)));
        bytes32 userOpHash = keccak256("operation");
        PackedUserOperation memory op = _op(address(this), 0, "", "");

        op.signature = _webAuthnSignature(SESSION_KEY, userOpHash);
        assertEq(webAuthnSigner.checkUserOpSignature(bytes32(SESSION_ID), op, userOpHash), 0);

        op.signature = abi.encode(
            abi.encodePacked(
                bytes32(0x13085a59125258551c2c6c1a9a2dfe55b47f15da2771433e9280f0083916e2a4), bytes1(0x1d), bytes4(0)
            ),
            '{"type":"webauthn.get","challenge":"tbxXNFS9X_4Byr1cMwqKrIGB-_30a0QhZ6y7ucM0BOE","origin":"https://id.slice.so","crossOrigin":false}',
            uint256(1),
            uint256(44941127272049826721201904734628716258498742255959991581049806490182030242267),
            uint256(9910254599581058084911561569808925251374718953855182016200087235935345969636),
            false
        );
        assertEq(webAuthnSigner.checkUserOpSignature(bytes32(SESSION_ID), op, userOpHash), 1);
    }

    /// @dev The root's estimation approval (`getSliceWalletRootDummySignature`), for production
    ///      (Base) and development (anvil) origins: one approval as long as a device's at its
    ///      largest (its composite signer, then its passkey's signature with the longest client
    ///      data a prompt gives, then its leanSPHINCS key's), all 0xff, by a signer no root holds
    ///      and at no verifier. The validator rejects it without reverting and without calling a
    ///      verifier. The lengths and hashes are those of the SDK's stubs: they differ only by the
    ///      origin in the client data.
    function testTheSdkRootStubApprovalFailsWithoutReverting() public {
        address holder = address(new OwnersAccount(address(rootValidator)));
        vm.prank(holder);
        rootValidator.onInstall(_passkeyRootData(ROOT_KEY));
        bytes32 userOpHash = keccak256("operation");
        PackedUserOperation memory op = _op(holder, 0, "", "");
        bytes32[2] memory rpIdHashes = [
            bytes32(0x13085a59125258551c2c6c1a9a2dfe55b47f15da2771433e9280f0083916e2a4),
            bytes32(0x49960de5880e8c687434170f6476605b8fe4aeb9a28632c7995cf3ba831d9763)
        ];
        string[2] memory origins = ["https://id.slice.so", "http://localhost"];
        uint256[2] memory sdkLengths = [uint256(6166), 6163];
        bytes32[2] memory sdkHashes = [
            bytes32(0x793fcad9d90a6a7d21889d2a0a92047842ec1f9e12dfb65f61399b661c54ec86),
            bytes32(0x9f3fc6e9e5db306575a6c957e37968e51337d1fa8c36dfc1128972874aa6b4a9)
        ];
        address noVerifier = address(type(uint160).max);
        vm.expectCall(noVerifier, "", 0);
        // A device's key: 2 of 2, the passkey's P-256 signer, then the leanSPHINCS signer.
        bytes memory deviceKey = _deviceKey(ROOT_KEY, address(0x1eaf), new bytes(36));
        for (uint256 i; i < 2; i++) {
            bytes memory authenticatorData = abi.encodePacked(rpIdHashes[i], bytes1(0x1d), bytes4(0));
            bytes memory device = bytes.concat(
                _compositeEntry(
                    0, _passkeySignature(ROOT_KEY, userOpHash, authenticatorData, _estimationTail(origins[i]))
                ),
                _compositeEntry(1, new bytes(LEAN_SPHINCS_SIGNATURE_LENGTH))
            );
            op.signature = _keyApproval(noVerifier, _ones(deviceKey.length), _ones(device.length));
            vm.prank(holder);
            assertEq(rootValidator.validateUserOp(op, userOpHash), 1);
            assertEq(op.signature.length, _keyApproval(COMPOSITE_KEY_VERIFIER, deviceKey, device).length);
            assertEq(op.signature.length, sdkLengths[i]);
            assertEq(keccak256(op.signature), sdkHashes[i]);
        }
    }

    /// @dev The SDK's estimation client data after the challenge, at the longest a prompt makes
    ///      it: in a dialog another site embeds, with a 64-character top origin, and with the key
    ///      Chrome adds to some assertions.
    function _estimationTail(string memory origin) private pure returns (bytes memory) {
        return bytes(
            string.concat(
                '","origin":"',
                origin,
                '","crossOrigin":true,"topOrigin":"https://00000000000000000000000000000000000000000000000000000000",',
                '"other_keys_can_be_added_here":"do not compare clientDataJSON against a template. ',
                'See https://goo.gl/yabPex"}'
            )
        );
    }

    function _ones(uint256 length) private pure returns (bytes memory bytes_) {
        bytes_ = new bytes(length);
        for (uint256 i; i < length; i++) {
            bytes_[i] = 0xff;
        }
    }

    // ==================== Installation ====================

    /// @dev Keys must be points on P-256.
    function testOffCurveKeysAreNotInstalled() public {
        bytes memory offCurve = abi.encode(uint256(1), uint256(2), bytes32(0));

        vm.expectRevert(WebAuthnSigner.InvalidPublicKey.selector);
        webAuthnSigner.onInstall(bytes.concat(bytes32(SESSION_ID), offCurve));
    }
}
