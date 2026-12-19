// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {DomainSignaturePolicy} from "../../src/policies/DomainSignaturePolicy.sol";

contract DomainSignaturePolicyHarness is DomainSignaturePolicy {
    function installId(bytes calldata data) external pure returns (bytes32) {
        return bytes32(data[:32]);
    }

    function chain() external view returns (uint256) {
        return block.chainid;
    }

    function fields(bytes calldata slot) external pure returns (uint256, bytes32, bytes32, bool) {
        require(slot.length == 128);
        return abi.decode(slot, (uint256, bytes32, bytes32, bool));
    }

    function envelopeHash(bytes32 domain, bytes32 body) external pure returns (bytes32) {
        return keccak256(abi.encodePacked(hex"1901", domain, body));
    }
}
