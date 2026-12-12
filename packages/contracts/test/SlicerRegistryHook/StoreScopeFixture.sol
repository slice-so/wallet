// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IHook, IProductsModule, ISlicer} from "slice/interfaces.sol";
import {KernelInstall} from "../../src/factories/Erc6492BootstrapFactory.sol";
import {ScopedCallPolicy, Permission, ParamRule, ParamCondition} from "../../src/policies/ScopedCallPolicy.sol";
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
    ScopedCallPolicy internal calls;
    TimestampPolicy internal timestamp;
    SlicerRegistryHook internal hook;
    CosignedSessionSignerHarness internal cosigned;
    LeanSphincsTestSigner internal session;
    bytes internal sessionSigner;

    function _hookId() internal pure returns (bytes32) {
        return bytes32(abi.encodePacked(hex"0102", PERMISSION));
    }

    function setUp() public virtual {
        vm.warp(1_800_000_000);
        _deployKernelV4();
        _owners();
        KernelInstall[] memory root = new KernelInstall[](1);
        root[0] = _rootInstall(address(validator), _config(BOB, 1));
        account = kernelFactory.deploy(root, 0);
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
        bytes4[7] memory products = [
            IProductsModule.addProduct.selector,
            IProductsModule.editProduct.selector,
            IProductsModule.editProductMetadata.selector,
            IProductsModule.removeProduct.selector,
            IProductsModule.setProductType.selector,
            IProductsModule.setProductTypeHooks.selector,
            IProductsModule.setStoreConfig.selector
        ];
        rules = new Permission[](18);
        for (uint256 i; i < products.length; i++) {
            rules[i] = _allow(PRODUCTS, products[i]);
        }
        for (uint256 i; i < 9; i++) {
            rules[7 + i] = _allow(address(uint160(0x7000 + i)), IHook.configure.selector);
        }
        rules[16] = _allow(address(0), ISlicer._addCurrencies.selector);
        rules[17] = _allow(address(0), ISlicer.release.selector);
        rules[17].rules = new ParamRule[](2);
        for (uint256 i; i < 2; i++) {
            bytes32[] memory words = new bytes32[](1);
            words[0] = bytes32(i == 0 ? uint256(uint160(account)) : uint256(1));
            rules[17].rules[i] = ParamRule(ParamCondition.EQUAL, uint64(i * 64), words);
        }
    }

    function _management(uint256[] memory stores) internal view returns (KernelInstall[] memory modules) {
        modules = new KernelInstall[](4);
        modules[0] = _policyInstall(PERMISSION, address(calls), abi.encode(_rules()));
        modules[1] = _policyInstall(PERMISSION, address(timestamp), abi.encode(uint48(1), DEADLINE));
        modules[2] = _signerInstall(PERMISSION, address(cosigned), abi.encode(sessionSigner, vm.addr(CO_SIGNER)));
        bytes32 id = _hookId();
        modules[3] =
            KernelInstall(11, address(hook), bytes.concat(id, abi.encode(stores)), abi.encodePacked(bytes22(id)));
    }

    function _stores(uint256 first, uint256 count) internal pure returns (uint256[] memory stores) {
        stores = new uint256[](count);
        for (uint256 i; i < count; i++) {
            stores[i] = first + i;
        }
    }
}
