// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

// -useUnresolvedHarness fills these seven slots, in order, at each unresolved call.
contract CertoraUnresolvedHarness {
    address public originalCallee;
    address public callersSender;
    address public executingAddr;
    uint256 public inSize;
    uint256 public outSize;
    uint256 public callValue;
    uint256 public callGas;

    // CVL records the request and supplies a fresh response at each call site.
    function response(address target, uint256 value, bytes calldata input)
        external
        pure
        returns (bool, uint256, bytes32)
    {
        return (true, input.length, bytes32(uint256(uint160(target)) + value));
    }

    fallback() external payable {
        (bool success, uint256 size, bytes32 word) = this.response(originalCallee, callValue, msg.data);
        // Neither caller inspects any byte beyond the first word.
        assembly {
            mstore(0, word)
            if iszero(success) { revert(0, size) }
            return(0, size)
        }
    }
}
