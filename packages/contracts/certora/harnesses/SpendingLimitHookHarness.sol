// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SpendingLimitHook, SpendingLimit} from "../../src/hooks/SpendingLimitHook.sol";
import {InstallData} from "./InstallData.sol";
import {IERC7579Account} from "../../src/interfaces/IERC7579Account.sol";
import {Execution} from "../../src/kernel-v3/src/types/Structs.sol";

contract SpendingLimitHookHarness is SpendingLimitHook, InstallData {
    function requested(bytes calldata data, uint256 i) external pure returns (uint256, address, uint256, uint48) {
        SpendingLimit[] memory limits = abi.decode(data[32:], (SpendingLimit[]));
        if (i >= limits.length) return (limits.length, address(0), 0, 0);
        return (limits.length, limits[i].token, limits[i].allowance, limits[i].period);
    }

    // Read the account's transient slot without starting or finishing a check.
    function active(address account) public view returns (bytes32 result) {
        bytes32 slot = keccak256(abi.encode(account, keccak256("slice.kernel.spending-limit-hook.active-context")));
        assembly ("memory-safe") {
            result := tload(slot)
        }
    }

    function matches(address account, bytes32 id, bytes calldata context) external view returns (bool) {
        bytes32 result = active(account);
        return result != 0 && result == keccak256(abi.encode(id, context));
    }

    function configuration(bytes calldata data, bytes32 id, address account, uint256 i)
        external
        view
        returns (bytes32, bytes32)
    {
        return (bytes32(data[:32]), keccak256(abi.encode(listLength[id][account], spendingLimit[i][id][account])));
    }

    // Read the account balance after any value sent with the callback.
    function settlement(bytes32 id, bytes calldata context, uint256 i) external view returns (uint256, uint256) {
        LimitState storage entry = spendingLimit[i][id][msg.sender];
        uint256 window = block.timestamp / entry.limit.period;
        uint256 charge = abi.decode(context, (uint256[]))[i];
        if (entry.limit.token == address(0)) {
            uint256 balance = msg.sender.balance;
            charge = balance < charge ? charge - balance : 0;
        }
        return (window, charge);
    }

    // Build one approval or two replacements for the same spender, independently of the parser.
    function approvals(address token, address spender, uint160 first, uint160 second, uint48 expiry, bool batch)
        external
        pure
        returns (bytes memory)
    {
        bytes memory approval = abi.encodeWithSelector(bytes4(0x87517c45), token, spender, first, expiry);
        if (!batch) {
            bytes memory single = abi.encodePacked(PERMIT2, uint256(0), approval);
            return abi.encodeCall(IERC7579Account.execute, (bytes32(0), single));
        }
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution(PERMIT2, 0, approval);
        calls[1] = Execution(PERMIT2, 0, abi.encodeWithSelector(bytes4(0x87517c45), token, spender, second, expiry));
        return abi.encodeCall(IERC7579Account.execute, (bytes32(hex"01"), abi.encode(calls)));
    }
}
