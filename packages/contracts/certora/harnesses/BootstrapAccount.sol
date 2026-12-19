// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

// Cover each selector byte separately from its ABI words, and ignore padding
// beyond the actual end of the last word.
function requestChunk(bytes calldata input, uint256 i, bool deploymentCall) pure returns (bytes32) {
    if (i >= input.length) return 0;
    uint256 base = deploymentCall ? 4 : 0;
    if (i < base) return bytes32(bytes4(input));
    uint256 offset = base + (i - base) / 32 * 32;
    return bytes32(input[offset:]);
}

// All fields start symbolic. The Sstore hook retains the received word even
// when the endpoint or caller rolls back. The fallback covers every selector.
contract BootstrapAccount {
    uint256 internal probe;
    bytes32 internal received;
    bytes32 internal answer;
    uint64 internal length;
    bool internal success;

    fallback() external payable {
        _respond();
    }

    function _respond() internal {
        received = requestChunk(msg.data, probe, address(this) == 0x0b114d517D58D47085D74F78B7F47c862a06D53b);
        bool ok = success;
        uint256 size = length;
        bytes32 word = answer;
        assembly {
            mstore(0, word)
            if iszero(ok) { revert(0, size) }
            return(0, size)
        }
    }
}
