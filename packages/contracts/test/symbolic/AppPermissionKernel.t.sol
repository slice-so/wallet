// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {ValidationData, _parseValidationData} from "account-abstraction/core/Helpers.sol";
import {ERC20} from "solady/tokens/ERC20.sol";
import {IAccountExecute} from "src/interfaces/IAccountExecute.sol";
import {KernelInstall} from "src/factories/Erc6492BootstrapFactory.sol";
import {ScopedCallPolicy} from "src/policies/ScopedCallPolicy.sol";
import {SpendingLimitHook} from "src/hooks/SpendingLimitHook.sol";
import {GrantToken, SponsorPaymaster} from "../AppGrant/AppGrantFixture.sol";
import {SdkPermissionFixture} from "../AppGrant/SdkPermissionFixture.sol";
import {ENTRY_POINT_V09} from "../utils/EntryPointV09.sol";
import {IKernelV4Account} from "../utils/KernelV4Harness.sol";
import {TestPermit2} from "../utils/TestPermit2.sol";
import {IRecoveryKernel} from "./RecoveryKernelFixture.sol";

interface AppKernel {
    function setRoot(KernelInstall[] calldata packages, bool replace, bytes calldata data) external payable;
    function upgradeToAndCall(address implementation, bytes calldata data) external payable;
    error UnauthorizedCallData();
}

interface AppStorage {
    function createBytes32(string calldata name) external returns (bytes32);
    function snapshotStorage(address target) external returns (bytes32);
}

/// EntryPoint's two execution paths. Failed validation rolls back. A failed execution leaves
/// validation's gas charge in place, as in handleOps. Skip sequencing, prefunding and fee settlement.
contract AppEntryPoint {
    bytes32 public transient getCurrentUserOpHash;
    error Refused();
    error OutsideWindow();

    function submit(PackedUserOperation calldata op, bytes32 hash) external returns (bool, bytes memory) {
        ValidationData memory data = _parseValidationData(IKernelV4Account(op.sender).validateUserOp(op, hash, 0));
        if (data.aggregator != address(0)) revert Refused();
        if (block.timestamp <= data.validAfter || block.timestamp > data.validUntil) revert OutsideWindow();
        getCurrentUserOpHash = hash;
        bytes memory payload = op.callData;
        if (bytes4(payload) == IAccountExecute.executeUserOp.selector) {
            payload = abi.encodeCall(IAccountExecute.executeUserOp, (op, hash));
        }
        (bool executed, bytes memory result) = op.sender.call(payload);
        getCurrentUserOpHash = 0;
        return (executed, result);
    }
}

