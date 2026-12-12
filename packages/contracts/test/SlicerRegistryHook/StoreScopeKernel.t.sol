// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IProductsModule} from "slice/interfaces.sol";
import {Vm} from "forge-std/Vm.sol";
import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {SlicerRegistryHook} from "../../src/hooks/SlicerRegistryHook.sol";
import {IAccountExecute} from "../../src/interfaces/IAccountExecute.sol";
import {Erc7562Trace} from "../utils/Erc7562Trace.sol";
import {IKernelV4Account} from "../utils/KernelV4Harness.sol";
import {MockSliceCore, MockSlicer} from "./SlicerRegistryHookKernel.t.sol";
import {StoreScopeFixture} from "./StoreScopeFixture.sol";

contract StoreScopeKernelTest is StoreScopeFixture {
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
        IKernelV4Account(account).installModule(_management(_stores(first.slicerId(), 1)));
        vm.stopPrank();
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
            2,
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
        vm.expectEmit(true, true, false, true, address(ENTRY_POINT));
        emit IEntryPoint.UserOperationRevertReason(
            ENTRY_POINT.getUserOpHash(op),
            account,
            op.nonce,
            abi.encodeWithSelector(SlicerRegistryHook.InvalidExecution.selector)
        );
        _submit(op);
    }

    function testRootUpdatesTheLiveScopeInPlace() public {
        _submit(_signedRelease(first));
        assertEq(first.releases(), 1);
        _expectOutOfScope(second);
        assertEq(second.releases(), 0);

        bytes memory update = abi.encodeCall(
            SlicerRegistryHook.updateStores, (_hookId(), _stores(second.slicerId(), 1), _stores(first.slicerId(), 1))
        );
        PackedUserOperation memory op =
            _op(account, ENTRY_POINT.getNonce(account, 0), "", _single(address(hook), 0, update));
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
        data[1] = abi.encodeCall(IProductsModule.removeProduct, (first.slicerId(), 1));
        PackedUserOperation memory op = _signedOperation(_batch(targets, data));
        vm.pauseGasMetering();
        Vm.DebugStep[] memory steps = _traceValidation(op);
        address[3] memory modules = [address(calls), address(timestamp), address(cosigned)];
        for (uint256 i; i < steps.length; i++) {
            assertTrue(
                steps[i].contractAddr != address(hook) && steps[i].contractAddr != SLICE_CORE
                    && steps[i].contractAddr != address(first)
            );
        }
        for (uint256 i; i < modules.length; i++) {
            Erc7562Trace.Report memory report = Erc7562Trace.inspect(steps, account, modules[i]);
            assertFalse(report.touchedUnassociatedStorage, vm.toString(report.unassociatedSlot));
            assertFalse(report.usedBlockedOpcode, vm.toString(uint256(report.blockedOpcode)));
            assertGt(report.reads, 0);
        }
    }
}
