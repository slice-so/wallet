// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Contracts} from "slice/utils/Contracts.sol";
import {KernelInstall} from "src/factories/Erc6492BootstrapFactory.sol";
import {RateLimitPolicy} from "src/kernel-7579-plugins-v3/policies/ratelimit/src/RateLimitPolicy.sol";
import {TimestampPolicy} from "src/kernel-7579-plugins-v3/policies/timestamp/src/TimestampPolicy.sol";
import {DenySignaturePolicy} from "src/policies/DenySignaturePolicy.sol";
import {GasPolicy} from "src/policies/GasPolicy.sol";
import {ScopedCallPolicy} from "src/policies/ScopedCallPolicy.sol";
import {SpendingLimitHook} from "src/hooks/SpendingLimitHook.sol";
import {CosignedSessionSigner} from "src/signers/CosignedSessionSigner.sol";
import {WeightedSigner} from "src/signers/WeightedSigner.sol";
import {IRecoveryKernel, RecoveryKernelFixture} from "../symbolic/RecoveryKernelFixture.sol";
import {SignerProofVerifier} from "../symbolic/WeightedSignerModel.sol";
import {AppGrantFixture, GrantToken} from "./AppGrantFixture.sol";

/// The same SDK bytes feed Forge and Halmos. Place the released proxy and the real modules
/// at the addresses the descriptor and deployment manifest name, without rewriting the calls.
abstract contract SdkPermissionFixture is RecoveryKernelFixture, AppGrantFixture {
    enum Grant {
        Checkout,
        Transfer,
        Native,
        Permit2
    }

    string private constant FIXTURE = "test/fixtures/appPermissions.json";
    address internal constant WALLET = 0x1000000000000000000000000000000000000001;
    address internal constant TOKEN = 0x2000000000000000000000000000000000000002;
    address internal constant PRODUCTS = address(Contracts.PRODUCTS_MODULE);
    address internal constant CO_SIGNER = 0xe05fcC23807536bEe418f142D19fa0d21BB0cfF7;
    address internal constant SPONSOR = 0x5555555555555555555555555555555555555555;
    uint128 internal constant WEEKLY_FEES = 410_000_000_000_000;
    uint256 internal constant NATIVE_LIMIT = 0.01 ether;
    bytes32 internal constant IMPLEMENTATION_SLOT = bytes32(uint256(keccak256("eip1967.proxy.implementation")) - 1);

    CosignedSessionSigner internal cosigned;
    address internal verifier;

    function _read(string memory file, string memory path) private returns (bytes memory) {
        if (address(kernelFactory) != address(0)) return vm.parseJsonBytes(vm.readFile(file), path);
        // Halmos supports ffi but not Foundry's JSON cheatcodes.
        string[] memory cmd = new string[](4);
        cmd[0] = "jq";
        cmd[1] = "-jr";
        cmd[2] = path;
        cmd[3] = file;
        return vm.ffi(cmd);
    }

    function _module(string memory name, bytes memory code) private returns (address deployed) {
        bytes memory raw = _read("deployments/addresses.json", string.concat(".contracts.", name, ".address"));
        assert(raw.length == 20);
        deployed = address(bytes20(raw));
        vm.etch(deployed, code);
    }

    function _prepare() internal {
        vm.etch(WALLET, account.code);
        vm.store(WALLET, IMPLEMENTATION_SLOT, vm.load(account, IMPLEMENTATION_SLOT));
        account = WALLET;
        KernelInstall[] memory root = new KernelInstall[](1);
        root[0] = _rootInstall(address(validator), _singleOwner(ORIGINAL, 0));
        (bool ok, bytes memory result) = account.call(abi.encodeCall(IRecoveryKernel.initialize, (root)));
        assert(ok && result.length == 0);
        assert(IRecoveryKernel(account).root() == bytes21(abi.encodePacked(bytes1(0x01), address(validator))));
        validAfter = 1_800_000_000;
        validUntil = validAfter + 1 hours;
        vm.warp(validAfter + 1);
        callPolicy = ScopedCallPolicy(_module("scopedCallPolicy", address(calls).code));
        timestampPolicy = TimestampPolicy(_module("timestampPolicy", type(TimestampPolicy).runtimeCode));
        rateLimitPolicy = RateLimitPolicy(_module("rateLimitPolicy", type(RateLimitPolicy).runtimeCode));
        gasPolicy = GasPolicy(_module("gasPolicy", type(GasPolicy).runtimeCode));
        denySignaturePolicy = DenySignaturePolicy(_module("denySignaturePolicy", type(DenySignaturePolicy).runtimeCode));
        spendingLimitHook = SpendingLimitHook(_module("spendingLimitHook", type(SpendingLimitHook).runtimeCode));
        signer = WeightedSigner(_module("weightedSigner", address(signer).code));
        cosigned = CosignedSessionSigner(_module("cosignedSessionSigner", address(new CosignedSessionSigner()).code));
        verifier = _module("leanSphincsAdapter", type(SignerProofVerifier).runtimeCode);
        token = GrantToken(TOKEN);
    }

    function _key(Grant grant) internal pure returns (bytes memory) {
        return abi.encodePacked(uint64(0), uint256(grant) + 1);
    }

    function _installGrant(Grant grant) internal returns (bytes4 id) {
        string[4] memory names = [".checkout", ".transfer", ".native", ".permit2"];
        string memory path = names[uint256(grant)];
        bytes memory raw = _read(FIXTURE, string.concat(path, ".id"));
        assert(raw.length == 4);
        id = bytes4(raw);
        bytes memory install = _read(FIXTURE, string.concat(path, ".install"));
        vm.prank(account);
        (bool ok, bytes memory result) = account.call(install);
        assert(ok && result.length == 0);
    }
}
