// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ScopedCallPolicyFixture} from "./ScopedCallPolicy.t.sol";
import {ScopedCallPolicy} from "src/policies/ScopedCallPolicy.sol";
import {Execution} from "src/kernel-v3/src/types/Structs.sol";
import {LibERC7579} from "solady/accounts/LibERC7579.sol";

/// @custom:halmos --storage-layout generic --solver-timeout-branching 50 --loop 4
contract ScopedCallPolicyBatchSymbolic is ScopedCallPolicyFixture {
    bytes32 private constant BATCH = bytes32(bytes1(0x01));

    /// Positions 0..2 each put one call over the zero value limit. All other choices leave every call valid.
    function check_threeCalls(uint8 position, bool hooked) public {
        _install(ACCOUNT, ID, _one(TARGET, SELECTOR));
        Execution[] memory calls = new Execution[](3);
        for (uint256 i; i < calls.length; ++i) {
            calls[i] = Execution(TARGET, position == i ? 1 : 0, abi.encodePacked(SELECTOR));
        }
        bytes4 reason = position < 3 ? ScopedCallPolicy.CallViolatesValueRule.selector : bytes4(0);
        _expectOp(ACCOUNT, ID, _execute(BATCH, abi.encode(calls), hooked), reason);
    }

    /// The packed single header adds 52 bytes to the target calldata.
    function check_single100Bytes(bool hooked, bytes32 argument) public {
        _install(ACCOUNT, ID, _one(TARGET, SELECTOR));
        _single(TARGET, 0, abi.encodePacked(SELECTOR, argument, bytes12(0)), hooked, 0);
        _single(TARGET, 0, abi.encodePacked(SELECTOR, argument, argument, argument), hooked, 0);
    }

    function check_shortSingleHeader(bool hooked, bool shortTarget) public {
        _install(ACCOUNT, ID, _one(TARGET, 0));
        bytes memory data = shortTarget ? new bytes(19) : abi.encodePacked(TARGET, bytes31(0));
        _expectOp(ACCOUNT, ID, _execute(0, data, hooked), BARE_REVERT);
    }

    function _batch() private pure returns (bytes memory) {
        Execution[] memory calls = new Execution[](1);
        calls[0] = Execution(TARGET, 0, abi.encodePacked(SELECTOR));
        return abi.encode(calls);
    }

    function check_batchMode(uint240 reserved, bool tryMode, bool hooked) public {
        _install(ACCOUNT, ID, _one(TARGET, SELECTOR));
        bytes32 mode = (tryMode ? bytes32(bytes2(0x0101)) : BATCH) | bytes32(uint256(reserved));
        bytes4 reason = reserved == 0 ? bytes4(0) : ScopedCallPolicy.InvalidCallType.selector;
        _expectOp(ACCOUNT, ID, _execute(mode, _batch(), hooked), reason);
    }

    function _overwrite(bytes memory data, uint256 offset, uint256 value) private pure {
        assert(offset + 32 <= data.length);
        assembly ("memory-safe") {
            mstore(add(add(data, 32), offset), value)
        }
    }

    function check_executionBounds(bool hooked, bool batch, bool corruptLength) public {
        _install(ACCOUNT, ID, _one(TARGET, SELECTOR));
        bytes memory data = batch ? _batch() : abi.encodePacked(TARGET, uint256(0), SELECTOR);
        bytes memory callData = _execute(batch ? BATCH : bytes32(0), data, hooked);
        uint256 args = hooked ? 8 : 4;
        _overwrite(callData, args + (corruptLength ? 64 : 32), callData.length + 1);
        _expectOp(ACCOUNT, ID, callData, BARE_REVERT);
    }

    function _badBatch(bool hooked, uint256 offset, uint256 value) private {
        _install(ACCOUNT, ID, _one(TARGET, SELECTOR));
        bytes memory data = _batch();
        _overwrite(data, offset, value);
        _expectOp(ACCOUNT, ID, _execute(BATCH, data, hooked), LibERC7579.DecodingError.selector);
    }

    function check_arrayOffset(bool hooked, bool unaligned) public {
        // At byte 33 the shifted count reads as 256.
        _badBatch(hooked, 0, unaligned ? 33 : 288);
    }

    function check_elementCount(bool hooked) public {
        _badBatch(hooked, 32, 7);
    }

    function check_elementPointer(bool hooked) public {
        _badBatch(hooked, 64, 224);
    }

    function check_nestedOffset(bool hooked) public {
        _badBatch(hooked, 160, 192);
    }

    function check_nestedLength(bool hooked) public {
        // Only one word remains, including the selector's padding.
        _badBatch(hooked, 192, 33);
    }
}
