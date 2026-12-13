// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Multicall} from "@openzeppelin-4.8.0/utils/Multicall.sol";
import {ISliceCore, ISlicer} from "slice/interfaces.sol";
import {Test} from "forge-std/Test.sol";
import {DeploySlicerRegistryHookScript} from "../../script/DeploySlicerRegistryHook.s.sol";
import {IAccountExecute} from "../../src/interfaces/IAccountExecute.sol";
import {IERC7579Account} from "../../src/interfaces/IERC7579Account.sol";
import {SlicerRegistryHook} from "../../src/hooks/SlicerRegistryHook.sol";
import {LibERC7579} from "solady/accounts/LibERC7579.sol";

contract MockSlicerIdentity {
    uint128 public immutable slicerId;

    constructor(uint128 id) {
        slicerId = id;
    }
}

/// @dev Answers every call with `size` zero bytes.
contract OversizedAnswer {
    uint256 private immutable size;

    constructor(uint256 size_) {
        size = size_;
    }

    fallback() external {
        uint256 length = size;
        assembly ("memory-safe") {
            return(0, length)
        }
    }
}

/// @dev SlicerRegistryHook called directly, as Kernel calls it from the account: `preCheck` gets the
///      `execute` calldata of the operation, without `executeUserOp`'s selector. SliceCore is mocked to
///      register `slicer` under id 7, which `impostor` claims too. The Kernel composition is in
///      SlicerRegistryHookKernel.t.sol.
abstract contract SlicerRegistryHookFixture is Test {
    struct Execution {
        address target;
        uint256 value;
        bytes callData;
    }

    address internal constant ACCOUNT = address(0x1234);
    address internal constant SLICE_CORE = 0x5Cef0380cE0aD3DAEefef8bDb85dBDeD7965adf9;
    address internal constant PINNED_CREATE2_ADDRESS = 0x2812B9412EE1683d6bcfF6051Cc682b6A4041af7;
    /// @dev Kernel's id for a hook scoped to permission 0x11223344.
    bytes32 internal constant HOOK_ID = bytes32(abi.encodePacked(hex"0102", bytes4(0x11223344), bytes16(0)));
    bytes32 internal constant OTHER_HOOK_ID = bytes32(abi.encodePacked(hex"0102", bytes4(0x11223355), bytes16(0)));

    SlicerRegistryHook internal hook;
    MockSlicerIdentity internal slicer;
    MockSlicerIdentity internal impostor;

    function setUp() public virtual {
        hook = new SlicerRegistryHook();
        slicer = new MockSlicerIdentity(7);
        impostor = new MockSlicerIdentity(7);

        vm.mockCall(SLICE_CORE, abi.encodeCall(ISliceCore.slicers, (uint256(7))), abi.encode(address(slicer)));
        vm.prank(ACCOUNT);
        hook.onInstall(abi.encodePacked(HOOK_ID));
    }

    // ==================== Helpers ====================

    function _assertAllowed(bytes memory data) internal {
        vm.prank(ACCOUNT);
        assertEq(hook.preCheck(HOOK_ID, address(0), 0, data).length, 0);
    }

    function _assertRefused(bytes memory data) internal {
        vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
        vm.prank(ACCOUNT);
        hook.preCheck(HOOK_ID, address(0), 0, data);
    }

    function singleExecution(address target, bytes memory data) internal pure returns (bytes memory) {
        bytes32 mode =
            LibERC7579.encodeMode(LibERC7579.CALLTYPE_SINGLE, LibERC7579.EXECTYPE_DEFAULT, bytes4(0), bytes22(0));
        return abi.encodeCall(IERC7579Account.execute, (mode, abi.encodePacked(target, uint256(0), data)));
    }

    function batchExecution(Execution[] memory calls) internal pure returns (bytes memory) {
        bytes32 mode =
            LibERC7579.encodeMode(LibERC7579.CALLTYPE_BATCH, LibERC7579.EXECTYPE_DEFAULT, bytes4(0), bytes22(0));
        return abi.encodeCall(IERC7579Account.execute, (mode, abi.encode(calls)));
    }
}

