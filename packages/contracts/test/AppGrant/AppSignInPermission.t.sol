// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {console2} from "forge-std/console2.sol";
import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {Erc6492BootstrapFactory, KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {GrantSignaturePolicy, GrantLimits} from "../../src/policies/GrantSignaturePolicy.sol";
import {DelegationVerifier} from "../../src/verification/DelegationVerifier.sol";
import {LeanSphincs} from "../../src/verifiers/LeanSphincs.sol";
import {LeanSphincsVerifier} from "../../src/verifiers/LeanSphincsVerifier.sol";
import {LeanSphincsTestSigner} from "../utils/LeanSphincsTestSigner.sol";
import {ViemVerificationBytecode} from "../utils/ViemVerificationBytecode.sol";
import {WeightedOwnersFixture} from "../WeightedOwners/WeightedOwnersFixture.sol";
import {GrantWords} from "../GrantSignaturePolicy/GrantWords.sol";

interface ISignInKernel {
    struct ValidationInfo {
        uint32 nonce;
        bool installed;
        address scopedExecutionHook;
        address signer;
        address[] policies;
    }

    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4);
    function installModule(bool replayable, uint256 nonce, KernelInstall[] calldata packages, bytes calldata signature)
        external
        payable;
    function nonce(uint192 key) external view returns (uint256);
    function setNonce(uint192 nonceKey, uint64 seq) external payable;
    function uninstallModule(uint256 moduleType, address module, bytes calldata deInitData) external payable;
    function validationInfo(bytes21 validationId) external view returns (ValidationInfo memory);
}

