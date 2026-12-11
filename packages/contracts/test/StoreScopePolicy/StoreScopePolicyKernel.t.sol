// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {StoreScopePolicy, StoreScope} from "../../src/policies/StoreScopePolicy.sol";
import {IAccountExecute} from "../../src/interfaces/IAccountExecute.sol";
import {Erc7562Trace} from "../utils/Erc7562Trace.sol";
import {IKernelV4Account} from "../utils/KernelV4Harness.sol";
import {MockSliceCore, MockSlicer} from "../SlicerRegistryHook/SlicerRegistryHookKernel.t.sol";
import {StoreScopeFixture} from "./StoreScopeFixture.sol";

contract StoreScopePolicyKernelTest is StoreScopeFixture {
    address private constant SLICE_CORE = 0x5Cef0380cE0aD3DAEefef8bDb85dBDeD7965adf9;
    MockSlicer private first;
    MockSlicer private second;

    function setUp() public override {
        super.setUp();
        vm.etch(SLICE_CORE, address(new MockSliceCore()).code);
        first = new MockSlicer(0);
        second = new MockSlicer(1);
        MockSliceCore(SLICE_CORE).register(0, address(first));
        MockSliceCore(SLICE_CORE).register(1, address(second));
        vm.startPrank(account);
        IKernelV4Account(account).installModule(_management(_one(first)));
        vm.stopPrank();
    }

    function _one(MockSlicer store) private view returns (StoreScope[] memory items) {
        items = new StoreScope[](1);
        items[0] = StoreScope(store.slicerId(), address(store));
    }

    function _signedRelease(MockSlicer store) private returns (PackedUserOperation memory op) {
        bytes memory release = abi.encodeCall(MockSlicer.release, (account, address(0), true));
        return _signedOperation(_single(address(store), 0, release));
    }

    function _signedOperation(bytes memory execution) private returns (PackedUserOperation memory op) {
        bytes memory data = bytes.concat(IAccountExecute.executeUserOp.selector, execution);
        uint256 nonce = ENTRY_POINT.getNonce(account, uint192(_permissionNonce(PERMISSION, 0, false) >> 64));
        op = _op(account, nonce, "", data);
        bytes32 proposal = cosigned.hashProposal(account, ID, data, nonce, DEADLINE, 0);
        bytes32 approval = cosigned.hashCoSign(_signingHash(op), DEADLINE);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(CO_SIGNER, approval);
        op.signature = _permissionSignature(
            3,
            abi.encodePacked(
                uint16(sessionSigner.length),
                sessionSigner,
                _leanSphincsSignature(session, proposal),
                r,
                s,
                v,
                bytes6(DEADLINE),
                bytes16(0)
            )
        );
    }

    function _expectOutOfScope(MockSlicer store) private {
        PackedUserOperation memory op = _signedRelease(store);
        vm.expectRevert(
            abi.encodeWithSelector(
                IEntryPoint.FailedOpWithRevert.selector,
                0,
                "AA23 reverted",
                abi.encodeWithSelector(StoreScopePolicy.StoreOutOfScope.selector)
            )
        );
        _submit(op);
    }

    function testRootUpdatesTheLiveScopeInPlace() public {
        _submit(_signedRelease(first));
        assertEq(first.releases(), 1);
        _expectOutOfScope(second);
        assertEq(second.releases(), 0);

        bytes memory update = abi.encodeCall(StoreScopePolicy.updateStores, (ID, _one(second), _one(first)));
        PackedUserOperation memory op =
            _op(account, ENTRY_POINT.getNonce(account, 0), "", _single(address(scope), 0, update));
        op.signature = _rootSignature(op, BOB, 1, _configHash(BOB, 1));
        _submit(op);
        _expectOutOfScope(first);
        _submit(_signedRelease(second));
        assertEq(first.releases(), 1);
        assertEq(second.releases(), 1);
    }

    function testValidationTouchesOnlyAccountAssociatedStorage() public {
        address[] memory targets = new address[](2);
        targets[0] = address(first);
        targets[1] = PRODUCTS;
        bytes[] memory data = new bytes[](2);
        data[0] = abi.encodeCall(MockSlicer.release, (account, address(0), true));
        data[1] = abi.encodeWithSignature("removeProduct(uint256,uint256)", first.slicerId(), 1);
        PackedUserOperation memory op = _signedOperation(_batch(targets, data));
        vm.pauseGasMetering();
        Vm.DebugStep[] memory steps = _traceValidation(op);
        address[4] memory modules = [address(calls), address(timestamp), address(scope), address(cosigned)];
        for (uint256 i; i < modules.length; i++) {
            Erc7562Trace.Report memory report = Erc7562Trace.inspect(steps, account, modules[i]);
            assertFalse(report.touchedUnassociatedStorage, vm.toString(report.unassociatedSlot));
            assertFalse(report.usedBlockedOpcode, vm.toString(uint256(report.blockedOpcode)));
            assertGt(report.reads, 0);
        }
    }
}