contract SlicerRegistryHookTest is SlicerRegistryHookFixture {
    // ==================== Canonical Slicers ====================

    function testAllowsDynamicManagementCallToCanonicalSlicer() public {
        _assertAllowed(singleExecution(address(slicer), abi.encodePacked(ISlicer._addCurrencies.selector)));
        _assertAllowed(singleExecution(address(slicer), abi.encodePacked(ISlicer.release.selector)));
    }

    function testRejectsDynamicManagementCallToContractClaimingRegisteredId() public {
        _assertRefused(singleExecution(address(impostor), abi.encodePacked(ISlicer._addCurrencies.selector)));
    }

    function testRejectsReleaseToNonCanonicalTarget() public {
        _assertRefused(singleExecution(address(impostor), abi.encodePacked(ISlicer.release.selector)));
    }

    /// @dev Other calls are the permission's call rules to judge, whatever their target.
    function testAllowsUnrelatedCallForCallPolicyToValidate() public {
        _assertAllowed(singleExecution(address(impostor), abi.encodePacked(bytes4(keccak256("other()")))));
        // Calldata too short for a selector, and none at all.
        _assertAllowed(singleExecution(address(impostor), hex"aabbcc"));
        _assertAllowed(singleExecution(address(0xBEEF), ""));
    }

    // ==================== Malformed answers ====================

    function testRejectsTargetWithoutCode() public {
        _assertRefused(singleExecution(address(0xC0DE), abi.encodePacked(ISlicer.release.selector)));
    }

    function testRejectsTargetWhoseIdentityReadReverts() public {
        vm.mockCallRevert(address(slicer), abi.encodeCall(ISlicer.slicerId, ()), "");
        _assertRefused(singleExecution(address(slicer), abi.encodePacked(ISlicer.release.selector)));
    }

    function testRejectsIdentityThatIsNotOneWord() public {
        vm.mockCall(address(slicer), abi.encodeCall(ISlicer.slicerId, ()), abi.encode(uint256(7), uint256(0)));
        _assertRefused(singleExecution(address(slicer), abi.encodePacked(ISlicer.release.selector)));
        vm.mockCall(address(slicer), abi.encodeCall(ISlicer.slicerId, ()), hex"07");
        _assertRefused(singleExecution(address(slicer), abi.encodePacked(ISlicer.release.selector)));
    }

    function testRejectsRegistryAnswerThatIsNotOneWord() public {
        vm.mockCall(
            SLICE_CORE, abi.encodeCall(ISliceCore.slicers, (uint256(7))), abi.encode(address(slicer), uint256(0))
        );
        _assertRefused(singleExecution(address(slicer), abi.encodePacked(ISlicer._addCurrencies.selector)));
    }

    function testRejectsWhenRegistryReadReverts() public {
        vm.mockCallRevert(SLICE_CORE, abi.encodeCall(ISliceCore.slicers, (uint256(7))), "");
        _assertRefused(singleExecution(address(slicer), abi.encodePacked(ISlicer._addCurrencies.selector)));
    }

    /// @dev A 1 MiB answer costs the target itself about 2.2M gas; the hook copies at most one word of it, where
    ///      copying it whole would cost that again.
    function testRefusesAnOversizedIdentityWithoutCopyingIt() public {
        OversizedAnswer oversized = new OversizedAnswer(1 << 20);
        bytes memory execution = singleExecution(address(oversized), abi.encodePacked(ISlicer.release.selector));
        vm.prank(ACCOUNT);
        vm.expectRevert(SlicerRegistryHook.InvalidExecution.selector);
        uint256 before = gasleft();
        hook.preCheck(HOOK_ID, address(0), 0, execution);
        assertLt(before - gasleft(), 3_000_000);
    }

    /// @dev The registry is asked for the id the target reports, not for one the caller names.
    function testRejectsSlicerReportingAnotherId() public {
        MockSlicerIdentity unregistered = new MockSlicerIdentity(8);
        _assertRefused(singleExecution(address(unregistered), abi.encodePacked(ISlicer.release.selector)));
        vm.mockCall(SLICE_CORE, abi.encodeCall(ISliceCore.slicers, (uint256(8))), abi.encode(address(unregistered)));
        _assertAllowed(singleExecution(address(unregistered), abi.encodePacked(ISlicer.release.selector)));
    }

    // ==================== Refused calls ====================

    function testRejectsEveryRoleMutationEvenForCanonicalSlicer() public {
        bytes4[4] memory selectors = [
            ISlicer.grantRoles.selector,
            ISlicer.renounceRoles.selector,
            ISlicer.revokeRoles.selector,
            ISlicer.setRoles.selector
        ];

        for (uint256 i; i < selectors.length; i++) {
            _assertRefused(singleExecution(address(slicer), abi.encodePacked(selectors[i])));
        }
    }

    function testRejectsRoleMutationWrappedInSlicerMulticall() public {
        bytes[] memory calls = new bytes[](1);
        calls[0] = abi.encodePacked(ISlicer.grantRoles.selector);
        _assertRefused(singleExecution(address(slicer), abi.encodeCall(Multicall.multicall, (calls))));
    }

    function testRejectsRoleMutationWrappedInKernelSelfCall() public {
        bytes memory nestedExecution = singleExecution(address(slicer), abi.encodePacked(ISlicer.grantRoles.selector));
        _assertRefused(singleExecution(ACCOUNT, nestedExecution));
        _assertRefused(singleExecution(ACCOUNT, ""));
    }

    // ==================== Batches ====================

    function testBatchOfCanonicalAndUnrelatedCallsIsAllowed() public {
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution({target: address(slicer), value: 0, callData: abi.encodePacked(ISlicer.release.selector)});
        calls[1] = Execution({target: address(impostor), value: 0, callData: abi.encodePacked(bytes4(0xdeadbeef))});
        _assertAllowed(batchExecution(calls));
    }

    function testBatchRejectsOneNonCanonicalDynamicTarget() public {
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution({target: address(slicer), value: 0, callData: abi.encodePacked(ISlicer.release.selector)});
        calls[1] = Execution({
            target: address(impostor), value: 0, callData: abi.encodePacked(ISlicer._addCurrencies.selector)
        });
        _assertRefused(batchExecution(calls));
    }

    function testBatchRejectsOneSelfCallOrRoleMutation() public {
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution({target: address(slicer), value: 0, callData: abi.encodePacked(ISlicer.release.selector)});
        calls[1] = Execution({target: ACCOUNT, value: 0, callData: ""});
        _assertRefused(batchExecution(calls));
        calls[1] = Execution({target: address(slicer), value: 0, callData: abi.encodePacked(ISlicer.setRoles.selector)});
        _assertRefused(batchExecution(calls));
    }

    function testRejectsEmptyBatch() public {
        _assertRefused(batchExecution(new Execution[](0)));
    }

    // ==================== Execution data ====================

    function testRejectsDelegatecallMode() public {
        bytes32 mode =
            LibERC7579.encodeMode(LibERC7579.CALLTYPE_DELEGATECALL, LibERC7579.EXECTYPE_DEFAULT, bytes4(0), bytes22(0));
        _assertRefused(abi.encodeCall(IERC7579Account.execute, (mode, abi.encodePacked(address(slicer)))));
    }

    function testRejectsStaticcallMode() public {
        bytes32 mode =
            LibERC7579.encodeMode(LibERC7579.CALLTYPE_STATICCALL, LibERC7579.EXECTYPE_DEFAULT, bytes4(0), bytes22(0));
        _assertRefused(
            abi.encodeCall(
                IERC7579Account.execute, (mode, abi.encodePacked(address(slicer), uint256(0), bytes4(0xdeadbeef)))
            )
        );
    }

    function testRejectsMalformedExecutionOffset() public {
        _assertRefused(
            abi.encodePacked(IERC7579Account.execute.selector, bytes32(0), bytes32(type(uint256).max), bytes32(0))
        );
    }

    function testRejectsMalformedExecutionLength() public {
        _assertRefused(
            abi.encodePacked(IERC7579Account.execute.selector, bytes32(0), bytes32(uint256(64)), bytes32(uint256(1024)))
        );
    }

    function testRejectsEmptyExecutionData() public {
        _assertRefused(abi.encodeCall(IERC7579Account.execute, (bytes32(0), "")));
    }

    /// @dev Kernel passes `execute` without `executeUserOp`'s selector; anything else is no execution.
    function testRejectsDataThatIsNotExecute() public {
        bytes memory execution = singleExecution(address(slicer), abi.encodePacked(ISlicer._addCurrencies.selector));
        _assertRefused(abi.encodePacked(IAccountExecute.executeUserOp.selector, execution));
        bytes memory other = execution;
        other[0] = 0x00;
        _assertRefused(other);
        _assertRefused(abi.encodePacked(IERC7579Account.execute.selector, bytes32(0), bytes32(uint256(64))));
        _assertRefused("");
    }

    // ==================== Lifecycle ====================

    function testCreate2AddressIsPinned() public {
        DeploySlicerRegistryHookScript deployer = new DeploySlicerRegistryHookScript();
        assertEq(deployer.computeAddress(), PINNED_CREATE2_ADDRESS);
    }

    function testKernelV4Lifecycle() public {
        assertTrue(hook.isModuleType(11));
        assertFalse(hook.isModuleType(5));
        assertTrue(hook.isInitialized(ACCOUNT));
        assertTrue(hook.initialized(HOOK_ID, ACCOUNT));

        vm.prank(ACCOUNT);
        hook.onUninstall(abi.encodePacked(HOOK_ID));

        assertFalse(hook.isInitialized(ACCOUNT));
        assertFalse(hook.initialized(HOOK_ID, ACCOUNT));
    }

    /// @dev Each permission's hook is installed on its own: the account counts as initialized while any is.
    function testEachIdIsInstalledOnItsOwn() public {
        vm.startPrank(ACCOUNT);
        hook.onInstall(abi.encodePacked(OTHER_HOOK_ID));
        hook.onUninstall(abi.encodePacked(HOOK_ID));
        assertTrue(hook.isInitialized(ACCOUNT));
        assertTrue(hook.initialized(OTHER_HOOK_ID, ACCOUNT));
        assertFalse(hook.initialized(HOOK_ID, ACCOUNT));
        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.NotInitialized.selector, ACCOUNT));
        hook.preCheck(
            HOOK_ID, address(0), 0, singleExecution(address(slicer), abi.encodePacked(ISlicer.release.selector))
        );
        hook.onUninstall(abi.encodePacked(OTHER_HOOK_ID));
        vm.stopPrank();
        assertFalse(hook.isInitialized(ACCOUNT));
    }

    function testInstallRejectsMalformedConfiguration() public {
        bytes[6] memory malformed = [
            bytes(""),
            abi.encodePacked(bytes31(OTHER_HOOK_ID)),
            bytes.concat(OTHER_HOOK_ID, hex"00"),
            abi.encode(OTHER_HOOK_ID, 1),
            // The list's offset must be 32, and its length must match the words after it.
            bytes.concat(OTHER_HOOK_ID, abi.encode(uint256(64), uint256(1), uint256(7))),
            bytes.concat(OTHER_HOOK_ID, abi.encode(uint256(32), uint256(2), uint256(7)))
        ];
        for (uint256 i; i < malformed.length; i++) {
            vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
            vm.prank(ACCOUNT);
            hook.onInstall(malformed[i]);
        }
        assertFalse(hook.initialized(OTHER_HOOK_ID, ACCOUNT));
    }

    function testUninstallRejectsMalformedConfiguration() public {
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        vm.prank(ACCOUNT);
        hook.onUninstall(bytes.concat(HOOK_ID, hex"00"));
        vm.expectRevert(SlicerRegistryHook.InvalidConfiguration.selector);
        vm.prank(ACCOUNT);
        hook.onUninstall("");
        assertTrue(hook.initialized(HOOK_ID, ACCOUNT));
    }

    function testInstallingTwiceIsRefused() public {
        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.AlreadyInitialized.selector, ACCOUNT));
        vm.prank(ACCOUNT);
        hook.onInstall(abi.encodePacked(HOOK_ID));
    }

    function testUninstallingWhatIsNotInstalledIsRefused() public {
        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.NotInitialized.selector, address(0xA11CE)));
        vm.prank(address(0xA11CE));
        hook.onUninstall(abi.encodePacked(HOOK_ID));
    }

    function testUninstalledHookFailsClosed() public {
        vm.prank(ACCOUNT);
        hook.onUninstall(abi.encodePacked(HOOK_ID));

        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.NotInitialized.selector, ACCOUNT));
        vm.prank(ACCOUNT);
        hook.preCheck(
            HOOK_ID, address(0), 0, singleExecution(address(slicer), abi.encodePacked(ISlicer.release.selector))
        );
    }

    /// @dev Installs are per account: another account's checks under the same id fail closed.
    function testAnotherAccountsChecksFailClosed() public {
        vm.expectRevert(abi.encodeWithSelector(SlicerRegistryHook.NotInitialized.selector, address(0xA11CE)));
        vm.prank(address(0xA11CE));
        hook.preCheck(
            HOOK_ID, address(0), 0, singleExecution(address(slicer), abi.encodePacked(ISlicer.release.selector))
        );
    }

    function testPostCheckChecksNothing() public {
        vm.prank(ACCOUNT);
        hook.postCheck(HOOK_ID, "");
        vm.prank(address(0xA11CE));
        hook.postCheck(OTHER_HOOK_ID, hex"aa");
    }
}
