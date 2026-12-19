// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Multicall} from "@openzeppelin-4.8.0/utils/Multicall.sol";
import {IFundsModule, ISliceCore, ISlicer} from "slice/interfaces.sol";
import {LibERC7579} from "solady/accounts/LibERC7579.sol";
import {SlicerRegistryHook} from "../../src/hooks/SlicerRegistryHook.sol";
import {IERC7579Account} from "../../src/interfaces/IERC7579Account.sol";

contract SlicerRegistryCallsHarness is SlicerRegistryHook {
    // Read the original execute frame independently of the hook's mode and offset checks.
    // Use Kernel's library to give a batch element the same meaning on both sides.
    function inspect(bytes calldata frame, uint256 i, bool scoped)
        external
        pure
        returns (uint256 count, address target, bool direct, uint256 store)
    {
        require(frame.length >= 100 && bytes4(frame) == IERC7579Account.execute.selector);
        bytes32 mode = bytes32(frame[4:36]);
        bytes calldata payload = _payload(frame);
        bytes calldata input;
        if (mode == bytes32(0) || mode == bytes32(hex"0001")) {
            count = 1;
            target = address(bytes20(payload[:20]));
            input = payload[52:];
        } else {
            require(mode == bytes32(hex"01") || mode == bytes32(hex"0101"));
            bytes32[] calldata list = LibERC7579.decodeBatch(payload);
            count = list.length;
            require(i < count);
            (target,, input) = LibERC7579.getExecution(list, i);
        }
        (direct, store) = _classify(input, scoped);
    }

    function _payload(bytes calldata frame) private pure returns (bytes calldata) {
        uint256 start = 4 + uint256(bytes32(frame[36:68]));
        uint256 length = uint256(bytes32(frame[start:start + 32]));
        return frame[start + 32:start + 32 + length];
    }

    function _classify(bytes calldata input, bool scoped) private pure returns (bool direct, uint256 store) {
        if (input.length < 4) {
            require(!scoped);
            return (false, 0);
        }
        bytes4 selector = bytes4(input);
        require(selector != Multicall.multicall.selector && selector != ISlicer.grantRoles.selector);
        require(selector != ISlicer.renounceRoles.selector && selector != ISlicer.revokeRoles.selector);
        require(selector != ISlicer.setRoles.selector);
        direct = selector == ISlicer.release.selector || selector == ISlicer._addCurrencies.selector;
        if (scoped && !direct) {
            require(selector != ISliceCore.slice.selector && selector != IFundsModule.batchWithdraw.selector);
            store = uint256(bytes32(input[4:36]));
        }
    }

    function request(bytes calldata input) external pure returns (bool identity, bool registry, uint256 id) {
        identity = input.length == 4 && bytes4(input) == ISlicer.slicerId.selector;
        registry = input.length == 36 && bytes4(input) == ISliceCore.slicers.selector;
        if (registry) id = uint256(bytes32(input[4:36]));
    }
}
