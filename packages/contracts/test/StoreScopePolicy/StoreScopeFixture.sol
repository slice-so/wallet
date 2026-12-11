// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {ScopedCallPolicy, Permission, ParamRule, ParamCondition} from "../../src/policies/ScopedCallPolicy.sol";
import {StoreScopePolicy, StoreScope} from "../../src/policies/StoreScopePolicy.sol";
import {TimestampPolicy} from "../../src/kernel-7579-plugins-v3/policies/timestamp/src/TimestampPolicy.sol";
import {SlicerRegistryHook} from "../../src/hooks/SlicerRegistryHook.sol";
import {LeanSphincsAdapter} from "../../src/verifiers/LeanSphincsAdapter.sol";
import {CosignedSessionSignerHarness} from "../CosignedSessionSigner/CosignedSessionSigner.t.sol";
import {LeanSphincsTestSigner} from "../utils/LeanSphincsTestSigner.sol";
import {WeightedOwnersFixture} from "../WeightedOwners/WeightedOwnersFixture.sol";

abstract contract StoreScopeFixture is WeightedOwnersFixture {
    uint48 internal constant DEADLINE = 2_000_000_000;
    uint256 internal constant CO_SIGNER = 0xC051;
    address internal constant PRODUCTS = 0xb9d5B99d5D0fA04dD7eb2b0CD7753317C2ea1a84;
    address internal account;
    StoreScopePolicy internal scope;
    ScopedCallPolicy internal calls;
    TimestampPolicy internal timestamp;
    SlicerRegistryHook internal hook;
    CosignedSessionSignerHarness internal cosigned;
    LeanSphincsTestSigner internal session;
    bytes internal sessionSigner;

    function setUp() public virtual {
        vm.warp(1_800_000_000);
        _deployKernelV4();
        _owners();
        KernelInstall[] memory root = new KernelInstall[](1);
        root[0] = _rootInstall(address(validator), _config(BOB, 1));
        account = kernelFactory.deploy(root, 0);
        scope = new StoreScopePolicy();
        calls = new ScopedCallPolicy();
        timestamp = new TimestampPolicy();
        hook = new SlicerRegistryHook();
        cosigned = new CosignedSessionSignerHarness();
        session = _leanSphincsKey(keccak256("session"));
        sessionSigner = abi.encodePacked(address(new LeanSphincsAdapter()), session.publicKey());
    }

    /// @dev The 18 rules of a management connection with every OAuth operation. The seven ProductsModule
    ///      selectors and nine configure(HookTarget,bytes) targets take no argument rules. The two
    ///      Slicer selectors reach any canonical store and release must pay the account immediately.
    function _rules() private view returns (Permission[] memory rules) {
        bytes4[7] memory products =
            [bytes4(0xc45f375b), 0x4e1036cc, 0x054036c3, 0x5287d535, 0xaa29dab5, 0x93a48062, 0x5459c53b];
        rules = new Permission[](18);
        for (uint256 i; i < products.length; i++) {
            rules[i] = _allow(PRODUCTS, products[i]);
        }
        for (uint256 i; i < 9; i++) {
            rules[7 + i] = _allow(address(uint160(0x7000 + i)), 0xcbb94313);
        }
        rules[16] = _allow(address(0), bytes4(keccak256("_addCurrencies(address[])")));
        rules[17] = _allow(address(0), bytes4(keccak256("release(address,address,bool)")));
        rules[17].rules = new ParamRule[](2);
        for (uint256 i; i < 2; i++) {
            bytes32[] memory words = new bytes32[](1);
            words[0] = bytes32(i == 0 ? uint256(uint160(account)) : uint256(1));
            rules[17].rules[i] = ParamRule(ParamCondition.EQUAL, uint64(i * 64), words);
        }
    }

    function _management(StoreScope[] memory stores) internal view returns (KernelInstall[] memory modules) {
        modules = new KernelInstall[](5);
        modules[0] = _policyInstall(PERMISSION, address(calls), abi.encode(_rules()));
        modules[1] = _policyInstall(PERMISSION, address(timestamp), abi.encode(uint48(1), DEADLINE));
        modules[2] = _policyInstall(PERMISSION, address(scope), abi.encode(stores));
        modules[3] = _signerInstall(PERMISSION, address(cosigned), abi.encode(sessionSigner, vm.addr(CO_SIGNER)));
        bytes memory hookId = abi.encodePacked(hex"0102", PERMISSION, bytes16(0));
        modules[4] = KernelInstall(11, address(hook), bytes.concat(bytes32(hookId)), hookId);
    }

    function _stores(uint256 first, uint256 count) internal pure returns (StoreScope[] memory stores) {
        stores = new StoreScope[](count);
        for (uint256 i; i < count; i++) {
            stores[i] = StoreScope(first + i, address(uint160(0x8000 + first + i)));
        }
    }
}
