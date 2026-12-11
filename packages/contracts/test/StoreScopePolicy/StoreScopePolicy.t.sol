// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {StoreScopePolicy, StoreScope} from "../../src/policies/StoreScopePolicy.sol";
import {PackedUserOperation} from "../../src/kernel-v3/src/interfaces/PackedUserOperation.sol";
import {Execution} from "../../src/kernel-v3/src/types/Structs.sol";
import {IERC7579Account} from "../../src/interfaces/IERC7579Account.sol";
import {IAccountExecute} from "../../src/interfaces/IAccountExecute.sol";

contract StoreScopePolicyTest is Test {
    bytes32 private constant ID = bytes32(bytes4(0x12345678));
    address private constant STORE = address(0xCAFE);
    address private constant OTHER = address(0xBEEF);
    StoreScopePolicy private policy;

    function setUp() public {
        policy = new StoreScopePolicy();
        policy.onInstall(bytes.concat(ID, abi.encode(_one(32, STORE))));
    }

    function _one(uint256 id, address store) private pure returns (StoreScope[] memory items) {
        items = new StoreScope[](1);
        items[0] = StoreScope(id, store);
    }

    function _op(bytes32 mode, bytes memory data) private pure returns (PackedUserOperation memory op) {
        op.callData = abi.encodeCall(IERC7579Account.execute, (mode, data));
    }

    function _single(address target, bytes memory data) private pure returns (PackedUserOperation memory) {
        return _op(0, abi.encodePacked(target, uint256(0), data));
    }

    function _scope(address account, bool oldIn, bool newIn) private view {
        uint256[] memory ids = new uint256[](2);
        ids[0] = 32;
        ids[1] = 0;
        address[] memory stores = new address[](2);
        stores[0] = STORE;
        stores[1] = OTHER;
        (bool[] memory foundIds, bool[] memory foundStores) = policy.storesInScope(ID, account, ids, stores);
        assertEq(foundIds[0], oldIn);
        assertEq(foundStores[0], oldIn);
        assertEq(foundIds[1], newIn);
        assertEq(foundStores[1], newIn);
    }

    function testInstallUpdateAndRetire() public {
        assertTrue(policy.isInitialized(address(this)));
        assertEq(policy.usedIds(address(this)), 1);
        assertEq(uint8(policy.status(ID, address(this))), 1);
        assertEq(policy.checkSignaturePolicy(ID, address(0), 0, ""), 0);
        _scope(address(this), true, false);
        _scope(address(0x123), false, false);
        vm.expectRevert(StoreScopePolicy.InvalidStatus.selector);
        policy.onInstall(bytes.concat(ID, abi.encode(_one(0, OTHER))));
        vm.prank(address(0x123));
        vm.expectRevert(StoreScopePolicy.InvalidStatus.selector);
        policy.updateStores(ID, _one(0, OTHER), _one(32, STORE));
        policy.updateStores(ID, _one(0, OTHER), _one(32, STORE));
        _scope(address(this), false, true);
        policy.onUninstall(bytes.concat(ID));
        assertEq(uint8(policy.status(ID, address(this))), 2);
        assertFalse(policy.isInitialized(address(this)));
        _scope(address(this), false, false);
        vm.expectRevert(StoreScopePolicy.InvalidStatus.selector);
        policy.onInstall(bytes.concat(ID, abi.encode(_one(0, OTHER))));
        vm.expectRevert(StoreScopePolicy.InvalidStatus.selector);
        policy.checkSignaturePolicy(ID, address(0), 0, "");
        vm.expectRevert(StoreScopePolicy.InvalidStatus.selector);
        policy.checkUserOpPolicy(ID, _single(OTHER, abi.encodeWithSignature("other(uint256)", 0)));
        vm.expectRevert(StoreScopePolicy.InvalidStatus.selector);
        policy.updateStores(ID, _one(0, OTHER), new StoreScope[](0));
    }

    function testInstallRefusesEmptyZeroAndDuplicates() public {
        bytes32 id = bytes32(bytes4(0xABCD1234));
        vm.expectRevert(StoreScopePolicy.InvalidScope.selector);
        policy.onInstall(bytes.concat(id, abi.encode(new StoreScope[](0))));
        vm.expectRevert(StoreScopePolicy.InvalidScope.selector);
        policy.onInstall(bytes.concat(id, abi.encode(_one(7, address(0)))));
        StoreScope[] memory two = new StoreScope[](2);
        two[0] = StoreScope(1, STORE);
        two[1] = StoreScope(1, OTHER);
        vm.expectRevert(StoreScopePolicy.InvalidScope.selector);
        policy.onInstall(bytes.concat(id, abi.encode(two)));
        two[1] = StoreScope(2, STORE);
        vm.expectRevert(StoreScopePolicy.InvalidScope.selector);
        policy.onInstall(bytes.concat(id, abi.encode(two)));
        assertEq(uint8(policy.status(id, address(this))), 0);
    }

    function testUpdateRejectsEmptyDuplicateAndMismatchedRemovalAtomically() public {
        StoreScope[] memory empty = new StoreScope[](0);
        vm.expectRevert(StoreScopePolicy.InvalidScope.selector);
        policy.updateStores(ID, empty, _one(32, STORE));
        vm.expectRevert(StoreScopePolicy.InvalidScope.selector);
        policy.updateStores(ID, _one(32, OTHER), empty);
        vm.expectRevert(StoreScopePolicy.InvalidScope.selector);
        policy.updateStores(ID, _one(0, STORE), empty);
        policy.updateStores(ID, _one(0, OTHER), empty);
        vm.expectRevert(StoreScopePolicy.InvalidScope.selector);
        policy.updateStores(ID, empty, _one(0, STORE));
        vm.expectRevert(StoreScopePolicy.InvalidScope.selector);
        policy.updateStores(ID, _one(0, STORE), _one(32, STORE));
        _scope(address(this), true, true);
    }

    function testChecksOnlyFirstArgumentOfProductAndConfigureCalls() public {
        bytes4[2] memory selectors = [bytes4(0x054036c3), bytes4(0xcbb94313)];
        for (uint256 i; i < selectors.length; i++) {
            bytes memory data = abi.encodeWithSelector(selectors[i], uint256(32), uint256(7));
            assertEq(policy.checkUserOpPolicy(ID, _single(OTHER, data)), 0);
            data = abi.encodeWithSelector(selectors[i], uint256(7), uint256(32));
            vm.expectRevert(StoreScopePolicy.StoreOutOfScope.selector);
            policy.checkUserOpPolicy(ID, _single(STORE, data));
        }
    }

    function testStoreContractCallsCheckTheirTarget() public {
        bytes[2] memory data = [
            abi.encodeWithSignature("release(address,address,bool)", address(32), address(0), true),
            abi.encodeWithSignature("_addCurrencies(address[])", new address[](0))
        ];
        for (uint256 i; i < data.length; i++) {
            assertEq(policy.checkUserOpPolicy(ID, _single(STORE, data[i])), 0);
            vm.expectRevert(StoreScopePolicy.StoreOutOfScope.selector);
            policy.checkUserOpPolicy(ID, _single(OTHER, data[i]));
        }
    }

    function testChecksEveryCallInWrappedTryBatch() public {
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution(STORE, 0, abi.encodeWithSignature("_addCurrencies(address[])", new address[](0)));
        calls[1] = Execution(OTHER, 0, abi.encodeWithSignature("edit(uint256)", 32));
        bytes32 mode = bytes32(bytes2(0x0101));
        PackedUserOperation memory op = _op(mode, abi.encode(calls));
        op.callData = bytes.concat(IAccountExecute.executeUserOp.selector, op.callData);
        assertEq(policy.checkUserOpPolicy(ID, op), 0);
        calls[1].callData = abi.encodeWithSignature("edit(uint256)", 1);
        vm.expectRevert(StoreScopePolicy.StoreOutOfScope.selector);
        policy.checkUserOpPolicy(ID, _op(mode, abi.encode(calls)));
    }

    function testRejectsShortCalldataAndUnsupportedModes() public {
        for (uint256 i; i < 36; i++) {
            vm.expectRevert(StoreScopePolicy.InvalidExecution.selector);
            policy.checkUserOpPolicy(ID, _single(STORE, new bytes(i)));
        }
        bytes32[4] memory invalid =
            [bytes32(bytes1(0xff)), bytes32(bytes1(0xfe)), bytes32(bytes2(0x0002)), bytes32(uint256(1))];
        for (uint256 i; i < invalid.length; i++) {
            vm.expectRevert(StoreScopePolicy.InvalidExecution.selector);
            policy.checkUserOpPolicy(
                ID, _op(invalid[i], abi.encodePacked(STORE, uint256(0), hex"11223344", uint256(32)))
            );
        }
    }

    function testUnscopableSelectorsRefusedEvenWhenTheirFirstWordMatches() public {
        bytes4 slice =
            bytes4(keccak256("slice(((address,uint32,bool)[],uint256,address[],uint256,uint40,address,uint8,uint8))"));
        vm.expectRevert(StoreScopePolicy.InvalidExecution.selector);
        policy.checkUserOpPolicy(ID, _single(STORE, abi.encodeWithSelector(slice, uint256(32))));
        vm.expectRevert(StoreScopePolicy.InvalidExecution.selector);
        policy.checkUserOpPolicy(
            ID,
            _single(STORE, abi.encodeWithSignature("batchWithdraw(address,address[])", address(32), new address[](0)))
        );
    }
}
