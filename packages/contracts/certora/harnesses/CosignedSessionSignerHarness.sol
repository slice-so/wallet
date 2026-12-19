// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {CosignedSessionSigner} from "../../src/signers/CosignedSessionSigner.sol";
import {PackedUserOperation} from "../../src/account-abstraction/interfaces/PackedUserOperation.sol";

contract CosignedSessionSignerHarness is CosignedSessionSigner {
    function installId(bytes calldata data) external pure returns (bytes32) {
        return bytes32(data[:32]);
    }

    function requested(bytes calldata data) external pure returns (address, address) {
        (bytes memory key, address co) = abi.decode(data[32:], (bytes, address));
        return (address(uint160(uint256(keccak256(key)))), co);
    }

    // Work back from the end of the signature, independently of the parser's tail pointer.
    function malformed(PackedUserOperation calldata op) external pure returns (bool) {
        bytes calldata sig = op.signature;
        if (sig.length < 110) return true;
        uint256 n = uint256(bytes32(sig[:32])) >> 240;
        return n < 21 || n > sig.length - 89 || bytes6(sig[sig.length - 22:]) == 0;
    }

    function entryGas(PackedUserOperation calldata op) external pure returns (bool) {
        return op.preVerificationGas <= type(uint120).max && uint128(uint256(op.gasFees)) <= type(uint120).max;
    }

    // Hash the 66 bytes as consecutive words. The prover can assign different
    // hashes to identical bytes written as (2, 32, 32) and read as (32, 32, 2).
    function _envelope(bytes32 body) private view returns (bytes32 digest) {
        bytes32 domain = _domainSeparator();
        bytes memory words =
            abi.encode(bytes32(hex"1901") | (domain >> 16), (domain << 240) | (body >> 16), body << 240);
        assembly ("memory-safe") {
            digest := keccak256(add(words, 32), 66)
        }
    }

    // Keep the four-byte selector separate so the argument hash starts at the ABI word boundary.
    function requestHash(bytes calldata data) external pure returns (bytes32) {
        if (data.length < 4) return keccak256(data);
        return keccak256(abi.encode(bytes4(data), keccak256(data[4:])));
    }

    function proposal(bytes32 id, PackedUserOperation calldata op)
        external
        view
        returns (address session, address verifier, bytes32 request, uint48 deadline)
    {
        bytes calldata sig = op.signature;
        uint256 end = 2 + uint256(uint16(bytes2(sig)));
        deadline = uint48(bytes6(sig[sig.length - 22:]));
        uint128 cap = uint128(bytes16(sig[sig.length - 16:]));
        bytes32 kind = keccak256(
            "Proposal(address account,bytes32 id,bytes callData,uint256 nonce,uint48 validUntil,uint128 maxAccountFee)"
        );
        bytes32 body = keccak256(abi.encode(kind, op.sender, id, keccak256(op.callData), op.nonce, deadline, cap));
        bytes32 digest = _envelope(body);
        session = address(uint160(uint256(keccak256(sig[2:end]))));
        verifier = address(bytes20(sig[2:22]));
        bytes32 args = keccak256(abi.encode(sig[22:end], digest, sig[end:sig.length - 87]));
        request = keccak256(abi.encode(bytes4(keccak256("verify(bytes,bytes32,bytes)")), args));
    }

    function coApproval(bytes32 opHash, uint48 deadline, PackedUserOperation calldata op)
        external
        view
        returns (address)
    {
        bytes calldata sig = op.signature;
        bytes32 kind = keccak256("CoSign(bytes32 userOperationHash,uint48 validUntil)");
        bytes32 body = keccak256(abi.encode(kind, opHash, deadline));
        bytes32 digest = _envelope(body);
        bytes32 s = bytes32(sig[sig.length - 55:]);
        if (uint256(s) > 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0) return address(0);
        return ecrecover(digest, uint8(sig[sig.length - 23]), bytes32(sig[sig.length - 87:]), s);
    }
}
