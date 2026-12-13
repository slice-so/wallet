// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IFundsModule, IHook, IProductsModule, ISliceCore, ISlicer} from "slice/interfaces.sol";
import {IERC7579Account} from "../../src/interfaces/IERC7579Account.sol";
import {SlicerRegistryHook} from "../../src/hooks/SlicerRegistryHook.sol";
import {SlicerRegistryHookFixture} from "./SlicerRegistryHook.t.sol";

contract StoreScopeTest is SlicerRegistryHookFixture {
    bytes32 private constant SCOPED = bytes32(abi.encodePacked(hex"0102", bytes4(0x12345678)));

    function setUp() public override {
        super.setUp();
        vm.mockCall(SLICE_CORE, abi.encodeCall(ISliceCore.slicers, (uint256(0))), abi.encode(address(0xCAFE)));
        hook.onInstall(bytes.concat(SCOPED, abi.encode(_one(7))));
    }

    function _one(uint256 id) private pure returns (uint256[] memory ids) {
        ids = new uint256[](1);
        ids[0] = id;
    }

    function _check(bytes memory data) private {
        hook.preCheck(SCOPED, address(0), 0, data);
    }

    function _scope(address account, address first, address second) private view {
        uint256[] memory ids = new uint256[](2);
        ids[0] = 7;
        ids[1] = 0;
        address[] memory stores = hook.storesInScope(SCOPED, account, ids);
        assertEq(stores[0], first);
        assertEq(stores[1], second);
    }

    function testInstallUpdateAndRetire() public {
        assertTrue(hook.isInitialized(address(this)));
        assertTrue(hook.initialized(SCOPED, address(this)));
        _scope(address(this), address(slicer), address(0));
        _scope(ACCOUNT, address(0), address(0));
        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.AlreadyInitialized.selector, address(this)));
        hook.onInstall(bytes.concat(SCOPED, abi.encode(_one(0))));
        vm.prank(ACCOUNT);
        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.NotInitialized.selector, ACCOUNT));
        hook.updateStores(SCOPED, _one(0), _one(7));
        hook.updateStores(SCOPED, _one(0), _one(7));
        _scope(address(this), address(0), address(0xCAFE));
        hook.onUninstall(bytes.concat(SCOPED, abi.encode(_one(7))));
        assertFalse(hook.isInitialized(address(this)));
        _scope(address(this), address(0), address(0));
        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.AlreadyInitialized.selector, address(this)));
        hook.onInstall(bytes.concat(SCOPED));
        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.NotInitialized.selector, address(this)));
        _check(singleExecution(address(slicer), abi.encodePacked(ISlicer.release.selector)));
        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.NotInitialized.selector, address(this)));
        hook.updateStores(SCOPED, _one(0), new uint256[](0));
    }

    function testInstallRefusesEmptyAndDuplicates() public {
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        hook.onInstall(bytes.concat(OTHER_HOOK_ID, abi.encode(new uint256[](0))));
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        hook.onInstall(bytes.concat(OTHER_HOOK_ID, abi.encode(new uint256[](2))));
        assertFalse(hook.initialized(OTHER_HOOK_ID, address(this)));
        vm.prank(ACCOUNT);
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        hook.updateStores(HOOK_ID, _one(1), new uint256[](0));
    }

    function testUpdateRejectsEmptyDuplicateAndMissingRemovalAtomically() public {
        uint256[] memory empty = new uint256[](0);
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        hook.updateStores(SCOPED, empty, _one(7));
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        hook.updateStores(SCOPED, _one(7), empty);
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        hook.updateStores(SCOPED, empty, _one(0));
        hook.updateStores(SCOPED, _one(0), empty);
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        hook.updateStores(SCOPED, _one(0), _one(7));
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        hook.updateStores(SCOPED, empty, new uint256[](2));
        _scope(address(this), address(slicer), address(0xCAFE));
    }

    function testEachScopedIdKeepsItsOwnSelection() public {
        hook.onInstall(bytes.concat(OTHER_HOOK_ID, abi.encode(_one(0))));
        bytes memory edit = abi.encodeWithSelector(IProductsModule.editProductMetadata.selector, uint256(0));
        hook.preCheck(OTHER_HOOK_ID, address(0), 0, singleExecution(address(impostor), edit));
        vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
        _check(singleExecution(address(impostor), edit));

        hook.updateStores(OTHER_HOOK_ID, _one(7), _one(0));
        _scope(address(this), address(slicer), address(0));
        uint256[] memory ids = new uint256[](2);
        ids[0] = 7;
        ids[1] = 0;
        address[] memory other = hook.storesInScope(OTHER_HOOK_ID, address(this), ids);
        assertEq(other[0], address(slicer));
        assertEq(other[1], address(0));
        vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
        hook.preCheck(OTHER_HOOK_ID, address(0), 0, singleExecution(address(impostor), edit));
    }

    function testChecksOnlyFirstArgumentOfProductAndConfigureCalls() public {
        bytes4[2] memory selectors = [IProductsModule.editProductMetadata.selector, IHook.configure.selector];
        for (uint256 i; i < selectors.length; i++) {
            _check(singleExecution(address(impostor), abi.encodeWithSelector(selectors[i], uint256(7), uint256(32))));
            vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
            _check(singleExecution(address(slicer), abi.encodeWithSelector(selectors[i], uint256(32), uint256(7))));
        }
    }

    function testStoreContractCallsCheckCanonicalTargetAndSelection() public {
        bytes4[2] memory selectors = [ISlicer._addCurrencies.selector, ISlicer.release.selector];
        for (uint256 i; i < selectors.length; i++) {
            bytes memory data = abi.encodeWithSelector(selectors[i], uint256(0));
            _check(singleExecution(address(slicer), data));
            vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
            _check(singleExecution(address(impostor), data));
        }
        hook.updateStores(SCOPED, _one(0), _one(7));
        for (uint256 i; i < selectors.length; i++) {
            vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
            _check(singleExecution(address(slicer), abi.encodeWithSelector(selectors[i], uint256(0))));
        }
    }

    function testChecksEveryCallInTryBatch() public {
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution(address(slicer), 0, abi.encodeCall(ISlicer._addCurrencies, (new address[](0))));
        calls[1] = Execution(address(impostor), 0, abi.encodeWithSignature("edit(uint256)", 7));
        bytes32 mode = bytes32(bytes2(0x0101));
        _check(abi.encodeCall(IERC7579Account.execute, (mode, abi.encode(calls))));
        calls[1].callData = abi.encodeWithSignature("edit(uint256)", 1);
        vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
        _check(abi.encodeCall(IERC7579Account.execute, (mode, abi.encode(calls))));
    }

    function testRejectsShortCalldataAndUnsupportedModes() public {
        for (uint256 i; i < 36; i++) {
            vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
            _check(singleExecution(address(slicer), new bytes(i)));
        }
        bytes32[4] memory invalid =
            [bytes32(bytes1(0xff)), bytes32(bytes1(0xfe)), bytes32(bytes2(0x0002)), bytes32(uint256(1))];
        for (uint256 i; i < invalid.length; i++) {
            vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
            _check(
                abi.encodeCall(
                    IERC7579Account.execute,
                    (invalid[i], abi.encodePacked(address(slicer), uint256(0), hex"11223344", uint256(7)))
                )
            );
        }
    }

    function testUnscopableSelectorsRefusedEvenWhenTheirFirstWordMatches() public {
        hook.updateStores(SCOPED, _one(32), _one(7));
        vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
        _check(singleExecution(address(slicer), abi.encodeWithSelector(ISliceCore.slice.selector, uint256(32))));
        vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
        _check(
            singleExecution(
                address(slicer), abi.encodeCall(IFundsModule.batchWithdraw, (address(32), new address[](0)))
            )
        );
    }
}