/// App permissions on the released Kernel, installed from the SDK's exact bytes. Kernel v4 selects the
/// permission by nonce. Every negative probe carries the approvals of its own operation except where
/// check_cosigning varies them. ScopedCallPolicySymbolic covers the decoder and malformed modes.
/// CosignedSessionSignerSymbolic covers signature fields. Each `check_` has a `reach_` counterpart that
/// runs it and then fails: Halmos must report a counterexample for each (`--function reach_`).
/// @custom:halmos --storage-layout generic --loop 8 --ffi --solver-threads 1
contract AppPermissionKernelSymbolic is SdkPermissionFixture {
    AppStorage private constant SVM = AppStorage(address(uint160(uint256(keccak256("svm cheat code")))));
    bytes32 private constant PROPOSAL = keccak256(
        "Proposal(address account,bytes32 id,bytes callData,uint256 nonce,uint48 validUntil,uint128 maxAccountFee)"
    );
    bytes32 private constant CO_SIGN = keccak256("CoSign(bytes32 userOperationHash,uint48 validUntil)");
    /// vm.addr(BOB): a key other than the co-signer the SDK installs, vm.addr(ALICE).
    address private constant OTHER_SIGNER = 0x0376AAc07Ad725E01357B1725B5ceC61aE10473c;
    /// After the first unit, the account still holds every uint64 amount, so only the limits refuse a transfer.
    uint256 private constant FUNDS = 1 << 64;
    /// Gas each limited operation asks for in all. Halmos 0.3.3 decides GasPolicy's checked cost multiplication
    /// by a power of two as a shift, and times out on 4,100,000.
    uint256 private constant GAS_UNITS = 1 << 22;

    function _start() private {
        _prepare();
        if (address(kernelFactory) == address(0)) vm.etch(ENTRY_POINT_V09, type(AppEntryPoint).runtimeCode);
        vm.etch(TOKEN, address(new GrantToken()).code);
        vm.etch(PERMIT2, type(TestPermit2).runtimeCode);
        vm.etch(SPONSOR, type(SponsorPaymaster).runtimeCode);
        vm.deal(account, FUNDS);
        vm.deal(RECIPIENT, 0);
        (bool ok, bytes memory out) = TOKEN.call(abi.encodeCall(GrantToken.mint, (account, FUNDS)));
        assert(ok && out.length == 0);
    }

    function _checkout(bytes4 id, bytes memory data, bool session, bool coSigner)
        private
        returns (PackedUserOperation memory op)
    {
        op = _op(account, _permissionNonce(id, 0, false), "", data);
        bytes32 domain = keccak256(
            abi.encode(
                DOMAIN_TYPEHASH,
                keccak256("CosignedSessionSigner"),
                keccak256("0.0.1"),
                block.chainid,
                address(cosigned)
            )
        );
        bytes32 proposal = _typedDataHash(
            domain,
            keccak256(abi.encode(PROPOSAL, account, bytes32(id), keccak256(data), op.nonce, validUntil, uint128(0)))
        );
        bytes memory key = _key(Grant.Checkout);
        bytes32 proof = keccak256(abi.encodePacked(key, proposal));
        bytes memory head = abi.encodePacked(uint16(20 + key.length), verifier, key, session ? proof : ~proof);
        bytes32 digest = _typedDataHash(domain, keccak256(abi.encode(CO_SIGN, _hash(op), validUntil)));
        op.signature = _permissionSignature(2, bytes.concat(head, _coSignature(coSigner, digest)));
    }

    function _coSignature(bool coSigner, bytes32 digest) private returns (bytes memory) {
        uint256 key = coSigner ? ALICE : BOB;
        (uint8 v, bytes32 r, bytes32 s) = (27, keccak256(abi.encode(key, digest)), bytes32(uint256(1)));
        if (address(kernelFactory) != address(0)) {
            (v, r, s) = vm.sign(key, digest);
        } else {
            // Halmos leaves ECRECOVER uninterpreted, and vm.sign shares one signature across paths while
            // stating its recovery on the first path only. As RecoveryKernel's proofs do, derive each key's
            // low-s approval from the key and digest, and state on every path that it recovers to that key.
            vm.assume(ecrecover(digest, v, r, s) == (coSigner ? CO_SIGNER : OTHER_SIGNER));
        }
        return abi.encodePacked(r, s, v, validUntil, uint128(0));
    }

    // The grants with a spending limit run their hook through executeUserOp.
    function _operation(Grant grant, bytes4 id, bytes memory data, uint64 sequence, uint120 fee)
        private
        returns (PackedUserOperation memory)
    {
        return _signedOp(grant, id, grant == Grant.Checkout ? data : _execute(data), sequence, fee);
    }

    function _signedOp(Grant grant, bytes4 id, bytes memory callData, uint64 sequence, uint120 fee)
        private
        returns (PackedUserOperation memory op)
    {
        if (grant == Grant.Checkout) return _checkout(id, callData, true, true);
        uint256 nonce = _permissionNonce(id, sequence, false);
        if (grant != Grant.Permit2) nonce |= (block.timestamp / 7 days) << 160;
        op = _withFees(_op(account, nonce, "", callData), 0, fee);
        op.preVerificationGas = GAS_UNITS - 4_000_000; // After 4,000,000 of verification and call gas.
        if (grant == Grant.Permit2) {
            op.paymasterAndData = abi.encodePacked(SPONSOR, uint128(100_000), uint128(100_000));
        }
        bytes memory key = _key(grant);
        bytes32 config = keccak256(_singleOwner(_keyId(verifier, key), 0));
        bytes32 digest = _finalDigest(address(signer), true, _hash(op), op.nonce, config);
        bytes memory approval = _keyApproval(verifier, key, abi.encodePacked(keccak256(abi.encodePacked(key, digest))));
        op.signature = _permissionSignature(grant == Grant.Permit2 ? 5 : 4, approval);
    }

    function _submitApp(PackedUserOperation memory op, bytes4 validationError, bytes4 executionError) private {
        bytes32 state = SVM.snapshotStorage(account);
        bytes32 owners = SVM.snapshotStorage(address(validator));
        // Halmos's generic storage decoder recurses into keccak256("") in a symbolic
        // UserOp hash used as a transient key. Name the very same hash with a fresh word.
        bytes32 hash = SVM.createBytes32("opHash");
        vm.assume(hash == _hash(op));
        (bool ok, bytes memory result) = ENTRY_POINT_V09.call(abi.encodeCall(AppEntryPoint.submit, (op, hash)));
        if (validationError != 0) {
            assert(!ok && result.length == 4 && bytes4(result) == validationError);
        } else {
            bytes memory expected =
                executionError == 0 ? abi.encode(true, bytes("")) : abi.encode(false, abi.encodePacked(executionError));
            assert(ok && result.length == expected.length && keccak256(result) == keccak256(expected));
        }
        // Includes Kernel's installed modules, root ID and ERC-1967 implementation slot.
        assert(SVM.snapshotStorage(account) == state && SVM.snapshotStorage(address(validator)) == owners);
    }

    function _allowed(Grant grant, uint256 amount) private view returns (Execution memory) {
        if (grant == Grant.Checkout) return Execution(TOKEN, 0, abi.encodeCall(ERC20.approve, (PRODUCTS, amount)));
        if (grant == Grant.Native) return Execution(RECIPIENT, amount, "");
        if (grant == Grant.Transfer) return Execution(TOKEN, 0, abi.encodeCall(ERC20.transfer, (RECIPIENT, amount)));
        return Execution(PERMIT2, 0, abi.encodeCall(TestPermit2.approve, (TOKEN, SPENDER, uint160(amount), validUntil)));
    }

    function _call(Grant grant, uint256 amount) private view returns (bytes memory) {
        Execution memory item = _allowed(grant, amount);
        return _single(item.target, item.value, item.callData);
    }

    function _management(uint8 action, bytes4 id, address replacement) private view returns (bytes memory) {
        KernelInstall[] memory p = new KernelInstall[](1);
        if (action == 0) {
            p[0] = _policyInstall(NEXT, address(denySignaturePolicy), "");
            return abi.encodeCall(IKernelV4Account.installModule, (p));
        }
        if (action == 1) {
            return abi.encodeCall(
                IRecoveryKernel.uninstallModule,
                (5, address(timestampPolicy), abi.encode(abi.encode(id), abi.encodePacked(id)))
            );
        }
        if (action == 2) {
            p[0] = _rootInstall(replacement, _singleOwner(ORIGINAL, 0));
            return abi.encodeCall(AppKernel.setRoot, (p, true, ""));
        }
        return abi.encodeCall(AppKernel.upgradeToAndCall, (replacement, ""));
    }

    // Keep the JSON path and the key bytes concrete on each symbolic path.
    function _grantAt(uint8 permission) private pure returns (Grant) {
        if (permission == 0) return Grant.Checkout;
        if (permission == 1) return Grant.Transfer;
        if (permission == 2) return Grant.Native;
        return Grant.Permit2;
    }

    // One of four SDK installs. Each shape is refused, and the permission's allowed call still runs.
    function check_integrity(uint8 permission, uint8 action, bytes4 selector, address target, uint256 amount) public {
        vm.assume(permission < 4 && action < 16); // Four fixtures and sixteen execution shapes below.
        _start();
        Grant grant = _grantAt(permission);
        bytes4 id = _installGrant(grant);
        if (action < 9) {
            (bytes memory data, bytes4 reason) = _throughExecute(grant, id, action, selector, target);
            _submitApp(_operation(grant, id, data, 0, 0), reason, 0);
        } else {
            bytes4 reason = AppKernel.UnauthorizedCallData.selector;
            _submitApp(_direct(grant, id, action - 9, selector, target, amount), reason, 0);
        }
        _submitApp(_operation(grant, id, _call(grant, 1), 0, 0), 0, 0);
        assert(_received(grant) == 1);
    }

    // Through execute: the wildcard approval at self, every selector at self alone or after an allowed call,
    // both delegate modes, account configuration and validator rotation.
    function _throughExecute(Grant grant, bytes4 id, uint8 action, bytes4 selector, address target)
        private
        view
        returns (bytes memory data, bytes4 reason)
    {
        reason = ScopedCallPolicy.AccountTargetNotAllowed.selector;
        if (action < 2) {
            bytes memory inner = abi.encodeWithSelector(selector, PRODUCTS, uint256(1));
            if (action == 0) return (_single(account, 0, inner), reason);
            Execution[] memory items = new Execution[](2);
            items[0] = _allowed(grant, 1);
            items[1] = Execution(account, 0, inner);
            return (abi.encodeWithSelector(EXECUTE_SELECTOR, BATCH_MODE, abi.encode(items)), reason);
        }
        if (action < 4) {
            bytes32 mode = action == 2 ? bytes32(hex"ff00") : bytes32(hex"ff01");
            data = abi.encodeWithSelector(EXECUTE_SELECTOR, mode, abi.encodePacked(target, selector));
            return (data, ScopedCallPolicy.DelegateCallNotAllowed.selector);
        }
        if (action < 8) return (_single(account, 0, _management(action - 4, id, target)), reason);
        return (_rotation(_singleOwner(target, 0)), ScopedCallPolicy.InvalidCallData.selector);
    }

    // Kernel takes a permission's operation only as execute, and only after executeUserOp when the permission
    // has a hook. Account configuration, then any other selector alone or after executeUserOp, then a limited
    // grant's allowed call with any amount but without executeUserOp, which runs its hook.
    function _direct(Grant grant, bytes4 id, uint8 shape, bytes4 selector, address target, uint256 amount)
        private
        returns (PackedUserOperation memory)
    {
        if (shape < 4) return _signedOp(grant, id, _management(shape, id, target), 0, 0);
        if (shape == 6) {
            vm.assume(grant != Grant.Checkout); // The checkout permission has no hook.
            return _signedOp(grant, id, _call(grant, amount), 0, 0);
        }
        vm.assume(selector != EXECUTE_SELECTOR && selector != IAccountExecute.executeUserOp.selector);
        bytes memory data = abi.encodeWithSelector(selector, PRODUCTS, uint256(1));
        return _signedOp(grant, id, shape == 4 ? data : _execute(data), 0, 0);
    }

    function check_cosigning(bool session, bool coSigner, uint256 amount) public {
        _start();
        bytes4 id = _installGrant(Grant.Checkout);
        PackedUserOperation memory op = _checkout(id, _call(Grant.Checkout, amount), session, coSigner);
        bool both = session && coSigner;
        _submitApp(op, both ? bytes4(0) : AppEntryPoint.Refused.selector, 0);
        assert(_received(Grant.Checkout) == (both ? amount : 0));
    }

    function _received(Grant grant) private view returns (uint256) {
        if (grant == Grant.Native) return RECIPIENT.balance;
        if (grant == Grant.Transfer) return token.balanceOf(RECIPIENT);
        if (grant == Grant.Checkout) return token.allowance(account, PRODUCTS);
        (uint160 amount,,) = TestPermit2(PERMIT2).allowance(account, TOKEN, SPENDER);
        return amount;
    }

    // Consume one unit first. A Permit2 grant replaces the allowance but charges both amounts.
    // The other grants charge 2^22 gas at the signed maximum price even on execution failure.
    function check_limits(uint8 permission, uint64 amount, uint120 maxFee) public {
        vm.assume(permission > 0 && permission < 4); // The three SDK grants with spending limits.
        _start();
        Grant grant = _grantAt(permission);
        bytes4 id = _installGrant(grant);
        bool sponsored = grant == Grant.Permit2;
        uint120 firstFee = sponsored ? 0 : 10_000_000;
        _submitApp(_operation(grant, id, _call(grant, 1), 0, firstFee), 0, 0);
        assert(_received(grant) == 1);
        vm.warp(validAfter + INTERVAL + 1);
        _second(grant, id, amount, sponsored ? 0 : maxFee, firstFee);
    }

    function _second(Grant grant, bytes4 id, uint64 amount, uint120 price, uint120 firstFee) private {
        PackedUserOperation memory op = _operation(grant, id, _call(grant, amount), 1, price);
        bool sponsored = grant == Grant.Permit2;
        uint256 cap = sponsored ? 200 : grant == Grant.Native ? NATIVE_LIMIT : LIMIT;
        uint256 cost = GAS_UNITS * (uint256(firstFee) + price);
        bool funded = cost <= WEEKLY_FEES;
        bool within = amount <= cap - 1;
        _submitApp(
            op,
            funded ? bytes4(0) : AppEntryPoint.Refused.selector,
            funded && !within ? SpendingLimitHook.ExceedsAllowance.selector : bytes4(0)
        );
        uint256 total = funded && within ? uint256(amount) + 1 : 1;
        assert(_received(grant) == (sponsored && funded && within ? amount : total));
        assert(_spent(account, id) == total && total <= cap);
        if (!sponsored) {
            (,,,, uint48 window, uint128 charged) = gasPolicy.gasPolicyConfig(id, account);
            assert(window == block.timestamp / 7 days && charged == (funded ? cost : GAS_UNITS * firstFee));
            assert(charged <= WEEKLY_FEES);
        }
    }

    // Every permission and shape: each reports its own counterexample.
    function reach_integrity(uint8 permission, uint8 action, bytes4 selector, address target, uint256 amount) public {
        check_integrity(permission, action, selector, target, amount);
        assert(false);
    }

    // All four approval sets: each reports its own counterexample.
    function reach_cosigning(bool session, bool coSigner, uint256 amount) public {
        vm.assume(amount > 0); // Observe the allowance change.
        check_cosigning(session, coSigner, amount);
        assert(false);
    }

    function reach_limits(uint8 permission, uint64 amount, uint120 maxFee) public {
        // A second operation at the transfer limit and the largest fee the weekly gas budget allows.
        vm.assume(amount == 99 && maxFee == 87_751_617);
        check_limits(permission, amount, maxFee);
        assert(false);
    }

    /// The same four operations through the canonical v0.9 EntryPoint with a real ECDSA co-signature.
    function testSdkOperationsAtEntryPoint() public {
        _start();
        ENTRY_POINT.depositTo{value: 1 ether}(SPONSOR);
        for (uint256 i; i < 4; ++i) {
            Grant grant = Grant(i);
            bytes4 id = _installGrant(grant);
            _submit(_operation(grant, id, _call(grant, 1), 0, 0));
            assertEq(_received(grant), 1);
        }
    }
}
