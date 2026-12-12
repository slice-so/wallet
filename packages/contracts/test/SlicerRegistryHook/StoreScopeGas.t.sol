// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {StoreScopeFixture} from "./StoreScopeFixture.sol";
import {SlicerRegistryHook} from "../../src/hooks/SlicerRegistryHook.sol";
import {IKernelV4Account} from "../utils/KernelV4Harness.sol";

contract StoreScopeGasTest is StoreScopeFixture {
    // The corresponding constants in @slicekit/wallet src/protocol/storeScope.ts.
    uint256 private constant INSTALL_BASE = 1_750_000;
    uint256 private constant INSTALL_PER_STORE = 23_000;
    uint256 private constant UPDATE_BASE = 50_000;
    uint256 private constant UPDATE_PER_STORE = 24_000;

    function testInstallOneStore() public {
        _measureInstall(1);
    }

    function testInstallThirtyStores() public {
        _measureInstall(30);
    }

    function testInstallFiftyStores() public {
        _measureInstall(50);
    }

    function testInstallBeyondOAuthLimit() public {
        _measureInstall(100);
    }

    function testAddOneStore() public {
        _measureUpdate(1);
    }

    function testAddFortyNineStores() public {
        _measureUpdate(49);
    }

    function _measureInstall(uint256 count) private {
        bytes memory data = abi.encodeCall(IKernelV4Account.installModule, (_management(_stores(0, count))));
        vm.cool(address(calls));
        vm.cool(address(timestamp));
        vm.cool(address(cosigned));
        vm.cool(address(hook));
        uint256 used = _execute(account, data);
        emit log_named_uint("full management install", used);
        assertTrue(hook.initialized(_hookId(), account));
        assertLe(used, INSTALL_BASE + INSTALL_PER_STORE * count);
    }

    function _measureUpdate(uint256 count) private {
        bytes memory install = abi.encodeCall(IKernelV4Account.installModule, (_management(_stores(0, 1))));
        _execute(account, install);
        bytes memory update =
            abi.encodeCall(SlicerRegistryHook.updateStores, (_hookId(), _stores(1, count), new uint256[](0)));
        vm.cool(address(hook));
        uint256 used = _execute(address(hook), update);
        emit log_named_uint("management store additions", used);
        assertLe(used, UPDATE_BASE + UPDATE_PER_STORE * count);
    }

    /// @dev The call gas of Kernel executing the root's call, after EntryPoint's validation.
    function _execute(address target, bytes memory data) private returns (uint256 used) {
        bytes memory execution = _single(target, 0, data);
        vm.cool(account);
        vm.prank(address(ENTRY_POINT));
        uint256 before = gasleft();
        (bool success, bytes memory result) = account.call(execution);
        used = before - gasleft();
        assertTrue(success, vm.toString(result));
    }
}
