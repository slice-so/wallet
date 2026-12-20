// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ENTRY_POINT_V09} from "../utils/EntryPointV09.sol";
import {Test} from "forge-std/Test.sol";
import {Multicall} from "@openzeppelin-4.8.0/utils/Multicall.sol";
import {IFundsModule, IHook, IProductsModule, ISliceCore, ISlicer} from "slice/interfaces.sol";
import {HookTarget, HookScope} from "slice/types/Hook.sol";
import {SliceParams} from "slice/types/Inputs.sol";
import {Contracts} from "slice/utils/Contracts.sol";
import {SlicerRegistryHook} from "src/hooks/SlicerRegistryHook.sol";
import {IERC7579Account} from "src/interfaces/IERC7579Account.sol";
import {Execution} from "src/kernel-v3/src/types/Structs.sol";

contract SlicerRegistryHookReads {
    uint128 public slicerId;
    mapping(uint256 => address) public slicers;

    function register(uint256 id, address store) external {
        slicerId = uint128(id);
        slicers[id] = store;
    }
}

contract SlicerRegistryHookSymbolic is Test {
    address private constant ACCOUNT = address(0xABCD);
    address private constant OTHER = address(0xDCBA);
    address private constant STORE = address(0xCAFE);
    address private constant CORE = address(Contracts.SLICE_CORE);
    bytes32 private constant ID = bytes32(hex"010211223344");
    address private constant PRODUCTS = address(Contracts.PRODUCTS_MODULE);
    bytes32 private constant SECOND = bytes32(hex"010255667788");
    SlicerRegistryHook private hook;

    function setUp() public {
        hook = new SlicerRegistryHook();
        vm.etch(CORE, type(SlicerRegistryHookReads).runtimeCode);
        vm.etch(STORE, type(SlicerRegistryHookReads).runtimeCode);
    }

    function _one(uint256 id) private pure returns (uint256[] memory ids) {
        ids = new uint256[](1);
        ids[0] = id;
    }

    function _install(address account, bool scoped, uint256 id) private {
        _success(
            account,
            abi.encodeCall(hook.onInstall, (scoped ? bytes.concat(ID, abi.encode(_one(id))) : bytes.concat(ID)))
        );
    }

    function _success(address account, bytes memory request) private {
        vm.prank(account);
        (bool ok,) = address(hook).call(request);
        assert(ok);
    }

    function _reject(bytes memory request, bytes memory expected) private {
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) = address(hook).call(request);
        assert(!ok && result.length == expected.length && keccak256(result) == keccak256(expected));
    }

    function _read(bytes memory request, bytes memory expected) private view {
        (bool ok, bytes memory result) = address(hook).staticcall(request);
        assert(ok && result.length == expected.length && keccak256(result) == keccak256(expected));
    }

    function _register(address target, uint256 id, address store) private {
        (bool ok,) = target.call(abi.encodeCall(SlicerRegistryHookReads.register, (id, store)));
        assert(ok);
    }

    function _allows(address account, bytes32 mode, bytes memory calls) private returns (bool) {
        bytes memory data = abi.encodeCall(IERC7579Account.execute, (mode, calls));
        vm.prank(account);
        (bool ok, bytes memory result) =
            address(hook).call(abi.encodeCall(hook.preCheck, (ID, ENTRY_POINT_V09, 0, data)));
        if (ok) assert(result.length == 64 && keccak256(result) == keccak256(abi.encode(bytes(""))));
        else assert(result.length == 4 && bytes4(result) == SlicerRegistryHook.InvalidExecution.selector);
        return ok;
    }

    function _single(address account, address target, bytes memory data) private returns (bool) {
        return _allows(account, 0, abi.encodePacked(target, uint256(0), data));
    }

    /// Both direct calls require the registry entry for the reported identity and any installed selection.
    function check_canonical(uint128 reported, uint128 registered, uint128 selected, bool scoped, bool matches) public {
        _install(ACCOUNT, scoped, selected);
        _register(STORE, reported, STORE);
        _register(CORE, registered, matches ? STORE : OTHER);
        bool allowed = matches && registered == reported && (!scoped || selected == reported);
        assert(_single(ACCOUNT, STORE, abi.encodeCall(ISlicer.release, (ACCOUNT, address(0), true))) == allowed);
        assert(_single(ACCOUNT, STORE, abi.encodeCall(ISlicer._addCurrencies, (new address[](1)))) == allowed);
    }

    /// Each product and configuration call in the batch must name a selected store in its first word.
    function check_batch(uint256 selected, uint256 productStore, uint256 hookStore, uint32 product, bool tryMode)
        public
    {
        _install(ACCOUNT, true, selected);
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution(PRODUCTS, 0, abi.encodeCall(IProductsModule.removeProduct, (productStore, product)));
        HookTarget memory target = HookTarget(hookStore, HookScope.Product, product, 0);
        calls[1] = Execution(OTHER, 0, abi.encodeCall(IHook.configure, (target, "")));
        bytes32 mode = tryMode ? bytes32(hex"0101") : bytes32(hex"01");
        assert(_allows(ACCOUNT, mode, abi.encode(calls)) == (productStore == selected && hookStore == selected));
    }

    /// Self calls, multicall and all role changes are refused even with a matching first word.
    function check_forbidden(bool scoped, bytes32 mask, address member) public {
        _install(ACCOUNT, scoped, uint256(mask));
        assert(!_single(ACCOUNT, ACCOUNT, abi.encodeCall(IProductsModule.removeProduct, (uint256(mask), 1))));
        assert(!_single(ACCOUNT, STORE, abi.encodeCall(Multicall.multicall, (new bytes[](0)))));
        assert(!_single(ACCOUNT, STORE, abi.encodeCall(ISlicer.grantRoles, (mask, member))));
        assert(!_single(ACCOUNT, STORE, abi.encodeCall(ISlicer.setRoles, (mask, member))));
        assert(!_single(ACCOUNT, STORE, abi.encodeCall(ISlicer.revokeRoles, (mask, member))));
        assert(!_single(ACCOUNT, STORE, abi.encodeCall(ISlicer.renounceRoles, (mask))));
    }

    /// A selection cannot authorize store creation or batch withdrawal via a matching first word.
    function check_storeWide(bool scoped, address recipient) public {
        _install(ACCOUNT, scoped, 32);
        SliceParams memory params;
        params.controller = recipient;
        assert(_single(ACCOUNT, CORE, abi.encodeCall(ISliceCore.slice, (params))) == !scoped);
        _install(OTHER, scoped, uint160(recipient));
        assert(
            _single(OTHER, CORE, abi.encodeCall(IFundsModule.batchWithdraw, (recipient, new address[](0)))) == !scoped
        );
    }

    /// Replacing one store only changes the calling account's selection, including remove-and-readd.
    function check_update(uint256 oldId, uint256 nextId, uint256 query) public {
        _install(ACCOUNT, true, oldId);
        _install(OTHER, true, oldId);
        _success(ACCOUNT, abi.encodeCall(hook.updateStores, (ID, _one(nextId), _one(oldId))));
        bytes memory data = abi.encodeCall(IProductsModule.removeProduct, (query, 1));
        assert(_single(ACCOUNT, PRODUCTS, data) == (query == nextId));
        assert(_single(OTHER, PRODUCTS, data) == (query == oldId));
    }

    function _batch(Execution memory candidate, uint256 selected, bool first, bool tryMode) private {
        Execution[] memory calls = new Execution[](2);
        calls[first ? 0 : 1] = candidate;
        calls[first ? 1 : 0] = Execution(PRODUCTS, 0, abi.encodeCall(IProductsModule.removeProduct, (selected, 1)));
        assert(!_allows(ACCOUNT, tryMode ? bytes32(hex"0101") : bytes32(hex"01"), abi.encode(calls)));
    }

    function check_forbiddenBatch(bool first, bool tryMode, address recipient) public {
        uint256 id = uint160(recipient);
        _install(ACCOUNT, true, id);
        _batch(
            Execution(CORE, 0, abi.encodeCall(IFundsModule.batchWithdraw, (recipient, new address[](0)))),
            id,
            first,
            tryMode
        );
        _batch(Execution(ACCOUNT, 0, abi.encodeCall(IProductsModule.removeProduct, (id, 1))), id, first, tryMode);
        _batch(Execution(STORE, 0, abi.encodeCall(ISlicer.grantRoles, (bytes32(id), recipient))), id, first, tryMode);
    }

    function check_dynamicBatch(bool first, bool tryMode) public {
        _install(ACCOUNT, true, 32);
        SliceParams memory params;
        params.controller = ACCOUNT;
        _batch(Execution(CORE, 0, abi.encodeCall(ISliceCore.slice, (params))), 32, first, tryMode);
        _batch(Execution(STORE, 0, abi.encodeCall(Multicall.multicall, (new bytes[](0)))), 32, first, tryMode);
    }

    function check_nonCanonicalBatch(bool first, bool tryMode, uint128 id) public {
        _install(ACCOUNT, true, id);
        _register(STORE, id, STORE);
        _register(CORE, id, OTHER);
        _batch(Execution(STORE, 0, abi.encodeCall(ISlicer.release, (ACCOUNT, address(0), true))), id, first, tryMode);
        _batch(Execution(STORE, 0, abi.encodeCall(ISlicer._addCurrencies, (new address[](1)))), id, first, tryMode);
    }

    function _pair(uint256 a, uint256 b) private pure returns (uint256[] memory ids) {
        ids = new uint256[](2);
        ids[0] = a;
        ids[1] = b;
    }

    function _scope(bytes32 permission, uint256 selected, address expected) private view {
        address[] memory stores = new address[](1);
        stores[0] = expected;
        _read(abi.encodeCall(hook.storesInScope, (permission, ACCOUNT, _one(selected))), abi.encode(stores));
    }

    function _two(uint256 id) private {
        _register(CORE, id, STORE);
        _register(CORE, id ^ 1, OTHER);
        _register(CORE, id ^ 2, address(0x1234));
        _register(CORE, id ^ 3, address(0x5678));
        _success(ACCOUNT, abi.encodeCall(hook.onInstall, (bytes.concat(ID, abi.encode(_pair(id, id ^ 1))))));
        _success(ACCOUNT, abi.encodeCall(hook.onInstall, (bytes.concat(SECOND, abi.encode(_one(id))))));
    }

    function check_resize(uint256 id) public {
        _two(id);
        _success(ACCOUNT, abi.encodeCall(hook.updateStores, (ID, _pair(id ^ 2, id ^ 3), _one(id))));
        _scope(ID, id, address(0));
        _scope(ID, id ^ 1, OTHER);
        _scope(ID, id ^ 2, address(0x1234));
        _scope(ID, id ^ 3, address(0x5678));
        assert(_product(id ^ 1));
        assert(_product(id ^ 2));
        assert(_product(id ^ 3));
        // Removing two must leave a live, restricted selection of one.
        _success(ACCOUNT, abi.encodeCall(hook.updateStores, (ID, new uint256[](0), _pair(id ^ 2, id ^ 3))));
        _reject(
            abi.encodeCall(hook.updateStores, (ID, new uint256[](0), _one(id ^ 1))),
            abi.encodeWithSelector(SlicerRegistryHook.InvalidConfiguration.selector)
        );
        _scope(ID, id ^ 1, OTHER);
        _scope(ID, id ^ 2, address(0));
        _scope(ID, id ^ 3, address(0));
        _scope(SECOND, id, STORE);
        _scope(SECOND, id ^ 1, address(0));
        assert(!_product(id));
        assert(_product(id ^ 1));
        assert(!_product(id ^ 2));
        assert(!_product(id ^ 3));
    }

    function _product(uint256 id) private returns (bool) {
        return _single(ACCOUNT, PRODUCTS, abi.encodeCall(IProductsModule.removeProduct, (id, 1)));
    }

    function _invalid(uint256 id, uint256[] memory add, uint256[] memory remove) private {
        _reject(
            abi.encodeCall(hook.updateStores, (ID, add, remove)),
            abi.encodeWithSelector(SlicerRegistryHook.InvalidConfiguration.selector)
        );
        _scope(ID, id, STORE);
        _scope(ID, id ^ 1, OTHER);
        _scope(ID, id ^ 2, address(0));
        _scope(SECOND, id, STORE);
    }

    function check_atomicUpdate(uint256 id) public {
        _two(id);
        uint256[] memory empty = new uint256[](0);
        _invalid(id, empty, _pair(id, id ^ 1));
        _invalid(id, _pair(id ^ 2, id ^ 2), _one(id));
        _invalid(id, _one(id ^ 1), _one(id));
        _invalid(id, empty, _pair(id, id));
        _invalid(id, empty, _pair(id, id ^ 2));
    }

    /// Only the ID alone or the ID with a complete nonempty store list is a configuration.
    function check_configurationEncoding(uint256 selected) public {
        bytes memory invalid = abi.encodeWithSelector(SlicerRegistryHook.InvalidConfiguration.selector);
        _reject(abi.encodeCall(hook.onInstall, (bytes.concat(ID, abi.encode(new uint256[](0))))), invalid);
        bytes memory config = bytes.concat(ID, abi.encode(_one(selected)));
        _reject(abi.encodeCall(hook.onInstall, (bytes.concat(config, bytes32(0)))), invalid);
        _success(ACCOUNT, abi.encodeCall(hook.onInstall, (config)));
        _reject(abi.encodeCall(hook.onUninstall, (bytes.concat(ID, hex"00"))), invalid);
        _success(ACCOUNT, abi.encodeCall(hook.onUninstall, (config)));
    }

    /// Uninstallation hides the old selection and permanently retires the scoped hook ID.
    function check_uninstall(uint256 selected) public {
        _register(CORE, selected, STORE);
        _install(ACCOUNT, true, selected);
        _scope(ID, selected, STORE);
        _success(ACCOUNT, abi.encodeCall(hook.onUninstall, (bytes.concat(ID))));
        _read(abi.encodeCall(hook.initialized, (ID, ACCOUNT)), abi.encode(false));
        _read(abi.encodeCall(hook.isInitialized, (ACCOUNT)), abi.encode(false));
        _scope(ID, selected, address(0));
        bytes memory missing = abi.encodeWithSelector(SlicerRegistryHook.NotInitialized.selector, ACCOUNT);
        bytes memory callData =
            abi.encodePacked(PRODUCTS, uint256(0), abi.encodeCall(IProductsModule.removeProduct, (selected, 1)));
        bytes memory data = abi.encodeCall(IERC7579Account.execute, (bytes32(0), callData));
        _reject(abi.encodeCall(hook.preCheck, (ID, ENTRY_POINT_V09, 0, data)), missing);
        _reject(abi.encodeCall(hook.updateStores, (ID, _one(selected), _one(selected))), missing);
        _reject(
            abi.encodeCall(hook.onInstall, (bytes.concat(ID))),
            abi.encodeWithSelector(SlicerRegistryHook.AlreadyInitialized.selector, ACCOUNT)
        );
    }

    function check_unrestrictedProducts(uint256 id, uint256 product, uint16 kind) public {
        _install(ACCOUNT, false, 0);
        assert(_single(ACCOUNT, PRODUCTS, abi.encodeCall(IProductsModule.removeProduct, (id, product))));
        assert(_single(ACCOUNT, PRODUCTS, abi.encodeCall(IProductsModule.setProductType, (id, kind, "type"))));
    }

    function check_missingStore(uint128 id) public {
        _install(ACCOUNT, true, id);
        _register(STORE, id, STORE);
        (bool ok, bytes memory reason) =
            address(hook).staticcall(abi.encodeCall(hook.storesInScope, (ID, ACCOUNT, _one(id))));
        assert(!ok && reason.length == 4 && bytes4(reason) == SlicerRegistryHook.InvalidConfiguration.selector);
        assert(!_single(ACCOUNT, STORE, abi.encodeCall(ISlicer.release, (ACCOUNT, address(0), true))));
        assert(!_single(ACCOUNT, STORE, abi.encodeCall(ISlicer._addCurrencies, (new address[](1)))));
    }

    function reach_forbidden(bool scoped, bytes32 mask, address member) public {
        check_forbidden(scoped, mask, member);
        assert(false);
    }
}
