// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {console2} from "forge-std/console2.sol";
import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {Erc6492BootstrapFactory, KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {ParentExecutor} from "../../src/executors/ParentExecutor.sol";
import {GrantSignaturePolicy, GrantLimits} from "../../src/policies/GrantSignaturePolicy.sol";
import {DelegationVerifier} from "../../src/verification/DelegationVerifier.sol";
import {LeanSphincs} from "../../src/verifiers/LeanSphincs.sol";
import {LeanSphincsAdapter} from "../../src/verifiers/LeanSphincsAdapter.sol";
import {LeanSphincsTestSigner} from "../utils/LeanSphincsTestSigner.sol";
import {GrantSigningFixture} from "../GrantSignaturePolicy/GrantSigningFixture.sol";

interface IServiceAccountKernel {
    function root() external view returns (bytes21);
    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4);
    function installModule(KernelInstall[] calldata packages) external payable;
    function setRoot(KernelInstall[] calldata packages, bool removeCurrent, bytes calldata uninstallData)
        external
        payable;
}

/// @dev A service account as `@slicekit/wallet` creates it (`getSliceWalletServiceAccount`): at index 0, its root a
///      grant root (GrantSignaturePolicy and WeightedSigner with the server's leanSPHINCS key, as one permission
///      whose id is the first four bytes of the keccak of their install data), then ParentExecutor(parent, 0). Its
///      grants are signed as `createSliceWalletServiceAccount` signs them: root type, the policy's slot and the key's
///      approval, then an explicit-mode `TypedDataSign` tail, in ERC-6492 while the account has no code.
contract ServiceAccountTest is GrantSigningFixture {
    address private constant LEAN = LeanSphincs.VERIFIER;
    /// @dev `sliceWalletRetiredServiceAccountKey`: a leanSPHINCS key nobody holds a secret for, this hash followed
    ///      by eight zero bytes to a key's 40.
    bytes32 private constant RETIRED_KEY = keccak256("Slice service account root: no secret");
    /// @dev `maximumSliceIdRootSignatureBytes`: what Slice ID reserves for a grant's account signature.
    uint256 private constant ROOT_SIGNATURE_RESERVE = 16_384;

    LeanSphincsTestSigner private server;
    LeanSphincsTestSigner private nextServer;
    GrantSignaturePolicy private grantPolicy;
    ParentExecutor private executor;
    Erc6492BootstrapFactory private bootstrap;
    address private parent = makeAddr("parent account");
    address private account;

    function setUp() public {
        _deployKernelV4();
        _owners();
        vm.etch(LEAN, type(LeanSphincsAdapter).runtimeCode);
        vm.etch(DELEGATION_VERIFIER, address(new DelegationVerifier()).code);
        server = _leanSphincsKey(keccak256("server key"));
        nextServer = _leanSphincsKey(keccak256("next server key"));
        grantPolicy = new GrantSignaturePolicy();
        executor = new ParentExecutor();
        bootstrap = new Erc6492BootstrapFactory();
        vm.warp(1_800_000_000);
    }

    // ==================== Signing grants ====================

    function test_signsGrantUndeployedThroughErc6492() public {
        KernelInstall[] memory installs = _creation(server);
        account = _accountAddress(installs, 0);
        Grant memory grant = _grant();
        bytes memory signature = _rootSignature(_permissionId(server), server, grant);
        bytes memory wrapped = _wrap(installs, signature);
        (bool valid, uint256 gas) = _erc6492(account, grant.hash, wrapped);
        assertTrue(valid, "the creation's grant root signs undeployed");
        assertEq(account.code.length, 0, "the check leaves no code");
        // Slice's largest service grant (the shop's lists) fits Slice ID's reserve.
        assertLe(wrapped.length, ROOT_SIGNATURE_RESERVE, "within the root signature reserve");
        console2.log("undeployed: ERC-6492 eth_call gas %d, signature bytes %d", gas, wrapped.length);
        console2.log("  of which the account's own signature %d bytes", signature.length);
    }

    function test_signsGrantDeployed() public {
        KernelInstall[] memory installs = _creation(server);
        account = kernelFactory.deploy(installs, 0);
        assertEq(IServiceAccountKernel(account).root(), _permissionRoot(_permissionId(server)), "the grant root");
        Grant memory grant = _grant();
        bytes memory signature = _rootSignature(_permissionId(server), server, grant);
        (bool ok, bytes memory answer) =
            account.staticcall(abi.encodeCall(IServiceAccountKernel.isValidSignature, (grant.hash, signature)));
        assertTrue(ok && abi.decode(answer, (bytes4)) == MAGIC, "the grant root signs deployed");
        console2.log(
            "deployed: ERC-1271 call gas %d, signature bytes %d", vm.lastCallGas().gasTotalUsed, signature.length
        );
        // The creation's wrapper stays valid on the deployed account.
        (bool valid,) = _erc6492(account, grant.hash, _wrap(installs, signature));
        assertTrue(valid, "a creation's wrapper after deployment");
    }

    function test_signsOnlyGrantsOfItsLists() public {
        account = kernelFactory.deploy(_creation(server), 0);
        Grant memory grant = _grantFor("https://api.slice.so", "stores:write");
        assertFalse(
            _accepts(account, grant.hash, _rootSignature(_permissionId(server), server, grant)), "a scope not listed"
        );
        grant = _grantFor("https://evil.example", "base");
        assertFalse(
            _accepts(account, grant.hash, _rootSignature(_permissionId(server), server, grant)),
            "an audience not listed"
        );
        grant = _grant();
        assertFalse(
            _accepts(account, grant.hash, _rootSignature(_permissionId(server), nextServer, grant)), "another key"
        );
    }

    // ==================== What the root can't do ====================

    function test_rootCannotExecuteInstallOrChangeRoot() public {
        KernelInstall[] memory installs = _creation(server);
        account = kernelFactory.deploy(installs, 0);
        vm.deal(account, 1 ether);
        KernelInstall[] memory other = _creation(nextServer);
        KernelInstall[] memory grantRoot = new KernelInstall[](2);
        (grantRoot[0], grantRoot[1]) = (other[0], other[1]);
        bytes[3] memory calls = [
            _single(makeAddr("recipient"), 1 ether, ""),
            abi.encodeCall(IServiceAccountKernel.installModule, (grantRoot)),
            abi.encodeCall(IServiceAccountKernel.setRoot, (grantRoot, true, _grantRootUninstall(_permissionId(server))))
        ];
        for (uint256 i; i < calls.length; i++) {
            // The key's valid approval of the operation: the policy refuses every operation.
            PackedUserOperation memory op = _op(account, _rootNonce(0, false), "", calls[i]);
            bytes32 digest =
                _finalDigest(address(signer), true, _signingHash(op), op.nonce, keccak256(_serverConfig(server)));
            bytes memory approval =
                _keyApproval(LEAN, abi.encodePacked(server.publicKey()), _leanSphincsSignature(server, digest));
            op.signature = _permissionSignature(1, approval);
            PackedUserOperation[] memory ops = new PackedUserOperation[](1);
            ops[0] = op;
            vm.expectRevert(abi.encodeWithSelector(IEntryPoint.FailedOp.selector, 0, "AA24 signature error"));
            vm.prank(submitter, submitter);
            ENTRY_POINT.handleOps(ops, payable(submitter));
        }
        // Nor does anyone call the account's configuration directly.
        bytes memory uninstall = _grantRootUninstall(_permissionId(server));
        vm.expectRevert();
        IServiceAccountKernel(account).installModule(grantRoot);
        vm.expectRevert();
        IServiceAccountKernel(account).setRoot(grantRoot, true, uninstall);
        assertEq(account.balance, 1 ether, "nothing left the account");
        assertEq(IServiceAccountKernel(account).root(), _permissionRoot(_permissionId(server)), "the root stays");
    }

    // ==================== Replacing and retiring ====================

    function test_parentReplacesTheKeyUndeployed() public {
        _replace(false);
    }

    function test_parentReplacesTheKeyDeployed() public {
        _replace(true);
    }

    function test_parentRetiresTheAccount() public {
        KernelInstall[] memory installs = _creation(server);
        account = _accountAddress(installs, 0);
        Grant memory grant = _grant();
        bytes memory old = _rootSignature(_permissionId(server), server, grant);
        KernelInstall[] memory retired = new KernelInstall[](1);
        address[] memory owners = new address[](1);
        owners[0] = _keyId(LEAN, abi.encodePacked(RETIRED_KEY, bytes8(0)));
        uint24[] memory weights = new uint24[](1);
        weights[0] = 1;
        retired[0] = _rootInstall(address(validator), abi.encode(owners, weights, uint24(1), bytes32(0)));
        vm.startPrank(parent);
        kernelFactory.deploy(installs, 0);
        _setRootThroughLink(retired, _permissionId(server));
        vm.stopPrank();
        assertEq(IServiceAccountKernel(account).root(), bytes21(abi.encodePacked(bytes1(0x01), address(validator))));
        assertFalse(_accepts(account, grant.hash, old), "the old key's grants fail");
        (bool valid,) = _erc6492(account, grant.hash, _wrap(installs, old));
        assertFalse(valid, "and its creation's wrapper");
    }

    function test_onlyTheParentActsThroughTheLink() public {
        account = kernelFactory.deploy(_creation(server), 0);
        KernelInstall[] memory next = _grantRoot(nextServer);
        bytes memory call = _setRootCall(next, _permissionId(server));
        vm.expectRevert();
        executor.execute(account, SINGLE_MODE, call);
        assertEq(IServiceAccountKernel(account).root(), _permissionRoot(_permissionId(server)));
    }

    function _replace(bool deployed) private {
        KernelInstall[] memory installs = _creation(server);
        account = _accountAddress(installs, 0);
        if (deployed) kernelFactory.deploy(installs, 0);
        Grant memory grant = _grant();
        bytes memory old = _rootSignature(_permissionId(server), server, grant);
        vm.startPrank(parent);
        uint256 start = gasleft();
        if (!deployed) kernelFactory.deploy(installs, 0);
        _setRootThroughLink(_grantRoot(nextServer), _permissionId(server));
        uint256 used = start - gasleft();
        vm.stopPrank();
        console2.log(deployed ? "replacement, deployed: gas %d" : "replacement with the deployment: gas %d", used);
        assertEq(IServiceAccountKernel(account).root(), _permissionRoot(_permissionId(nextServer)), "the new root");
        assertFalse(_accepts(account, grant.hash, old), "the old key's grants fail at once");
        (bool valid,) = _erc6492(account, grant.hash, _wrap(installs, old));
        assertFalse(valid, "and its creation's wrapper");
        assertTrue(
            _accepts(account, grant.hash, _rootSignature(_permissionId(nextServer), nextServer, grant)),
            "the new key's pass"
        );
    }

    /// @dev The parent's call through the link: the account sets `packages` as its root and uninstalls the current
    ///      grant root.
    function _setRootThroughLink(KernelInstall[] memory packages, bytes4 current) private {
        executor.execute(account, SINGLE_MODE, _setRootCall(packages, current));
    }

    /// @dev The account's call to itself, in Kernel's single execution mode.
    function _setRootCall(KernelInstall[] memory packages, bytes4 current) private view returns (bytes memory) {
        return abi.encodePacked(
            account,
            uint256(0),
            abi.encodeCall(IServiceAccountKernel.setRoot, (packages, true, _grantRootUninstall(current)))
        );
    }

    // ==================== The account ====================

    /// @dev Slice's largest service grant's lists: the shop's (the API's `base` and `purchases:write`, the
    ///      registry's `authorizations:verify`, `base` and `id:session:manage`), by distinct hash in ascending order.
    function _limits() private pure returns (GrantLimits memory limits) {
        bytes32[] memory audiences = new bytes32[](2);
        (audiences[0], audiences[1]) =
            _ascending(keccak256("https://api.slice.so"), keccak256("https://id-registry.slice.so"));
        bytes32[] memory scopes = new bytes32[](4);
        scopes[0] = keccak256("base");
        scopes[1] = keccak256("purchases:write");
        scopes[2] = keccak256("authorizations:verify");
        scopes[3] = keccak256("id:session:manage");
        for (uint256 i = 1; i < scopes.length; i++) {
            for (uint256 j = i; j > 0 && scopes[j - 1] > scopes[j]; j--) {
                (scopes[j - 1], scopes[j]) = (scopes[j], scopes[j - 1]);
            }
        }
        limits = GrantLimits(false, audiences, false, scopes, 30 days, 60, 3);
    }

    function _ascending(bytes32 left, bytes32 right) private pure returns (bytes32, bytes32) {
        return left < right ? (left, right) : (right, left);
    }

    function _policyData() private pure returns (bytes memory) {
        return abi.encode(type(uint48).max, _limits());
    }

    function _serverConfig(LeanSphincsTestSigner key) private view returns (bytes memory) {
        address[] memory owners = new address[](1);
        owners[0] = _keyId(LEAN, abi.encodePacked(key.publicKey()));
        uint24[] memory weights = new uint24[](1);
        weights[0] = 1;
        return abi.encode(owners, weights, uint24(1), bytes32(0));
    }

    function _permissionId(LeanSphincsTestSigner key) private view returns (bytes4) {
        return bytes4(keccak256(bytes.concat(_policyData(), _serverConfig(key))));
    }

    function _permissionRoot(bytes4 id) private pure returns (bytes21) {
        return bytes21(abi.encodePacked(bytes1(0x02), id));
    }

    function _grantRoot(LeanSphincsTestSigner key) private view returns (KernelInstall[] memory installs) {
        bytes4 id = _permissionId(key);
        installs = new KernelInstall[](2);
        installs[0] = _policyInstall(id, address(grantPolicy), _policyData());
        installs[1] = _signerInstall(id, address(signer), _serverConfig(key));
    }

    function _creation(LeanSphincsTestSigner key) private view returns (KernelInstall[] memory installs) {
        KernelInstall[] memory root = _grantRoot(key);
        installs = new KernelInstall[](3);
        (installs[0], installs[1]) = (root[0], root[1]);
        installs[2] = KernelInstall(2, address(executor), abi.encode(parent, uint256(0)), "");
    }

    /// @dev Kernel's uninstall data for a grant root: each of its modules' id.
    function _grantRootUninstall(bytes4 id) private pure returns (bytes memory) {
        bytes[] memory data = new bytes[](2);
        (data[0], data[1]) = (abi.encodePacked(bytes32(id)), abi.encodePacked(bytes32(id)));
        return abi.encode(data);
    }

    // ==================== Grants and signatures ====================

    function _grant() private view returns (Grant memory) {
        return _grantFor("https://api.slice.so", "purchases:write");
    }

    /// @dev A 30-day grant of the shop's service session, holding `scope` at `audience` beside the registry's.
    function _grantFor(string memory audience, string memory scope) private view returns (Grant memory grant) {
        DelegationVerifier.Delegation memory delegation;
        delegation.audienceScopes = new DelegationVerifier.AudienceScope[](2);
        string[] memory scopes = new string[](2);
        (scopes[0], scopes[1]) = ("base", scope);
        delegation.audienceScopes[0] = DelegationVerifier.AudienceScope(audience, scopes);
        string[] memory registry = new string[](3);
        (registry[0], registry[1], registry[2]) = ("authorizations:verify", "base", "id:session:manage");
        delegation.audienceScopes[1] = DelegationVerifier.AudienceScope("https://id-registry.slice.so", registry);
        delegation.issuer = string.concat("eip155:", vm.toString(block.chainid), ":", vm.toString(account));
        delegation.delegate = "urn:ietf:params:oauth:jwk-thumbprint:sha-256:0000000000000000000000000000000000000000000";
        delegation.id = keccak256("authorization id");
        delegation.validAfter = uint64(block.timestamp);
        delegation.validUntil = uint64(block.timestamp + 30 days);
        delegation.maxRequestValiditySeconds = 60;
        delegation.delegateProfile = "ML-DSA-44";
        delegation.requiredComponents = new string[](4);
        (
            delegation.requiredComponents[0],
            delegation.requiredComponents[1],
            delegation.requiredComponents[2],
            delegation.requiredComponents[3]
        ) = ("@method", "@authority", "@path", "@query");
        grant = _accountGrant(account, delegation);
    }

    /// @dev The account's root signature of a grant: root type, the policy's slot and the key's approval, the tail.
    function _rootSignature(bytes4 id, LeanSphincsTestSigner key, Grant memory grant) private returns (bytes memory) {
        bytes memory approval = _keyApproval(
            LEAN,
            abi.encodePacked(key.publicKey()),
            _leanSphincsSignature(key, _permissionMessage(bytes32(id), grant.digest, keccak256(_serverConfig(key))))
        );
        bytes[] memory signatures = new bytes[](2);
        (signatures[0], signatures[1]) = (grant.slot, approval);
        return bytes.concat(hex"00", abi.encode(signatures), grant.trailer);
    }

    /// @dev The ERC-6492 wrapper the wallet writes: the creation compressed through the bootstrap factory.
    function _wrap(KernelInstall[] memory installs, bytes memory signature) private view returns (bytes memory) {
        return bytes.concat(
            abi.encode(address(bootstrap), abi.encodeCall(bootstrap.deploy, (installs, 0)), signature), ERC6492_MAGIC
        );
    }
}
