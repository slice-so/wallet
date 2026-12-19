// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SignerModel} from "./WeightedSignerModel.sol";
import {CosignedSessionSigner} from "../../src/signers/CosignedSessionSigner.sol";
import {PackedUserOperation} from "../../src/account-abstraction/interfaces/PackedUserOperation.sol";

contract CosignedSessionSignerSymbolic is SignerModel {
    CosignedSessionSigner private module;
    address private constant COSIGNER = address(0xccdd);
    bytes32 private constant NAME = keccak256("CosignedSessionSigner");
    bytes32 private constant PROPOSAL = keccak256(
        "Proposal(address account,bytes32 id,bytes callData,uint256 nonce,uint48 validUntil,uint128 maxAccountFee)"
    );

    function setUp() public override {
        super.setUp();
        module = new CosignedSessionSigner();
    }

    function installData(bytes32 id) private pure returns (bytes memory) {
        return bytes.concat(id, abi.encode(abi.encodePacked(VERIFIER, hex"01"), COSIGNER));
    }

    function install() private {
        lifecycle(ACCOUNT, address(module), abi.encodeCall(module.onInstall, (installData(ID))));
    }

    function proposal(PackedUserOperation memory op, uint48 deadline, uint128 cap) private view returns (bytes32) {
        return typed(
            address(module),
            NAME,
            keccak256(abi.encode(PROPOSAL, ACCOUNT, ID, keccak256(op.callData), op.nonce, deadline, cap)),
            false
        );
    }

    function coDigest(bytes32 hash, uint48 deadline) private view returns (bytes32) {
        return typed(
            address(module),
            NAME,
            keccak256(abi.encode(keccak256("CoSign(bytes32 userOperationHash,uint48 validUntil)"), hash, deadline)),
            false
        );
    }

    function checkResult(PackedUserOperation memory op, bytes32 hash, uint256 expected) private {
        vm.prank(ACCOUNT);
        try module.checkUserOpSignature(ID, op, hash) returns (uint256 result) {
            assert(result == expected);
        } catch {
            assert(false);
        }
    }

    struct Signature {
        bytes32 r;
        bytes32 s;
        uint8 v;
    }

    /// Both proofs must bind the deadline, and only the installed key and low-s co-signer can authorize it.
    function check_roles(
        bytes32 hash,
        uint48 deadline,
        uint128 cap,
        uint256 nonce,
        bytes4 calls,
        bool signed,
        bytes1 key,
        Signature memory sig
    ) public {
        install();
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.nonce = nonce;
        op.callData = abi.encodePacked(calls);
        bytes32 proof = proofFor(key, proposal(op, deadline, cap), signed);
        op.signature = abi.encodePacked(uint16(21), VERIFIER, key, proof, sig.r, sig.s, sig.v, deadline, cap);
        bool valid = deadline != 0 && signed && key == 0x01
            && uint256(sig.s) <= 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0
            && ecrecover(coDigest(hash, deadline), sig.v, sig.r, sig.s) == COSIGNER;
        checkResult(op, hash, valid ? uint256(deadline) << 160 : 1);
    }

    function expectSession() private {
        address session = address(uint160(uint256(keccak256(abi.encodePacked(VERIFIER, hex"01")))));
        expectCall(
            ACCOUNT,
            address(module),
            abi.encodeCall(module.configuration, (ID, ACCOUNT)),
            abi.encode(session, COSIGNER, true)
        );
    }

    function installKey(bytes memory signer, address co) private {
        bytes memory data = bytes.concat(ID, abi.encode(signer, co));
        lifecycle(ACCOUNT, address(module), abi.encodeCall(module.onInstall, (data)));
    }

    /// @custom:halmos --array-lengths key={1,32,64}
    function check_rolesEncoded(bytes32 hash, bytes calldata key, uint256 amount) public {
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.callData = abi.encodeWithSignature("transfer(address,uint256)", OTHER, amount);
        address co = ecrecover(coDigest(hash, 10), 27, bytes32(uint256(1)), bytes32(uint256(2)));
        vm.assume(co != address(0)); // Installation requires a nonzero co-signer.
        bytes memory signer = abi.encodePacked(SECOND, key);
        installKey(signer, co);
        bytes memory proof = abi.encodePacked(key, proposal(op, 10, 0));
        bytes memory tail = abi.encodePacked(uint256(1), uint256(2), uint8(27), uint48(10), uint128(0));
        uint16 size = uint16(signer.length);
        op.signature = abi.encodePacked(size, signer, proof, tail);
        checkResult(op, hash, 10 << 160);
        op.signature = abi.encodePacked(size - 1, signer, proof, tail);
        checkResult(op, hash, 1);
        op.signature = abi.encodePacked(size + 1, signer, proof, tail);
        checkResult(op, hash, 1);
        op.signature = abi.encodePacked(type(uint16).max, signer, proof, tail);
        checkResult(op, hash, 1);
        op.signature = abi.encodePacked(size, signer, proof, uint256(1), uint256(2), uint8(27), uint48(10), uint120(0));
        checkResult(op, hash, 1);
    }

    /// @custom:halmos --array-lengths tail={0,64,65,70,71,86}
    function check_truncated(bytes32 hash, bytes calldata tail) public {
        install();
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.signature = abi.encodePacked(uint16(21), VERIFIER, hex"01", tail);
        checkResult(op, hash, 1);
    }

    /// Only self-funded operations must fit the signed ceiling, including both gas limits and pre-verification.
    function check_fee(
        uint120 verification,
        uint120 callGas,
        uint120 pre,
        uint120 fee,
        uint120 tip,
        uint128 cap,
        bool sponsored
    ) public {
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.accountGasLimits = bytes32(abi.encodePacked(uint128(verification), uint128(callGas)));
        op.preVerificationGas = pre;
        op.gasFees = bytes32(abi.encodePacked(uint128(tip), uint128(fee)));
        if (sponsored) op.paymasterAndData = abi.encodePacked(address(0x1234), uint128(1), uint128(1));
        bytes32 hash = keccak256(abi.encode(op));
        address co = ecrecover(coDigest(hash, 10), 27, bytes32(uint256(1)), bytes32(uint256(2)));
        vm.assume(co != address(0)); // The fee case needs a valid installed co-signer.
        installKey(abi.encodePacked(VERIFIER, hex"01"), co);

        bytes32 proof = proofFor(0x01, proposal(op, 10, cap), true);
        op.signature =
            abi.encodePacked(uint16(21), VERIFIER, hex"01", proof, uint256(1), uint256(2), uint8(27), uint48(10), cap);
        bool covered = sponsored || (uint256(verification) + callGas + pre) * fee <= cap;
        checkResult(op, hash, covered ? 10 << 160 : 1);
    }

    /// Only the installing account can remove its session, after which even its proofs fail.
    function check_removed(bytes32 hash, uint48 deadline) public {
        install();
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        bytes32 proof = proofFor(0x01, proposal(op, deadline, 0), true);
        op.signature = abi.encodePacked(
            uint16(21), VERIFIER, hex"01", proof, uint256(1), uint256(2), uint8(27), deadline, uint128(0)
        );
        bytes memory otherData = bytes.concat(ID, abi.encode(abi.encodePacked(SECOND, hex"02"), OTHER));
        lifecycle(OTHER, address(module), abi.encodeCall(module.onInstall, (otherData)));
        expectSession();
        lifecycle(OTHER, address(module), abi.encodeCall(module.onUninstall, (abi.encode(ID))));
        expectSession();
        bool valid = deadline != 0
            && ecrecover(coDigest(hash, deadline), 27, bytes32(uint256(1)), bytes32(uint256(2))) == COSIGNER;
        checkResult(op, hash, valid ? uint256(deadline) << 160 : 1);
        lifecycle(ACCOUNT, address(module), abi.encodeCall(module.onUninstall, (abi.encode(ID))));
        checkResult(op, hash, 1);
    }

    /// No message signature is accepted, even after installation.
    /// @custom:halmos --array-lengths sig={0,1,65,142}
    function check_messages(bytes32 hash, address requester, bytes calldata sig) public {
        install();
        expectCall(
            ACCOUNT,
            address(module),
            abi.encodeCall(module.checkSignature, (ID, requester, hash, sig)),
            abi.encode(bytes4(0xffffffff))
        );
    }

    /// Installation accepts exactly the ids Kernel can address.
    function check_id(bytes32 id) public {
        vm.prank(ACCOUNT);
        try module.onInstall(installData(id)) {
            assert(id == bytes32(bytes4(id)));
        } catch (bytes memory reason) {
            assert(
                reason.length == 36 && id != bytes32(bytes4(id))
                    && bytes4(reason) == CosignedSessionSigner.InvalidPermissionId.selector
            );
        }
    }
}
