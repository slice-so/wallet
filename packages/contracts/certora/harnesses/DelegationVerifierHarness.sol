// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Base64} from "solady/utils/Base64.sol";
import {LibString} from "solady/utils/LibString.sol";
import {DelegationVerifier} from "../../src/verification/DelegationVerifier.sol";

contract DelegationVerifierHarness is DelegationVerifier {
    function chain() external view returns (uint256) {
        return block.chainid;
    }

    function grantId(Delegation calldata grant) external pure returns (bytes32) {
        return grant.id;
    }

    function ethereumArguments(Delegation calldata grant, address issuer, bytes calldata proof)
        external
        pure
        returns (address, bytes32, bytes memory)
    {
        return (issuer, keccak256(bytes(grant.issuer)), proof);
    }

    function p256Arguments(Delegation calldata grant, bytes32 x, bytes32 y, bytes calldata proof)
        external
        pure
        returns (bytes32, bytes32, bytes32, bytes memory)
    {
        return (x, y, keccak256(bytes(grant.issuer)), proof);
    }

    function formatted(bytes32 tag) external pure returns (string memory) {
        return string(abi.encode(tag));
    }

    function textHash(string calldata value) external pure returns (bytes32) {
        return keccak256(bytes(value));
    }

    function envelope(bytes32 domain, bytes32 body) external pure returns (bytes memory) {
        return bytes.concat(hex"1901", domain, body);
    }

    function envelopeHash(bytes32 domain, bytes32 body) external pure returns (bytes32) {
        return keccak256(abi.encodePacked(hex"1901", domain, body));
    }

    function hasCode(address issuer) external view returns (bool) {
        return issuer.code.length > 0;
    }

    function accountHash(address issuer) external view returns (bytes32) {
        return
            keccak256(
                abi.encodePacked("eip155:", LibString.toString(block.chainid), ":", LibString.toHexString(issuer))
            );
    }

    function wrapped(bytes calldata proof) external pure returns (bool) {
        return proof.length >= 32
            && bytes32(proof[proof.length - 32:]) == 0x6492649264926492649264926492649264926492649264926492649264926492;
    }

    function innerHash(bytes calldata proof) external pure returns (bytes32) {
        (,, bytes memory inner) = abi.decode(proof[:proof.length - 32], (address, bytes, bytes));
        return keccak256(inner);
    }

    function parts(bytes calldata proof) external pure returns (bytes32, bytes32) {
        return (bytes32(proof[:32]), bytes32(proof[32:64]));
    }

    function eoaFields(bytes calldata proof) external pure returns (uint8, uint256) {
        return (uint8(proof[64]), uint256(bytes32(proof[32:64])));
    }

    function sha(bytes32 domain, bytes32 body) external pure returns (bytes32) {
        return sha256(abi.encodePacked(hex"1901", domain, body));
    }

    function thumbprint(bytes32 x, bytes32 y) external pure returns (bytes32) {
        string memory key = string.concat(
            '{"crv":"P-256","kty":"EC","x":"',
            Base64.encode(bytes.concat(x), true, true),
            '","y":"',
            Base64.encode(bytes.concat(y), true, true),
            '"}'
        );
        string memory token = Base64.encode(bytes.concat(sha256(bytes(key))), true, true);
        return keccak256(abi.encodePacked("urn:ietf:params:oauth:jwk-thumbprint:sha-256:", token));
    }
}
