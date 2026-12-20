// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {GasPolicy, Status} from "src/policies/GasPolicy.sol";

contract GasPolicySymbolic {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant ACCOUNT = address(0xacc);
    bytes32 constant ID = bytes32(bytes4(0xa1100001));
    GasPolicy policy;
    bool enforced;
    address pinned;
    uint48 installedPeriod;

    function setUp() public {
        policy = new GasPolicy();
    }

    function install(uint128 budget, bool enforce, address sponsor, uint48 period) internal {
        enforced = enforce;
        pinned = sponsor;
        installedPeriod = period;
        vm.prank(ACCOUNT);
        (bool ok, bytes memory out) =
            address(policy).call(abi.encodeCall(policy.onInstall, (abi.encode(ID, budget, enforce, sponsor, period))));
        assert(ok && out.length == 0);
    }

    function validate(PackedUserOperation memory op) internal returns (uint256) {
        op.sender = ACCOUNT;
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) = address(policy).call(abi.encodeCall(policy.checkUserOpPolicy, (ID, op)));
        assert(ok && result.length == 32);
        return uint256(bytes32(result));
    }

    function balance(uint128 left, uint48 window, uint128 spent) internal view {
        (bool ok, bytes memory out) = address(policy).staticcall(abi.encodeCall(policy.gasPolicyConfig, (ID, ACCOUNT)));
        assert(ok && out.length == 192);
        assert(keccak256(out) == keccak256(abi.encode(left, enforced, pinned, installedPeriod, window, spent)));
    }

    function word(uint256 window, uint256 period) internal pure returns (uint256) {
        if (period == 0) return 0;
        uint256 start = window * period;
        uint256 end = (window + 1) * period - 1;
        if (end == 0 || end >= 1 << 47) return 1;
        return (start == 0 ? 0 : start - 1) << 208 | end << 160;
    }

    function operation(uint48 window, uint160 suffix, uint256 units)
        internal
        pure
        returns (PackedUserOperation memory op)
    {
        op.nonce = (uint256(0x0002a1100001) << 208) | (uint256(window) << 160) | suffix;
        op.preVerificationGas = units;
        op.gasFees = bytes32(uint256(1));
    }

    struct Limits {
        uint64 pre;
        uint64 verification;
        uint64 execution;
        uint64 sponsorVerification;
        uint64 post;
        uint64 fee;
    }

    // Only mandatory sponsorship charges a sponsored operation, including both sponsor limits.
    function check_lifetime(uint128 budget, Limits memory gas, bool enforce, address pin, address sponsor) public {
        install(budget, enforce, pin, 0);
        PackedUserOperation memory op;
        op.accountGasLimits = bytes32((uint256(gas.verification) << 128) | gas.execution);
        op.preVerificationGas = gas.pre;
        op.gasFees = bytes32(uint256(gas.fee));
        uint256 units = uint256(gas.pre) + gas.verification + gas.execution;
        if (sponsor != address(0)) {
            op.paymasterAndData = abi.encodePacked(sponsor, uint128(gas.sponsorVerification), uint128(gas.post));
            units += uint256(gas.sponsorVerification) + gas.post;
        }
        uint256 cost = !enforce && sponsor != address(0) ? 0 : units * gas.fee;
        bool eligible = !enforce || (sponsor != address(0) && (pin == address(0) || pin == sponsor));
        bool accepted = eligible && cost <= budget;
        assert(validate(op) == (accepted ? 0 : 1));
        balance(accepted ? uint128(budget - cost) : budget, 0, 0);
    }

    function check_paymasterData(bool enforce, bytes32 data) public {
        address sponsor = address(0xbeef);
        install(100, enforce, enforce ? sponsor : address(0), 0);
        PackedUserOperation memory op = operation(0, 0, 2);
        op.gasFees = bytes32(uint256(3));
        op.paymasterAndData = abi.encodePacked(sponsor, uint128(4), uint128(5), data, hex"01");
        assert(validate(op) == 0);
        balance(enforce ? 67 : 100, 0, 0);
    }

    /// @custom:halmos --default-bytes-lengths 1,19,20,36,51
    function check_malformedPaymaster(bool enforce, bytes calldata truncated) public {
        install(100, enforce, address(0), 0);
        PackedUserOperation memory op = operation(0, 0, 2);
        op.paymasterAndData = truncated;
        assert(validate(op) == 1);
        balance(100, 0, 0);
        op.paymasterAndData = abi.encodePacked(address(0), uint128(4), uint128(5));
        assert(validate(op) == 1);
        balance(100, 0, 0);
    }

    function check_wideFee(uint120 fee, uint128 budget) public {
        vm.assume(fee > 0); // Priority fee is one wei and cannot exceed the maximum.
        install(budget, false, address(0), 0);
        PackedUserOperation memory op = operation(0, 0, 256);
        op.gasFees = bytes32((uint256(1) << 128) | fee);
        uint256 cost = uint256(fee) * 256;
        assert(validate(op) == (cost > budget ? 1 : 0));
        balance(cost > budget ? budget : uint128(budget - cost), 0, 0);
    }

    function check_wideGas(uint8 field, uint128 budget) public {
        uint120 units = type(uint120).max;
        vm.assume(field < 5); // Select one of the five chargeable gas limits.
        install(budget, true, ACCOUNT, 0);
        PackedUserOperation memory op = operation(0, 0, field == 0 ? units : 0);
        if (field == 1) op.accountGasLimits = bytes32(uint256(units) << 128);
        if (field == 2) op.accountGasLimits = bytes32(uint256(units));
        op.paymasterAndData =
            abi.encodePacked(ACCOUNT, field == 3 ? uint128(units) : 0, field == 4 ? uint128(units) : 0);
        op.gasFees = bytes32(uint256(3) << 128 | 256);
        uint256 cost = uint256(units) * 256;
        assert(validate(op) == (cost > budget ? 1 : 0));
        balance(cost > budget ? budget : uint128(budget - cost), 0, 0);
    }

    // The signed nonce names exactly the seconds EntryPoint may accept, including the first.
    function check_window(uint48 window, bool second, uint48 timestamp, uint160 suffix) public {
        uint48 period = second ? 1 : 256;
        vm.assume(timestamp != 0); // Positive chain timestamp.
        install(1, false, address(0), period);
        vm.warp(timestamp);
        uint256 result = validate(operation(window, suffix, 1));
        assert(result == word(window, period));
        if (result == 1) {
            balance(1, 0, 0);
            return;
        }
        balance(1, window, 1);
        assert(
            (block.timestamp > result >> 208 && block.timestamp <= uint48(result >> 160))
                == (block.timestamp / period == window)
        );
    }

    error OutsideWindow(uint256 result);

    function submit(uint48 window) external returns (uint256 result) {
        result = validate(operation(window, 1, 2));
        if (uint160(result) != 0 || block.timestamp <= result >> 208 || block.timestamp > uint48(result >> 160)) {
            revert OutsideWindow(result);
        }
    }

    // A stale nonce fails in the policy. EntryPoint rolls back a future charge.
    function check_nonceWindow(uint32 current, uint48 attempted) public {
        install(10, false, address(0), 256);
        vm.warp(uint256(current) * 256 + 1);
        assert(validate(operation(current, 0, 3)) == word(current, 256));
        balance(10, current, 3);
        (bool ok, bytes memory out) = address(this).call(abi.encodeCall(this.submit, (attempted)));
        uint256 expected = attempted < current ? 1 : word(attempted, 256);
        if (attempted == current) {
            assert(ok && out.length == 32 && uint256(bytes32(out)) == expected);
            balance(10, current, 5);
        } else {
            assert(!ok && keccak256(out) == keccak256(abi.encodeWithSelector(OutsideWindow.selector, expected)));
            balance(10, current, 3);
        }
    }

    function check_periods(bool daily, bool lastWindow, bool lastSecond) public {
        uint48 period = daily ? 86400 : 3;
        uint48 last = uint48((uint256(1) << 47) / period - 1);
        uint48 window = lastWindow ? last : last - 1;
        uint256 start = uint256(window) * period;
        uint256 end = start + period - 1;
        vm.warp(lastSecond ? end : start);
        install(100, true, ACCOUNT, period);
        PackedUserOperation memory op = operation(window, 0, 2);
        op.gasFees = bytes32(uint256(1) << 128 | 3);
        assert(validate(op) == 1);
        balance(100, 0, 0);
        op.paymasterAndData = abi.encodePacked(address(123), uint128(4), uint128(5));
        assert(validate(op) == 1);
        balance(100, 0, 0);
        op.paymasterAndData = abi.encodePacked(ACCOUNT, uint128(4), uint128(5));
        uint256 result = validate(op);
        assert(result == word(window, period));
        assert(block.timestamp > result >> 208 && block.timestamp <= uint48(result >> 160));
        balance(100, window, 33);
        vm.warp(end + 1);
        assert(block.timestamp > uint48(result >> 160));
        op.nonce = (uint256(0x0002a1100001) << 208) | ((uint256(window) + 1) << 160);
        assert(validate(op) == word(uint64(window) + 1, period));
        balance(100, last, 33);
    }

    function check_wideTimestamp() public {
        uint256 timestamp = ((uint256(1) << 48) + 7) * 3;
        vm.warp(timestamp);
        install(10, false, address(0), 3);
        // Only the low six bytes reach the policy. EntryPoint rejects this expired range.
        (bool ok, bytes memory out) = address(this).call(abi.encodeCall(this.submit, (uint48(timestamp / 3))));
        assert(!ok && keccak256(out) == keccak256(abi.encodeWithSelector(OutsideWindow.selector, word(7, 3))));
        balance(10, 0, 0);
    }

    function check_startingBalance(uint128 budget, uint128 spent, uint128 charge) public {
        vm.assume(spent <= budget); // A reachable starting balance cannot exceed its budget.
        install(budget, false, address(0), 3);
        assert(validate(operation(1, 0, spent)) == word(1, 3));
        balance(budget, 1, spent);
        bool fits = uint256(spent) + charge <= budget;
        assert(validate(operation(1, 1, charge)) == (fits ? word(1, 3) : 1));
        balance(budget, 1, fits ? spent + charge : spent);
    }

    // Three successive operations share a cap until a later window, or forever for lifetime mode.
    /// @custom:halmos --loop 4
    function check_sequence(uint64 budget, bool periodic, uint32[3] memory costs, uint32[3] memory times) public {
        install(budget, false, address(0), periodic ? 256 : 0);
        uint256 total;
        uint48 last;
        for (uint256 i; i < 3; ++i) {
            vm.assume(times[i] > 0 && (i == 0 || times[i] >= times[i - 1])); // Chain time never goes backwards.
            vm.warp(times[i]);
            uint48 current = periodic ? uint48(block.timestamp / 256) : 0;
            PackedUserOperation memory op = operation(current, uint160(i), costs[i]);
            uint256 next = (current == last ? total : 0) + costs[i];
            uint256 result = validate(op);
            if (next <= budget) {
                assert(result == word(current, periodic ? 256 : 0));
                total = next;
                last = current;
            } else {
                assert(result == 1);
            }
            assert(total <= budget);
            balance(periodic ? budget : uint128(budget - total), last, periodic ? uint128(total) : 0);
        }
    }

    // A live or retired permission cannot be installed again.
    function check_once(bool remove, uint128 budget) public {
        install(budget, false, address(0), 0);
        if (remove) {
            vm.prank(ACCOUNT);
            (bool removed, bytes memory out) =
                address(policy).call(abi.encodeCall(policy.onUninstall, (abi.encode(ID))));
            assert(removed && out.length == 0);
        }
        vm.prank(ACCOUNT);
        (bool ok, bytes memory reason) =
            address(policy).call(abi.encodeCall(policy.onInstall, (abi.encode(ID, budget, true, ACCOUNT, uint48(1)))));
        assert(!ok && reason.length == 4 && bytes4(reason) == GasPolicy.PolicyAlreadyInstalled.selector);
        (ok, reason) = address(policy).staticcall(abi.encodeCall(policy.status, (ID, ACCOUNT)));
        assert(
            ok && reason.length == 32 && uint256(bytes32(reason)) == uint256(remove ? Status.Deprecated : Status.Live)
        );
    }

    // Unused and retired permissions signal PolicyNotLive on a signature request.
    function check_inactiveSignatures(bool retired, address sender, bytes32 digest) public {
        if (retired) {
            install(1, false, address(0), 0);
            vm.prank(ACCOUNT);
            (bool removed,) = address(policy).call(abi.encodeCall(policy.onUninstall, (abi.encode(ID))));
            assert(removed);
        }
        vm.prank(ACCOUNT);
        (bool ok, bytes memory reason) =
            address(policy).staticcall(abi.encodeCall(policy.checkSignaturePolicy, (ID, sender, digest, "")));
        assert(!ok && reason.length == 4 && bytes4(reason) == GasPolicy.PolicyNotLive.selector);
    }

    // A live gas policy refuses ERC-1271 signatures.
    /// @custom:halmos --default-bytes-lengths 0,65
    function check_signatures(address sender, bytes32 digest, bytes calldata signature) public {
        install(1, false, address(0), 0);
        vm.prank(ACCOUNT);
        (bool ok, bytes memory out) =
            address(policy).staticcall(abi.encodeCall(policy.checkSignaturePolicy, (ID, sender, digest, signature)));
        assert(ok && out.length == 32 && uint256(bytes32(out)) == 1);
    }
}
