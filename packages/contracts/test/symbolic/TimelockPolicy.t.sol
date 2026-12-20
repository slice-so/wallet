// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IModule} from "src/kernel-7579-plugins/src/interfaces/IERC7579Modules.sol";
import {IERC7579Account} from "src/interfaces/IERC7579Account.sol";
import {Vm} from "forge-std/Vm.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {TimelockPolicy} from "src/policies/TimelockPolicy.sol";

abstract contract TimelockPolicyFixture {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant ACCOUNT = address(0xacc);
    address constant GUARDIAN = address(0xbab);
    bytes32 constant ID = bytes32(bytes4(0xa1100001));
    uint256 constant NONCE = (uint256(0x0002a1100001) << 208) | 1;
    TimelockPolicy policy;
    bytes32 public getCurrentUserOpHash;

    function setUp() public {
        policy = new TimelockPolicy();
    }

    function slot(bytes32 root) internal pure returns (bytes32) {
        return keccak256(abi.encode(ACCOUNT, keccak256(abi.encode(ID, root))));
    }

    function read(bytes memory input, bytes memory expected) internal view {
        (bool ok, bytes memory out) = address(policy).staticcall(input);
        assert(ok && out.length == expected.length && keccak256(out) == keccak256(expected));
    }

    function callAs(address caller, bytes memory input, bytes memory errorData) internal {
        vm.prank(caller);
        (bool ok, bytes memory out) = address(policy).call(input);
        assert(ok == (errorData.length == 0));
        assert(out.length == errorData.length && keccak256(out) == keccak256(errorData));
    }

    function install(bytes memory data) internal {
        callAs(ACCOUNT, abi.encodeCall(policy.onInstall, (bytes.concat(ID, data))), "");
    }

    function remove() internal {
        callAs(ACCOUNT, abi.encodeCall(policy.onUninstall, (abi.encode(ID))), "");
    }

    function config(uint48 delay, uint48 duration, address guardian, address point, uint256 epoch) internal view {
        read(abi.encodeCall(policy.timelockConfig, (ID, ACCOUNT)), abi.encode(delay, duration, guardian, delay != 0));
        read(abi.encodeCall(policy.configuredEntryPoint, (ID, ACCOUNT)), abi.encode(point));
        read(abi.encodeCall(policy.currentEpoch, (ID, ACCOUNT)), abi.encode(epoch));
    }

    function operationHash(PackedUserOperation calldata op) external view returns (bytes32) {
        bytes32 domain = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256("ERC4337"),
                keccak256("1"),
                block.chainid,
                address(this)
            )
        );
        // These operations have no appended paymaster signature.
        bytes32 structHash = keccak256(
            abi.encode(
                keccak256(
                    "PackedUserOperation(address sender,uint256 nonce,bytes initCode,bytes callData,bytes32 accountGasLimits,uint256 preVerificationGas,bytes32 gasFees,bytes paymasterAndData)"
                ),
                op.sender,
                op.nonce,
                keccak256(op.initCode),
                keccak256(op.callData),
                op.accountGasLimits,
                op.preVerificationGas,
                op.gasFees,
                keccak256(op.paymasterAndData)
            )
        );
        return keccak256(abi.encodePacked(hex"1901", domain, structHash));
    }

    function creation(bytes memory data, uint256 nonce) internal view returns (bytes memory) {
        bytes memory inner = abi.encodeCall(policy.createProposal, (ID, data, nonce));
        return
            abi.encodeCall(IERC7579Account.execute, (bytes32(0), abi.encodePacked(address(policy), uint256(0), inner)));
    }

    function validate(bytes memory data, uint256 nonce, uint128 fee, address sponsor) internal returns (uint256) {
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.callData = data;
        op.nonce = nonce;
        op.gasFees = bytes32(uint256(fee));
        if (sponsor != address(0)) op.paymasterAndData = abi.encodePacked(sponsor, uint128(50000), uint128(30000));
        return validateOperation(ID, op);
    }

    function validateOperation(bytes32 id, PackedUserOperation memory op) internal returns (uint256) {
        (bool hashed, bytes memory digest) = address(this).staticcall(abi.encodeCall(this.operationHash, (op)));
        assert(hashed && digest.length == 32);
        getCurrentUserOpHash = bytes32(digest);
        vm.prank(op.sender);
        (bool ok, bytes memory result) = address(policy).call(abi.encodeCall(policy.checkUserOpPolicy, (id, op)));
        assert(ok && result.length == 32);
        return uint256(bytes32(result));
    }

    function authorization(bytes memory input, bool live) internal view {
        read(
            abi.encodeCall(policy.isProposalCreationAuthorized, (ACCOUNT, input)),
            abi.encode(live ? policy.isProposalCreationAuthorized.selector : bytes4(0))
        );
    }

    function commitProposal(bytes memory data, uint256 nonce) internal returns (bytes memory input) {
        assert(validate(creation(data, nonce), nonce - 1, 0, address(0)) == 0);
        input = abi.encodeCall(policy.createProposal, (ID, data, nonce));
        authorization(input, true);
    }

    function create(bytes memory data, uint256 nonce) internal {
        bytes memory input = commitProposal(data, nonce);
        callAs(ACCOUNT, input, "");
        authorization(input, false);
    }

    function propose(bytes memory data, uint48 delay, uint48 duration, address guardian) internal {
        install(abi.encode(delay, duration, guardian, address(this)));
        create(data, NONCE);
    }

    function proposal(
        bytes memory data,
        uint256 nonce,
        TimelockPolicy.ProposalStatus status,
        uint256 afterTime,
        uint256 until,
        uint256 epoch
    ) internal view {
        bytes32 key = keccak256(abi.encode(ACCOUNT, keccak256(data), nonce));
        read(abi.encodeCall(policy.proposals, (key, ID, ACCOUNT)), abi.encode(status, afterTime, until, epoch));
    }

    function missing(bytes memory input) internal {
        authorization(input, false);
        callAs(ACCOUNT, input, abi.encodeWithSelector(TimelockPolicy.MissingProposalCommitment.selector));
    }
}