/// @dev An app's sign-in permission as `@slicekit/wallet` makes it (`getSliceWalletSignInPermission`): a
///      permission of a Slice ID account beside its passkey root, GrantSignaturePolicy with the app's audiences
///      and scopes, its session length, request window and redelegations and the permission's expiry, and
///      WeightedSigner with the app's leanSPHINCS key alone, its id the first four bytes of the keccak of their
///      install data. The root approves its exact install at the install nonce keyed by its id, and the app's
///      grants carry that approval as their ERC-6492 preparation (`Erc6492BootstrapFactory.deployAndCall`, the
///      account's creation, then Kernel's `installModule`) until the permission is installed, plainly once it is
///      (`createSliceWalletSignInPermissionSigner`).
contract AppSignInPermissionTest is WeightedOwnersFixture, GrantWords {
    address private constant LEAN = LeanSphincs.VERIFIER;
    bytes32 private constant ERC6492_MAGIC = 0x6492649264926492649264926492649264926492649264926492649264926492;
    bytes private constant SORTED_GRANT_TYPE =
        "AudienceScope(string audience,string[] scopes)Delegation(string issuer,string delegate,AudienceScope[] audienceScopes,bytes32 id,uint64 epoch,uint64 validAfter,uint64 validUntil,uint32 maxRequestValiditySeconds,uint32 remainingDelegations,string delegateProfile,string[] requiredComponents,bytes32 parentGrantHash)";
    string private constant AUDIENCE = "https://api.app.example";
    string private constant SCOPE = "orders:write";
    uint64 private constant SESSION = 7 days;

    LeanSphincsTestSigner private app;
    LeanSphincsTestSigner private other;
    GrantSignaturePolicy private grantPolicy;
    Erc6492BootstrapFactory private bootstrap;
    KernelInstall[] private creation;
    address private account;
    uint48 private expiry;

    struct Grant {
        bytes32 hash;
        bytes32 digest;
        bytes slot;
        bytes trailer;
    }

    function setUp() public {
        _deployKernelV4();
        _owners();
        vm.etch(LEAN, type(LeanSphincsVerifier).runtimeCode);
        vm.etch(DELEGATION_VERIFIER, address(new DelegationVerifier()).code);
        app = _leanSphincsKey(keccak256("app key"));
        other = _leanSphincsKey(keccak256("another key"));
        grantPolicy = new GrantSignaturePolicy();
        bootstrap = new Erc6492BootstrapFactory();
        vm.warp(1_800_000_000);
        expiry = uint48(block.timestamp + 30 days);
        creation.push(_rootInstall(address(validator), _passkeyRootData(ALICE)));
        account = _accountAddress(creation, 0);
    }

    // ==================== Signing grants ====================

    function test_signsItsGrantsOnceInstalled() public {
        _deploy();
        KernelInstall[] memory permission = _permission(app);
        uint256 installNonce = _installNonce(app);
        bytes memory approval = _rootApproval(installNonce, permission);
        // Whoever holds the root's approval installs it: Kernel checks no caller.
        vm.prank(makeAddr("anyone"));
        ISignInKernel(account).installModule(false, installNonce, permission, approval);
        assertTrue(_installed(app), "installed");
        assertEq(ISignInKernel(account).nonce(_nonceKey(app)), installNonce + 1, "its install nonce is spent");

        Grant memory grant = _grant(AUDIENCE, SCOPE, uint64(block.timestamp + SESSION));
        bytes memory signature = _signature(app, grant);
        assertTrue(_accepts(grant.hash, signature), "the key signs as the account");
        console2.log(
            "installed: ERC-1271 call gas %d, signature bytes %d", vm.lastCallGas().gasTotalUsed, signature.length
        );
        assertFalse(_accepts(grant.hash, _signatureAs(_permissionId(app), other, grant)), "another key");
    }

    function test_signsBeforeItsInstallUndeployed() public {
        Grant memory grant = _grant(AUDIENCE, SCOPE, uint64(block.timestamp + SESSION));
        bytes memory wrapped = _wrapped(app, grant);
        (bool valid, uint256 gas) = _erc6492(grant.hash, wrapped);
        assertTrue(valid, "the creation and the install, then the key's signature");
        assertEq(account.code.length, 0, "the check leaves no code");
        console2.log("undeployed: ERC-6492 eth_call gas %d, signature bytes %d", gas, wrapped.length);
    }

    function test_signsBeforeItsInstallDeployed() public {
        _deploy();
        Grant memory grant = _grant(AUDIENCE, SCOPE, uint64(block.timestamp + SESSION));
        assertFalse(_accepts(grant.hash, _signature(app, grant)), "not installed: the account refuses it bare");
        bytes memory wrapped = _wrapped(app, grant);
        (bool valid, uint256 gas) = _erc6492(grant.hash, wrapped);
        assertTrue(valid, "the install, then the key's signature");
        assertFalse(_installed(app), "the check installs nothing");
        console2.log("deployed, not installed: ERC-6492 eth_call gas %d", gas);

        // Once installed, the same wrapper still verifies, through the account alone.
        ISignInKernel(account)
            .installModule(
                false, _installNonce(app), _permission(app), _rootApproval(_installNonce(app), _permission(app))
            );
        (valid,) = _erc6492(grant.hash, wrapped);
        assertTrue(valid, "after its install");
    }

    // ==================== Within its rules ====================

    function test_signsOnlyGrantsWithinItsRules() public {
        _deploy();
        _install(app);
        uint64 end = uint64(block.timestamp + SESSION);
        Grant memory grant = _grant("https://evil.example", SCOPE, end);
        assertFalse(_accepts(grant.hash, _signature(app, grant)), "an audience not listed");
        grant = _grant(AUDIENCE, "stores:write", end);
        assertFalse(_accepts(grant.hash, _signature(app, grant)), "a scope not listed");
        grant = _grant(AUDIENCE, SCOPE, end + 1);
        assertFalse(_accepts(grant.hash, _signature(app, grant)), "a session past its length");

        grant = _grant(AUDIENCE, SCOPE, end);
        assertTrue(_accepts(grant.hash, _signature(app, grant)), "within its rules");
        vm.warp(expiry - SESSION / 2);
        grant = _grant(AUDIENCE, SCOPE, uint64(expiry + 1));
        assertFalse(_accepts(grant.hash, _signature(app, grant)), "a grant outliving the permission");
        grant = _grant(AUDIENCE, SCOPE, uint64(expiry));
        assertTrue(_accepts(grant.hash, _signature(app, grant)), "a grant ending with it");
        vm.warp(expiry + 1);
        assertFalse(_accepts(grant.hash, _signature(app, grant)), "an expired permission");
    }

    function test_cannotExecute() public {
        _deploy();
        _install(app);
        vm.deal(account, 1 ether);
        bytes4 id = _permissionId(app);
        PackedUserOperation memory op =
            _op(account, _permissionNonce(id, 0, false), "", _single(makeAddr("recipient"), 1 ether, ""));
        bytes32 digest = _finalDigest(address(signer), true, _signingHash(op), op.nonce, keccak256(_signerConfig(app)));
        op.signature = _permissionSignature(
            1, _keyApproval(LEAN, abi.encodePacked(app.publicKey()), _leanSphincsSignature(app, digest))
        );
        PackedUserOperation[] memory ops = new PackedUserOperation[](1);
        ops[0] = op;
        // The key's valid approval of the operation: the policy refuses every operation.
        vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA24 signature error"));
        vm.prank(submitter, submitter);
        ENTRY_POINT.handleOps(ops, payable(submitter));
        assertEq(account.balance, 1 ether, "nothing left the account");
    }

    // ==================== Revocation ====================

    function test_uninstallingEndsIt() public {
        _deploy();
        _install(app);
        Grant memory grant = _grant(AUDIENCE, SCOPE, uint64(block.timestamp + SESSION));
        bytes memory signature = _signature(app, grant);
        bytes memory wrapped = _wrapped(app, grant);
        assertTrue(_accepts(grant.hash, signature));
        KernelInstall[] memory permission = _permission(app);
        vm.startPrank(account);
        ISignInKernel(account)
            .uninstallModule(5, permission[0].module, abi.encode(permission[0].moduleData, permission[0].internalData));
        ISignInKernel(account)
            .uninstallModule(6, permission[1].module, abi.encode(permission[1].moduleData, permission[1].internalData));
        vm.stopPrank();
        assertFalse(_installed(app), "uninstalled");
        assertFalse(_accepts(grant.hash, signature), "its grants fail at once");
        (bool valid,) = _erc6492(grant.hash, wrapped);
        assertFalse(valid, "and its approval installs it no more");
    }

    function test_burningItsInstallNonceEndsItBeforeItsInstall() public {
        _deploy();
        Grant memory grant = _grant(AUDIENCE, SCOPE, uint64(block.timestamp + SESSION));
        bytes memory wrapped = _wrapped(app, grant);
        KernelInstall[] memory permission = _permission(app);
        uint256 installNonce = _installNonce(app);
        bytes memory approval = _rootApproval(installNonce, permission);
        // Burning the nonces app grants' approvals take leaves it standing.
        vm.prank(account);
        ISignInKernel(account).setNonce(0, 1);
        (bool valid,) = _erc6492(grant.hash, wrapped);
        assertTrue(valid, "an approval at its own key");
        // The revocation `buildSliceWalletSignInPermissionRevocationCalls` writes: the key's next sequence.
        uint192 key = _nonceKey(app);
        vm.prank(account);
        ISignInKernel(account).setNonce(key, 1);
        (valid,) = _erc6492(grant.hash, wrapped);
        assertFalse(valid, "its grants' ERC-6492 install no longer runs");
        // Handed in directly, the approval installs nothing, and the key's bare signature signs nothing.
        vm.expectRevert();
        ISignInKernel(account).installModule(false, installNonce, permission, approval);
        assertFalse(_installed(app), "never installed");
        assertFalse(_accepts(grant.hash, _signature(app, grant)), "its bare signature");
    }

    function test_burningItsInstallNonceEndsItUndeployed() public {
        Grant memory grant = _grant(AUDIENCE, SCOPE, uint64(block.timestamp + SESSION));
        bytes memory wrapped = _wrapped(app, grant);
        // The account's first operation, which deploys it, burns the key.
        _deploy();
        uint192 key = _nonceKey(app);
        vm.prank(account);
        ISignInKernel(account).setNonce(key, 1);
        (bool valid,) = _erc6492(grant.hash, wrapped);
        assertFalse(valid, "the wrapper's creation is a no-op, and its install fails");
    }

    // ==================== The permission ====================

    function _limits() private view returns (GrantLimits memory limits) {
        bytes32[] memory audiences = new bytes32[](1);
        audiences[0] = keccak256(bytes(AUDIENCE));
        bytes32[] memory scopes = new bytes32[](2);
        (scopes[0], scopes[1]) = _ascending(keccak256("base"), keccak256(bytes(SCOPE)));
        limits = GrantLimits(false, audiences, false, scopes, SESSION, 60, 0);
    }

    function _ascending(bytes32 left, bytes32 right) private pure returns (bytes32, bytes32) {
        return left < right ? (left, right) : (right, left);
    }

    function _policyData() private view returns (bytes memory) {
        return abi.encode(expiry, _limits());
    }

    function _signerConfig(LeanSphincsTestSigner key) private view returns (bytes memory) {
        address[] memory owners = new address[](1);
        owners[0] = _keyId(LEAN, abi.encodePacked(key.publicKey()));
        uint24[] memory weights = new uint24[](1);
        weights[0] = 1;
        return abi.encode(owners, weights, uint24(1), bytes32(0));
    }

    function _permissionId(LeanSphincsTestSigner key) private view returns (bytes4) {
        return bytes4(keccak256(bytes.concat(_policyData(), _signerConfig(key))));
    }

    /// @dev The install nonce key an approval of the permission takes: `[1B 0x05][19B zero][4B id]`, apart from
    ///      key 0, where app grants' approvals count, and from the account target's markers (0x02 and 0x03).
    function _nonceKey(LeanSphincsTestSigner key) private view returns (uint192) {
        return uint192(0x05) << 184 | uint192(uint32(_permissionId(key)));
    }

    function _installNonce(LeanSphincsTestSigner key) private view returns (uint256) {
        if (account.code.length == 0) return uint256(_nonceKey(key)) << 64;
        return ISignInKernel(account).nonce(_nonceKey(key));
    }

    function _permission(LeanSphincsTestSigner key) private view returns (KernelInstall[] memory installs) {
        bytes4 id = _permissionId(key);
        installs = new KernelInstall[](2);
        installs[0] = _policyInstall(id, address(grantPolicy), _policyData());
        installs[1] = _signerInstall(id, address(signer), _signerConfig(key));
    }

    function _rootApproval(uint256 installNonce, KernelInstall[] memory installs) private view returns (bytes memory) {
        return _passkeyRootMessageSignature(
            address(validator), account, _installDigest(account, installNonce, installs), ALICE
        );
    }

    function _installed(LeanSphincsTestSigner key) private view returns (bool) {
        return
            ISignInKernel(account).validationInfo(bytes21(abi.encodePacked(bytes1(0x02), _permissionId(key)))).installed;
    }

    function _deploy() private {
        kernelFactory.deploy(creation, 0);
    }

    function _install(LeanSphincsTestSigner key) private {
        uint256 installNonce = _installNonce(key);
        ISignInKernel(account)
            .installModule(false, installNonce, _permission(key), _rootApproval(installNonce, _permission(key)));
    }

    // ==================== Grants and signatures ====================

    /// @dev A grant of `scope` (beside `base`) at `audience`, from now until `validUntil`.
    function _grant(string memory audience, string memory scope, uint64 validUntil)
        private
        view
        returns (Grant memory grant)
    {
        DelegationVerifier.Delegation memory delegation;
        delegation.audienceScopes = new DelegationVerifier.AudienceScope[](1);
        string[] memory scopes = new string[](2);
        (scopes[0], scopes[1]) = ("base", scope);
        delegation.audienceScopes[0] = DelegationVerifier.AudienceScope(audience, scopes);
        delegation.issuer = string.concat("eip155:", vm.toString(block.chainid), ":", vm.toString(account));
        delegation.delegate = "urn:ietf:params:oauth:jwk-thumbprint:sha-256:0000000000000000000000000000000000000000000";
        delegation.id = keccak256("authorization id");
        delegation.validAfter = uint64(block.timestamp);
        delegation.validUntil = validUntil;
        delegation.maxRequestValiditySeconds = 60;
        delegation.delegateProfile = "ML-DSA-44";
        delegation.requiredComponents = new string[](2);
        (delegation.requiredComponents[0], delegation.requiredComponents[1]) = ("@method", "@authority");
        bytes32 contents = DelegationVerifier(DELEGATION_VERIFIER).hashGrantStruct(delegation);
        bytes32 domain = keccak256(
            abi.encode(
                DOMAIN_TYPEHASH, keccak256("ERC-8128 Delegation"), keccak256("1"), block.chainid, DELEGATION_VERIFIER
            )
        );
        bytes32 nestedType = keccak256(
            abi.encodePacked(
                "TypedDataSign(Delegation contents,string name,string version,uint256 chainId,address verifyingContract,bytes32 salt)",
                SORTED_GRANT_TYPE
            )
        );
        bytes32 nested = keccak256(
            abi.encode(
                nestedType, contents, keccak256("Kernel"), keccak256("0.4.0"), block.chainid, account, bytes32(0)
            )
        );
        grant.hash = _typedDataHash(domain, contents);
        grant.digest = _typedDataHash(domain, nested);
        bytes memory description = bytes.concat(SORTED_GRANT_TYPE, "Delegation");
        grant.trailer = abi.encodePacked(domain, contents, description, uint16(description.length));
        (bytes32[11] memory fields, bytes32[] memory entries) = _grantWords(delegation);
        grant.slot = abi.encode(nestedType, false, fields, entries);
    }

    function _signature(LeanSphincsTestSigner key, Grant memory grant) private returns (bytes memory) {
        return _signatureAs(_permissionId(key), key, grant);
    }

    /// @dev The permission's signature of a grant: its type and id, the policy's slot and the key's approval, the
    ///      tail.
    function _signatureAs(bytes4 id, LeanSphincsTestSigner key, Grant memory grant) private returns (bytes memory) {
        bytes memory approval = _keyApproval(
            LEAN,
            abi.encodePacked(key.publicKey()),
            _leanSphincsSignature(key, _permissionMessage(bytes32(id), grant.digest, keccak256(_signerConfig(key))))
        );
        bytes[] memory signatures = new bytes[](2);
        (signatures[0], signatures[1]) = (grant.slot, approval);
        return bytes.concat(hex"02", id, abi.encode(signatures), grant.trailer);
    }

    /// @dev The ERC-6492 wrapper the wallet writes before the install: the account's creation, then Kernel's
    ///      `installModule` with the root's approval, through the bootstrap factory.
    function _wrapped(LeanSphincsTestSigner key, Grant memory grant) private returns (bytes memory) {
        KernelInstall[] memory permission = _permission(key);
        uint256 installNonce = _installNonce(key);
        bytes memory install = abi.encodeCall(
            ISignInKernel.installModule, (false, installNonce, permission, _rootApproval(installNonce, permission))
        );
        return bytes.concat(
            abi.encode(
                address(bootstrap),
                abi.encodeCall(bootstrap.deployAndCall, (creation, 0, install)),
                _signature(key, grant)
            ),
            ERC6492_MAGIC
        );
    }

    /// @dev viem's ERC-6492 validator, as an `eth_call` runs it: whether it accepts, and its gas.
    function _erc6492(bytes32 hash, bytes memory wrapped) private returns (bool valid, uint256 used) {
        bytes memory initCode =
            bytes.concat(ViemVerificationBytecode.ERC6492_SIGNATURE_VALIDATOR, abi.encode(account, hash, wrapped));
        uint256 snapshot = vm.snapshotState();
        uint256 start = gasleft();
        address answer;
        assembly ("memory-safe") {
            answer := create(0, add(initCode, 0x20), mload(initCode))
        }
        used = start - gasleft();
        valid = answer != address(0) && answer.code.length == 1 && answer.code[0] == 0x01;
        vm.revertToState(snapshot);
    }

    function _accepts(bytes32 hash, bytes memory signature) private view returns (bool) {
        (bool ok, bytes memory answer) =
            account.staticcall(abi.encodeCall(ISignInKernel.isValidSignature, (hash, signature)));
        return ok && answer.length == 32 && abi.decode(answer, (bytes4)) == MAGIC;
    }
}
