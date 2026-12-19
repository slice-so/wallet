// SPDX-License-Identifier: MIT
//
// Based on the split-signature UserOperation flow from zerodevapp/kernel-7579-plugins
// at commit 332deed6eeef3d6279cde50aa1d51eff53728bd4:
// https://github.com/zerodevapp/kernel-7579-plugins/blob/332deed6eeef3d6279cde50aa1d51eff53728bd4/src/signers/WeightedECDSASigner.sol
// Changes:
// - Fixed-role 2-of-2 signer instead of configurable weighted ECDSA guardians.
// - The proposal signer is an ERC-7913 session key; the final signer is the ECDSA co-signer the install names.
// - Both signatures bind a per-operation deadline returned as ERC-4337 validation data.
// - The proposal binds the most the account pays for the operation.
// - ECDSA co-signatures reject high-s values.
// - ERC-1271 and stateless validation are disabled: a co-signed session key never signs messages for the account.
// - An id Kernel can't reach (any of its low 28 bytes set) is refused at install, as in WeightedSigner.
pragma solidity ^0.8.30;

import {ECDSA} from "solady/utils/ECDSA.sol";
import {EIP712} from "solady/utils/EIP712.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {IERC7913SignatureVerifier} from "src/interfaces/IERC7913SignatureVerifier.sol";
import {SignerBase} from "src/base/SignerBase.sol";
import {ERC1271_INVALID, SIG_VALIDATION_FAILED_UINT} from "src/types/Constants.sol";
import {ERC7913} from "src/utils/ERC7913.sol";

struct CosignedSessionSignerStorage {
    address session;
    address coSigner;
    bool initialized;
}