/// @custom:halmos --storage-layout generic
contract TimelockPolicySymbolic is TimelockPolicyFixture {
    // Both encodings enforce valid parameters and pack the configuration and optional addresses separately.
    function check_config(uint48 delay, uint48 duration, address guardian, address point, bool legacy) public {
        address standard = 0x433709009B8330FDa32311DF1C2AFA402eD8D009;
        read(abi.encodeWithSignature("DEFAULT_ENTRYPOINT_V09()"), abi.encode(standard));
        if (legacy) point = standard;
        bytes memory data =
            legacy ? abi.encode(delay, duration, guardian) : abi.encode(delay, duration, guardian, point);
        bytes memory input = abi.encodeCall(policy.onInstall, (bytes.concat(ID, data)));
        bytes4 reason;
        if (delay == 0) reason = TimelockPolicy.InvalidDelay.selector;
        else if (duration == 0) reason = TimelockPolicy.InvalidExpirationPeriod.selector;
        else if (point == address(0)) reason = TimelockPolicy.InvalidEntryPoint.selector;
        else if (uint256(delay) + duration >= 1 << 48) reason = TimelockPolicy.ParametersTooLarge.selector;
        if (reason != 0) {
            callAs(ACCOUNT, input, abi.encodeWithSelector(reason));
            return;
        }
        install(data);
        config(delay, duration, guardian, point, 1);
        assert(uint256(vm.load(address(policy), slot(0))) == (uint256(1) << 96 | uint256(duration) << 48 | delay));
        assert(uint256(vm.load(address(policy), slot(bytes32(uint256(1))))) == uint160(guardian));
        assert(uint256(vm.load(address(policy), slot(bytes32(uint256(2))))) == (point == standard ? 0 : uint160(point)));
        callAs(ACCOUNT, input, abi.encodeWithSelector(IModule.AlreadyInitialized.selector, ACCOUNT));
        remove();
        config(0, 0, address(0), address(0), 1);
        install(abi.encode(1, 1, address(0)));
        config(1, 1, address(0), standard, 2);
    }

    function check_commitment(bytes32 payload) public {
        vm.warp(100);
        bytes memory data = abi.encode(payload);
        install(abi.encode(10, 20, GUARDIAN, address(this)));
        bytes memory input = commitProposal(data, NONCE);
        bytes32 saved = getCurrentUserOpHash;
        getCurrentUserOpHash = saved ^ bytes32(uint256(1));
        missing(input);
        getCurrentUserOpHash = saved;
        missing(abi.encodeCall(policy.createProposal, (ID, data, NONCE + 1)));
        missing(abi.encodeCall(policy.createProposal, (ID, abi.encode(~payload), NONCE)));
        authorization(input, true);
        callAs(ACCOUNT, input, "");
        missing(input);
        proposal(data, NONCE, TimelockPolicy.ProposalStatus.Pending, 110, 130, 1);
    }

    function check_commitmentEpoch() public {
        install(abi.encode(10, 20, GUARDIAN, address(this)));
        bytes memory input = commitProposal(hex"1234", NONCE);
        remove();
        install(abi.encode(10, 20, GUARDIAN, address(this)));
        missing(input);
    }

    // EntryPoint v0.9 treats the bounds as block numbers only when both have bit 47 set.
    // The policy packs both values unchanged up to the uint48 limit.
    function check_boundaries(bool maximum, uint8 offset) public {
        vm.assume(offset <= 4); // Cover the end and start on either side of the flag or limit.
        uint256 boundary = maximum ? type(uint48).max : uint256(1) << 47;
        uint256 start = boundary - 4 + offset;
        uint256 afterTime = start + 1;
        uint256 until = afterTime + 2;
        vm.warp(start);
        bytes memory data = hex"1234";
        install(abi.encode(1, 2, GUARDIAN, address(this)));
        bytes memory input = commitProposal(data, NONCE);
        if (until > type(uint48).max) {
            callAs(ACCOUNT, input, abi.encodeWithSelector(TimelockPolicy.ParametersTooLarge.selector));
            proposal(data, NONCE, TimelockPolicy.ProposalStatus.None, 0, 0, 0);
            return;
        }
        callAs(ACCOUNT, input, "");
        proposal(data, NONCE, TimelockPolicy.ProposalStatus.Pending, afterTime, until, 1);
        assert(validate(data, NONCE, 0, address(0)) == (afterTime << 208 | until << 160));
        proposal(data, NONCE, TimelockPolicy.ProposalStatus.Executed, afterTime, until, 1);
    }

    // The full delay starts at creation and the exact operation gets only its stored execution window.
    function check_window(
        uint32 start,
        uint32 delay,
        uint32 duration,
        bytes32 payload,
        bytes32 attempted,
        uint64 sequence
    ) public {
        vm.assume(start > 0 && delay > 0 && duration > 0); // Positive timestamp and valid installation.
        vm.warp(start);
        bytes memory data = abi.encode(payload);
        propose(data, delay, duration, GUARDIAN);
        uint256 afterTime = uint256(start) + delay;
        uint256 until = afterTime + duration;
        bytes32 key = keccak256(abi.encode(ACCOUNT, keccak256(data), NONCE));
        bytes32 position = slot(keccak256(abi.encode(key, uint256(3))));
        uint256 packed = uint256(1) << 104 | until << 56 | afterTime << 8 | uint8(TimelockPolicy.ProposalStatus.Pending);
        assert(uint256(vm.load(address(policy), position)) == packed);
        proposal(data, NONCE, TimelockPolicy.ProposalStatus.Pending, afterTime, until, 1);
        uint256 result = validate(abi.encode(attempted), NONCE - 1 + sequence, 0, address(0));
        bool matches = attempted == payload && sequence == 1;
        assert(result == (matches ? afterTime << 208 | until << 160 : 1));
        proposal(
            data,
            NONCE,
            matches ? TimelockPolicy.ProposalStatus.Executed : TimelockPolicy.ProposalStatus.Pending,
            afterTime,
            until,
            1
        );
    }

    // Both stages require sponsorship or a zero maximum fee.
    function check_funding(bool creating, uint128 fee, address sponsor) public {
        vm.warp(100);
        bytes memory data = hex"12345678";
        if (creating) {
            install(abi.encode(10, 20, GUARDIAN, address(this)));
            data = creation(data, NONCE);
        } else {
            propose(data, 10, 20, GUARDIAN);
            vm.warp(111);
        }
        uint256 result = validate(data, creating ? NONCE - 1 : NONCE, fee, sponsor);
        uint256 success = creating ? 0 : (uint256(110) << 208 | uint256(130) << 160);
        bool accepted = fee == 0 || sponsor != address(0);
        assert(result == (accepted ? success : 1));
        if (!creating) {
            proposal(
                data,
                NONCE,
                accepted ? TimelockPolicy.ProposalStatus.Executed : TimelockPolicy.ProposalStatus.Pending,
                110,
                130,
                1
            );
        }
    }

    function cancel(address caller, bytes memory data, uint256 nonce, bytes4 reason) internal {
        bytes memory expected;
        if (reason != 0) expected = abi.encodeWithSelector(reason);
        callAs(caller, abi.encodeCall(policy.cancelProposal, (ID, ACCOUNT, data, nonce)), expected);
    }

    function check_lifecycle() public {
        vm.warp(100);
        address next = address(0xcab);
        bytes memory data = hex"12345678";
        propose(data, 10, 20, GUARDIAN);
        config(10, 20, GUARDIAN, address(this), 1);
        create(data, NONCE + 2);
        cancel(next, data, NONCE, TimelockPolicy.OnlyAccount.selector);
        cancel(GUARDIAN, data, NONCE, 0);
        proposal(data, NONCE, TimelockPolicy.ProposalStatus.Cancelled, 110, 130, 1);
        proposal(data, NONCE + 2, TimelockPolicy.ProposalStatus.Pending, 110, 130, 1);
        remove();
        config(0, 0, address(0), address(0), 1);
        cancel(GUARDIAN, data, NONCE + 2, TimelockPolicy.OnlyAccount.selector);
        callAs(
            ACCOUNT,
            abi.encodeCall(policy.cancelProposal, (ID, ACCOUNT, data, NONCE + 2)),
            abi.encodeWithSelector(IModule.NotInitialized.selector, ACCOUNT)
        );
        vm.warp(111);
        install(abi.encode(10, 20, next, address(this)));
        config(10, 20, next, address(this), 2);
        assert(validate(data, NONCE + 2, 0, address(0)) == 1);
        proposal(data, NONCE + 2, TimelockPolicy.ProposalStatus.Pending, 110, 130, 1);
        cancel(GUARDIAN, data, NONCE + 2, TimelockPolicy.OnlyAccount.selector);
        cancel(next, data, NONCE + 2, 0);
        create(data, NONCE + 4);
        create(data, NONCE + 6);
        cancel(GUARDIAN, data, NONCE + 4, TimelockPolicy.OnlyAccount.selector);
        cancel(next, data, NONCE + 4, 0);
        proposal(data, NONCE + 6, TimelockPolicy.ProposalStatus.Pending, 121, 141, 2);
        vm.warp(122);
        assert(validate(data, NONCE + 6, 0, address(0)) == (uint256(121) << 208 | uint256(141) << 160));
        cancel(ACCOUNT, data, NONCE + 6, TimelockPolicy.ProposalNotPending.selector);
        proposal(data, NONCE, TimelockPolicy.ProposalStatus.Cancelled, 110, 130, 1);
        proposal(data, NONCE + 2, TimelockPolicy.ProposalStatus.Cancelled, 110, 130, 1);
        proposal(data, NONCE + 4, TimelockPolicy.ProposalStatus.Cancelled, 121, 141, 2);
        proposal(data, NONCE + 6, TimelockPolicy.ProposalStatus.Executed, 121, 141, 2);
    }

    // Only the account and its enabled guardian may cancel, and cancellation is final.
    function check_cancel(address guardian, address caller, uint32 elapsed) public {
        vm.warp(100);
        bytes memory data = hex"12345678";
        propose(data, 10, 20, guardian);
        vm.warp(100 + uint256(elapsed));
        bool allowed = caller == ACCOUNT || (guardian != address(0) && caller == guardian);
        cancel(caller, data, NONCE, allowed ? bytes4(0) : TimelockPolicy.OnlyAccount.selector);
        read(
            abi.encodeCall(policy.getProposal, (ACCOUNT, data, NONCE, ID, ACCOUNT)),
            abi.encode(
                allowed ? TimelockPolicy.ProposalStatus.Cancelled : TimelockPolicy.ProposalStatus.Pending, 110, 130
            )
        );
        if (allowed) assert(validate(data, NONCE, 0, address(0)) == 1);
    }

    // An executed proposal and a pending proposal from a previous installation are both unusable.
    function check_retired(bool reinstall, bytes32 payload) public {
        vm.warp(100);
        bytes memory data = abi.encode(payload);
        propose(data, 10, 20, GUARDIAN);
        vm.warp(111);
        if (reinstall) {
            remove();
            install(abi.encode(10, 20, GUARDIAN, address(this)));
        } else {
            assert(validate(data, NONCE, 0, address(0)) == (uint256(110) << 208 | uint256(130) << 160));
            proposal(data, NONCE, TimelockPolicy.ProposalStatus.Executed, 110, 130, 1);
            cancel(ACCOUNT, data, NONCE, TimelockPolicy.ProposalNotPending.selector);
        }
        assert(validate(data, NONCE, 0, address(0)) == 1);
    }

    // EntryPoint rolls back validation writes when the operation is outside its time range.
    error Rejected(uint256 result);

    function submit(bytes calldata data) external {
        uint256 result = validate(data, NONCE, 0, address(0));
        if (uint160(result) != 0 || block.timestamp <= result >> 208 || block.timestamp > uint48(result >> 160)) {
            revert Rejected(result);
        }
        assert(result == (uint256(110) << 208 | uint256(130) << 160));
    }

    // Across two attempts, failed submissions leave the pending proposal cancellable.
    function check_sequence(uint8[2] memory times, bool[2] memory cancellations, bool guardian) public {
        vm.warp(100);
        bytes memory data = hex"12345678";
        propose(data, 10, 20, GUARDIAN);
        bool pending = true;
        for (uint256 i; i < 2; ++i) {
            vm.assume(times[i] >= block.timestamp); // A later operation cannot predate the last one.
            vm.warp(times[i]);
            if (cancellations[i]) {
                cancel(
                    guardian ? GUARDIAN : ACCOUNT,
                    data,
                    NONCE,
                    pending ? bytes4(0) : TimelockPolicy.ProposalNotPending.selector
                );
                pending = false;
            } else {
                (bool ok, bytes memory out) = address(this).call(abi.encodeCall(this.submit, (data)));
                assert(ok == (pending && times[i] > 110 && times[i] <= 130));
                if (ok) {
                    assert(out.length == 0);
                    proposal(data, NONCE, TimelockPolicy.ProposalStatus.Executed, 110, 130, 1);
                    pending = false;
                } else {
                    uint256 expected = pending ? uint256(110) << 208 | uint256(130) << 160 : 1;
                    assert(keccak256(out) == keccak256(abi.encodeWithSelector(Rejected.selector, expected)));
                }
            }
        }
        cancel(ACCOUNT, data, NONCE, pending ? bytes4(0) : TimelockPolicy.ProposalNotPending.selector);
    }

    // ERC-1271 and both stateless validation interfaces explicitly reject signatures.
    /// @custom:halmos --default-bytes-lengths 0,65
    function check_signatures(address sender, bytes32 digest, bytes calldata sig) public {
        vm.prank(ACCOUNT);
        (bool ok, bytes memory reason) =
            address(policy).staticcall(abi.encodeCall(policy.checkSignaturePolicy, (ID, sender, digest, sig)));
        assert(!ok && reason.length == 4 && bytes4(reason) == TimelockPolicy.SignatureValidationNotSupported.selector);
        (ok, reason) = address(policy).staticcall(abi.encodeCall(policy.validateSignatureWithData, (digest, sig, "")));
        assert(!ok && reason.length == 4 && bytes4(reason) == TimelockPolicy.StatelessValidationNotSupported.selector);
        (ok, reason) = address(policy)
            .staticcall(abi.encodeCall(policy.validateSignatureWithDataWithSender, (sender, digest, sig, "")));
        assert(!ok && reason.length == 4 && bytes4(reason) == TimelockPolicy.StatelessValidationNotSupported.selector);
    }

    /// @custom:halmos --default-bytes-lengths 0,65
    function reach_signatures(address sender, bytes32 digest, bytes calldata sig) public {
        check_signatures(sender, digest, sig);
        assert(false);
    }
}
