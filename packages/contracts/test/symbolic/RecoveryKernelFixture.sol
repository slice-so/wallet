// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {ValidationData, _parseValidationData} from "account-abstraction/core/Helpers.sol";
import {LibClone} from "solady/utils/LibClone.sol";
import {KernelInstall} from "src/factories/Erc6492BootstrapFactory.sol";
import {TimelockPolicy} from "src/policies/TimelockPolicy.sol";
import {ScopedCallPolicy, Permission} from "src/policies/ScopedCallPolicy.sol";
import {DETERMINISTIC_DEPLOYER, ENTRY_POINT_V09} from "../utils/EntryPointV09.sol";
import {IKernelV4Account} from "../utils/KernelV4Harness.sol";
import {GuardianSignatures} from "../WeightedOwners/GuardianSignatures.sol";
import {WeightedOwnersFixture} from "../WeightedOwners/WeightedOwnersFixture.sol";
import {SignerProofVerifier} from "./WeightedSignerModel.sol";

interface IRecoveryKernel is IKernelV4Account {
    function initialize(KernelInstall[] calldata packages) external;
    function uninstallModule(uint256 moduleType, address module, bytes calldata data) external;
    function root() external view returns (bytes21);
    error InvalidVid(bytes21 id);
    error ModuleInstallFailed();
}

/// One zero-fee operation. Leave nonce sequencing out so even an identical replay reaches the policies.
/// Reverting here rolls back validation writes, including the timelock's consumption of a pending proposal.
contract RecoveryEntryPoint {
    bytes32 public transient getCurrentUserOpHash;
    error Refused();
    error OutsideWindow();
    error ExecutionFailed();

    function submit(PackedUserOperation calldata op, bytes32 hash) external {
        uint256 result = IKernelV4Account(op.sender).validateUserOp(op, hash, 0);
        ValidationData memory data = _parseValidationData(result);
        if (data.aggregator != address(0)) revert Refused();
        // EntryPoint v0.9 timestamp mode. Every check keeps both bounds below bit 47.
        if (block.timestamp <= data.validAfter || block.timestamp > data.validUntil) revert OutsideWindow();
        getCurrentUserOpHash = hash;
        (bool executed,) = op.sender.call(op.callData);
        getCurrentUserOpHash = 0;
        if (!executed) revert ExecutionFailed();
    }
}