/// @title CosignedSessionSigner
/// @author jacopo.eth
/// @notice A fixed 2-of-2 of an ERC-7913 session key and an ECDSA co-signer, whose approval of each
///         operation expires with a deadline: neither key can act alone.
/// @dev    The session key is a verifier's address and then a key. Storage keeps its id, the last 20 bytes of
///         keccak256(sessionSigner) as in WeightedSigner, and each signature carries the key:
///         `signerLength(2) ‖ sessionSigner ‖ sessionSignature ‖ coSignature(65) ‖ validUntil(6) ‖ maxAccountFee(16)`.
contract CosignedSessionSigner is EIP712, SignerBase {
    // Gas is deliberately excluded so a rejected operation can be repriced.
    // The session half binds account, permission, calls, nonce, deadline, and the most the account
    // pays; the required ECDSA co-signature below binds the finalized full userOpHash.
    bytes32 private constant PROPOSAL_TYPEHASH = keccak256(
        "Proposal(address account,bytes32 id,bytes callData,uint256 nonce,uint48 validUntil,uint128 maxAccountFee)"
    );
    bytes32 private constant COSIGN_TYPEHASH = keccak256("CoSign(bytes32 userOperationHash,uint48 validUntil)");

    uint256 private constant SECP256K1_HALF_N = 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;
    /// @dev coSignature(65) ‖ validUntil(6) ‖ maxAccountFee(16), after the session signature.
    uint256 private constant TAIL_LENGTH = 87;

    error InvalidSessionPublicKey();
    error InvalidCoSigner();
    error InvalidPermissionId(bytes32 id);

    mapping(bytes32 id => mapping(address kernel => CosignedSessionSignerStorage)) public configuration;

    function _domainNameAndVersion() internal pure override returns (string memory, string memory) {
        return ("CosignedSessionSigner", "0.0.1");
    }

    /// @dev Kernel reaches a permission's modules with `bytes32(bytes4 permissionId)`, so an id with
    ///      any of its low 28 bytes set could never be used and is refused.
    function _signerOninstall(bytes32 id, bytes calldata data) internal override {
        if (uint256(id) << 32 != 0) revert InvalidPermissionId(id);
        if (_isInitialized(id, msg.sender)) revert AlreadyInitialized(msg.sender);

        (bytes memory sessionSigner, address coSigner) = abi.decode(data, (bytes, address));
        // A verifier and at least one byte of key.
        if (sessionSigner.length <= 20) revert InvalidSessionPublicKey();
        if (coSigner == address(0)) revert InvalidCoSigner();

        configuration[id][msg.sender] = CosignedSessionSignerStorage({
            session: address(uint160(uint256(keccak256(sessionSigner)))), coSigner: coSigner, initialized: true
        });
    }

    function _signerOnUninstall(bytes32 id, bytes calldata) internal override {
        if (!_isInitialized(id, msg.sender)) revert NotInitialized(msg.sender);
        delete configuration[id][msg.sender];
    }

    function checkUserOpSignature(bytes32 id, PackedUserOperation calldata userOp, bytes32 userOpHash)
        external
        payable
        override
        returns (uint256)
    {
        CosignedSessionSignerStorage storage config = configuration[id][msg.sender];
        if (!config.initialized || userOp.signature.length < 2 + TAIL_LENGTH) {
            return SIG_VALIDATION_FAILED_UINT;
        }
        uint256 tail = userOp.signature.length - TAIL_LENGTH;
        uint256 signerEnd = 2 + uint256(uint16(bytes2(userOp.signature[0:2])));
        uint48 validUntil = uint48(bytes6(userOp.signature[tail + 65:tail + 71]));
        if (signerEnd > tail || validUntil == 0) return SIG_VALIDATION_FAILED_UINT;
        uint128 maxAccountFee = uint128(bytes16(userOp.signature[tail + 71:]));
        // The account pays only when no paymaster does.
        if (userOp.paymasterAndData.length == 0 && _maxCost(userOp) > maxAccountFee) return SIG_VALIDATION_FAILED_UINT;

        bytes32 proposalHash = _hashTypedData(
            keccak256(
                abi.encode(
                    PROPOSAL_TYPEHASH,
                    userOp.sender,
                    id,
                    keccak256(userOp.callData),
                    userOp.nonce,
                    validUntil,
                    maxAccountFee
                )
            )
        );

        if (!_verifySession(proposalHash, userOp.signature[2:signerEnd], userOp.signature[signerEnd:tail], config)) {
            return SIG_VALIDATION_FAILED_UINT;
        }

        bytes32 coSignDigest = _hashTypedData(keccak256(abi.encode(COSIGN_TYPEHASH, userOpHash, validUntil)));
        if (!_verifyCoSignature(coSignDigest, userOp.signature[tail:tail + 65], config.coSigner)) {
            return SIG_VALIDATION_FAILED_UINT;
        }

        return uint256(validUntil) << 160;
    }

    function checkSignature(bytes32, address, bytes32, bytes calldata) external pure override returns (bytes4) {
        return ERC1271_INVALID;
    }

    function _isInitialized(bytes32 id, address smartAccount) internal view returns (bool) {
        return configuration[id][smartAccount].initialized;
    }

    /// @dev Only the verifier the install named is ever called, as in WeightedSigner.
    function _verifySession(
        bytes32 digest,
        bytes calldata signer,
        bytes calldata signature,
        CosignedSessionSignerStorage storage config
    ) private view returns (bool) {
        if (signer.length <= 20 || address(uint160(uint256(keccak256(signer)))) != config.session) return false;
        return ERC7913.verifies(
            address(bytes20(signer[:20])),
            abi.encodeCall(IERC7913SignatureVerifier.verify, (signer[20:], digest, signature))
        );
    }

    /// @dev The most EntryPoint can take from the account for `userOp` without a paymaster: its gas limits and
    ///      preVerificationGas, times maxFeePerGas. EntryPoint refuses any of these above 2^120, so it can't overflow.
    function _maxCost(PackedUserOperation calldata userOp) private pure returns (uint256) {
        uint256 limits = uint256(userOp.accountGasLimits);
        return ((limits >> 128) + uint128(limits) + userOp.preVerificationGas) * uint128(uint256(userOp.gasFees));
    }

    function _verifyCoSignature(bytes32 digest, bytes calldata signature, address coSigner)
        private
        view
        returns (bool)
    {
        if (uint256(bytes32(signature[32:64])) > SECP256K1_HALF_N) return false;
        return ECDSA.tryRecoverCalldata(digest, signature) == coSigner;
    }
}