abstract contract RecoveryKernelFixture is WeightedOwnersFixture {
    address internal constant ORIGINAL = address(0xb0b);
    address internal constant CANCEL = address(0xcace);
    bytes4 internal constant NEXT = 0xa1100002;
    address private constant VERIFIER = address(0xbbcc);
    address private implementation;
    address internal account;
    ScopedCallPolicy internal calls;
    TimelockPolicy internal timelock;

    function setUp() public {
        vm.chainId(8453);
        // Halmos has no readFile/parseJsonBytes. Read only the released UUPS constructor and its
        // EntryPoint argument. The proxy uses the same Solady creation code as KernelFactory.
        if (DETERMINISTIC_DEPLOYER.code.length == 0) {
            string[] memory cmd = new string[](4);
            cmd[0] = "jq";
            cmd[1] = "-jr";
            cmd[2] = ".contracts[0] | select(.name == \"KernelUUPS\") | .init_code";
            cmd[3] = "deployments/kernel-v0.4.0.json";
            bytes memory init = vm.ffi(cmd);
            address kernel;
            assembly ("memory-safe") {
                kernel := create(0, add(init, 32), mload(init))
            }
            assert(kernel.code.length > 0);
            implementation = kernel;
            vm.etch(ENTRY_POINT_V09, type(RecoveryEntryPoint).runtimeCode);
        } else {
            // The Forge witness also runs the released factory and EntryPoint.
            _deployKernelV4();
        }
        vm.etch(VERIFIER, type(SignerProofVerifier).runtimeCode);
        _owners();
        calls = new ScopedCallPolicy();
        timelock = new TimelockPolicy();
        account = _account();
    }

    function _account() internal returns (address wallet) {
        KernelInstall[] memory root = new KernelInstall[](1);
        root[0] = _rootInstall(address(validator), _singleOwner(ORIGINAL, 0));
        if (implementation == address(0)) return kernelFactory.deploy(root, uint160(account));
        wallet = LibClone.deployERC1967(implementation);
        (bool ok,) = wallet.call(abi.encodeCall(IRecoveryKernel.initialize, (root)));
        assert(ok);
    }

    function _singleOwner(address owner, bytes32 salt) internal pure returns (bytes memory) {
        address[] memory ids = new address[](1);
        uint24[] memory weights = new uint24[](1);
        ids[0] = owner;
        weights[0] = 1;
        return abi.encode(ids, weights, uint24(1), salt);
    }

    function _guardians(bytes4 id) internal pure returns (bytes memory) {
        address[] memory ids = new address[](2);
        uint24[] memory weights = new uint24[](2);
        ids[0] = _keyId(VERIFIER, hex"02");
        ids[1] = _keyId(VERIFIER, hex"01");
        weights[0] = weights[1] = 1;
        return GuardianSignatures.config(ids, weights, 2, bytes32(uint256(id == PERMISSION ? 0 : 1)));
    }

    function _method(bytes4 id, uint48 delay, uint48 duration) internal view returns (KernelInstall[] memory p) {
        Permission[] memory rules = new Permission[](3);
        rules[0] = _allow(address(validator), validator.onUninstall.selector);
        rules[1] = _allow(address(validator), validator.onInstall.selector);
        rules[2] = _allow(address(timelock), timelock.createProposal.selector);
        p = new KernelInstall[](3);
        p[0] = _policyInstall(id, address(calls), abi.encode(rules));
        p[1] = _policyInstall(id, address(timelock), abi.encode(delay, duration, CANCEL));
        p[2] = _signerInstall(id, address(signer), _guardians(id));
    }

    function _install(address wallet, KernelInstall[] memory p) internal {
        vm.prank(wallet);
        (bool ok,) = wallet.call(abi.encodeCall(IKernelV4Account.installModule, (p)));
        assert(ok);
    }

    function _rotation(bytes memory config) internal view returns (bytes memory) {
        address[] memory targets = new address[](2);
        targets[0] = targets[1] = address(validator);
        bytes[] memory data = new bytes[](2);
        data[0] = abi.encodeCall(validator.onUninstall, (""));
        data[1] = abi.encodeCall(validator.onInstall, (config));
        return _batch(targets, data);
    }

    function _hash(PackedUserOperation memory op) internal view returns (bytes32) {
        bytes32 domain = keccak256(
            abi.encode(DOMAIN_TYPEHASH, keccak256("ERC4337"), keccak256("1"), block.chainid, ENTRY_POINT_V09)
        );
        return _typedDataHash(domain, _structHash(op));
    }

    function _approvalFor(bytes memory key, bytes32 digest) private pure returns (bytes memory) {
        return _keyApproval(VERIFIER, key, abi.encodePacked(keccak256(abi.encodePacked(key, digest))));
    }

    function _signed(address wallet, bytes4 id, uint64 sequence, bytes memory data)
        internal
        view
        returns (PackedUserOperation memory op)
    {
        op = _op(wallet, _permissionNonce(id, sequence, false), "", data);
        bytes32 config = keccak256(_guardians(id));
        bytes32 proposal = GuardianSignatures.proposalDigest(address(signer), wallet, id, data, op.nonce, config);
        bytes32 finalHash = GuardianSignatures.finalDigest(address(signer), _hash(op), config, false);
        op.signature =
            _permissionSignature(2, bytes.concat(_approvalFor(hex"02", proposal), _approvalFor(hex"01", finalHash)));
    }

    function _attempt(PackedUserOperation memory op, bytes4 expected) internal {
        (bool ok, bytes memory result) =
            ENTRY_POINT_V09.call(abi.encodeCall(RecoveryEntryPoint.submit, (op, _hash(op))));
        if (expected == 0) assert(ok && result.length == 0);
        else assert(!ok && result.length == 4 && bytes4(result) == expected);
    }

    function _creation(address wallet, bytes4 id, bytes memory batch, uint256 nonce, uint64 sequence)
        internal
        view
        returns (PackedUserOperation memory)
    {
        bytes memory create = abi.encodeCall(timelock.createProposal, (bytes32(id), batch, nonce));
        return _signed(wallet, id, sequence, _single(address(timelock), 0, create));
    }

    function _propose(bytes4 id, bytes memory batch, uint64 sequence)
        internal
        returns (PackedUserOperation memory execution)
    {
        execution = _signed(account, id, sequence + 1, batch);
        _attempt(_creation(account, id, batch, execution.nonce, sequence), 0);
    }

    function _remove(KernelInstall memory p) internal {
        vm.prank(account);
        (bool ok,) = account.call(
            abi.encodeCall(
                IRecoveryKernel.uninstallModule, (p.moduleType, p.module, abi.encode(p.moduleData, p.internalData))
            )
        );
        assert(ok);
    }
}
