// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {WeightedValidator} from "src/validators/WeightedValidator.sol";

// The token stands for an approval of exactly this key and digest.
contract WeightedValidatorVerifier {
    function verify(bytes calldata key, bytes32 digest, bytes calldata token) external pure returns (bytes4) {
        return keccak256(token) == keccak256(abi.encodePacked(key, digest)) ? bytes4(0x024ad318) : bytes4(0);
    }
}

// A second token format keeps the signature length independent of the key length.
contract WeightedValidatorVariableVerifier {
    function verify(bytes calldata key, bytes32 digest, bytes calldata token) external pure returns (bytes4) {
        bytes32 commitment = keccak256(abi.encodePacked(key, digest));
        if (token.length == 32 && bytes32(token) == commitment) return 0x024ad318;
        if (keccak256(token) == keccak256(abi.encode(commitment, digest))) return 0x024ad318;
        return 0;
    }
}

contract WeightedValidatorUnlisted {
    fallback() external {
        Vm(address(uint160(uint256(keccak256("hevm cheat code"))))).assertTrue(false);
    }
}

abstract contract WeightedValidatorFixture {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant ACCOUNT = address(0xaaaa);
    address constant VERIFIER = address(0xbeef);
    // The low 20 bytes of the signer hashes order these ids C < A < B.
    uint8 constant A = 2;
    uint8 constant B = 1;
    uint8 constant C = 3;
    WeightedValidator v;

    function setUp() public {
        try new WeightedValidator() returns (WeightedValidator validator) {
            v = validator;
        } catch {
            assert(false);
        }
        vm.etch(VERIFIER, type(WeightedValidatorVerifier).runtimeCode);
    }

    function read(bytes memory data, uint256 size) internal view returns (bytes memory result) {
        bool ok;
        (ok, result) = address(v).staticcall(data);
        assert(ok && result.length == size);
    }

    function installHash(address account) internal view returns (bytes32) {
        return abi.decode(read(abi.encodeCall(v.installHash, (account)), 32), (bytes32));
    }

    function configurationHash(address account) internal view returns (bytes32) {
        return abi.decode(read(abi.encodeCall(v.configurationHash, (account)), 32), (bytes32));
    }

    function id(uint8 key) internal pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(VERIFIER, key)))));
    }

    function approval(uint8 key, bytes32 digest) internal pure returns (bytes memory) {
        return abi.encodePacked(hex"010015", VERIFIER, key, hex"0021", key, digest);
    }

    function config(uint24 a, uint24 b, uint24 t, bytes32 salt) internal pure returns (bytes memory) {
        address[] memory ids = new address[](2);
        uint24[] memory weights = new uint24[](2);
        ids[0] = id(A);
        ids[1] = id(B);
        weights[0] = a;
        weights[1] = b;
        return abi.encode(ids, weights, t, salt);
    }

    function install(uint24 a, uint24 b, uint24 t) internal returns (bytes32) {
        bytes memory data = config(a, b, t, 0);
        callAs(ACCOUNT, abi.encodeCall(v.onInstall, (data)), 0);
        return keccak256(data);
    }

    function typed(bytes32 body, bool replayable) internal view returns (bytes32) {
        bytes32 name = keccak256("WeightedValidator");
        bytes32 version = keccak256("0.0.1");
        bytes32 domain = replayable
            ? keccak256(
                abi.encode(
                    keccak256("EIP712Domain(string name,string version,address verifyingContract)"), name, version, v
                )
            )
            : keccak256(
                abi.encode(
                    keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                    name,
                    version,
                    block.chainid,
                    v
                )
            );
        return keccak256(abi.encodePacked(hex"1901", domain, body));
    }

    function message(bytes32 hash, bytes32 epoch) internal view returns (bytes32) {
        return
            typed(
                keccak256(abi.encode(keccak256("WeightedMessage(bytes32 hash,bytes32 installHash)"), hash, epoch)), true
            );
    }

    function expectMessage(bytes32 hash, bytes memory sig, bool valid) internal {
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) =
            address(v).staticcall(abi.encodeCall(v.isValidSignatureWithSender, (address(0), hash, sig)));
        assert(ok && result.length == 32 && bytes4(result) == (valid ? bytes4(0x1626ba7e) : bytes4(0xffffffff)));
    }

    function operation(uint256 nonce, bytes32 data) internal pure returns (PackedUserOperation memory op) {
        op.sender = ACCOUNT;
        op.nonce = nonce;
        op.callData = abi.encodePacked(data);
    }

    function leaves(PackedUserOperation memory op, bytes32 hash, bytes32 epoch)
        internal
        view
        returns (bytes32 p, bytes32 f)
    {
        bool replayable = uint8(op.nonce >> 248) & 64 != 0;
        p = typed(
            keccak256(
                abi.encode(
                    keccak256("Proposal(address account,bytes32 id,bytes callData,uint256 nonce,bytes32 installHash)"),
                    ACCOUNT,
                    bytes32(0),
                    keccak256(op.callData),
                    op.nonce,
                    epoch
                )
            ),
            replayable
        );
        f = typed(
            keccak256(
                abi.encode(keccak256("WeightedUserOperation(bytes32 userOpHash,bytes32 installHash)"), hash, epoch)
            ),
            replayable
        );
    }

    function expectOp(PackedUserOperation memory op, bytes32 hash, bool valid, bool badProposal) internal {
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) = address(v).call(abi.encodeCall(v.validateUserOp, (op, hash)));
        if (badProposal) {
            assert(!ok && result.length == 4 && bytes4(result) == WeightedValidator.SignersNotSorted.selector);
        } else {
            assert(ok && result.length == 32 && uint256(bytes32(result)) == (valid ? 0 : 1));
        }
    }

    function callAs(address account, bytes memory data, bytes4 expectedError) internal {
        vm.prank(account);
        (bool ok, bytes memory result) = address(v).call(data);
        if (expectedError == 0) {
            assert(ok);
        } else if (expectedError == 0x4e487b71) {
            assert(!ok && keccak256(result) == keccak256(abi.encodeWithSelector(expectedError, uint256(0x11))));
        } else {
            assert(!ok && result.length == 4 && bytes4(result) == expectedError);
        }
    }
}

/// @custom:halmos --loop 4
contract WeightedValidatorSymbolic is WeightedValidatorFixture {
    // Messages require ascending owners and must end exactly when their approved weight reaches threshold.
    function check_message(bytes32 hash, uint8 x, uint8 y, uint8 z, bool duplicate, bool reverse) public {
        uint24 a = uint24(x) + 1;
        uint24 b = uint24(y) + 1;
        uint24 t = uint24(z) + 1;
        vm.assume(t <= a + b); // Reachable installed configuration.
        bytes32 digest = message(hash, install(a, b, t));
        bytes memory first = approval(reverse ? B : A, digest);
        bytes memory last = duplicate ? first : approval(reverse ? A : B, digest);
        expectMessage(hash, first, (reverse ? b : a) >= t);
        expectMessage(hash, bytes.concat(first, last), !reverse && !duplicate && a < t);
    }

    // Only the proposal and final operation digests for the nonce's domain authorize the operation.
    function check_domains(uint256 nonce, bytes32 data, bytes32 hash, bytes32 signedHash, bool wrongDomain) public {
        PackedUserOperation memory op = operation(nonce, data);
        bytes32 epoch = install(1, 1, 2);
        (bytes32 p, bytes32 f) = leaves(op, signedHash, epoch);
        if (wrongDomain) {
            bool opposite = uint8(nonce >> 248) & 64 == 0;
            f = typed(
                keccak256(
                    abi.encode(
                        keccak256("WeightedUserOperation(bytes32 userOpHash,bytes32 installHash)"), signedHash, epoch
                    )
                ),
                opposite
            );
        }
        op.signature = bytes.concat(approval(A, p), approval(B, f));
        expectOp(op, hash, !wrongDomain && signedHash == hash, false);
    }

    // Only proposal ids must ascend, and a final signer who also approved the proposal contributes once.
    function check_weight(uint8 x, uint8 y, uint8 z, bool reverse, bool repeat) public {
        uint24 a = uint24(x) + 1;
        uint24 b = uint24(y) + 1;
        uint24 t = uint24(z) + 1;
        vm.assume(t <= a + b); // Reachable installed configuration.
        PackedUserOperation memory op = operation(0, 0);
        (bytes32 p, bytes32 f) = leaves(op, 0, install(a, b, t));
        uint8 first = reverse ? B : A;
        op.signature = bytes.concat(approval(first, p), approval(repeat ? first : (reverse ? A : B), f));
        expectOp(op, 0, !repeat || (reverse ? b : a) >= t, false);
    }

    // Duplicate or descending proposals revert even when a valid final signer reaches threshold.
    function check_order(bool reverse, bool duplicate) public {
        PackedUserOperation memory op = operation(0, 0);
        (bytes32 p, bytes32 f) = leaves(op, 0, install(1, 1, 1));
        uint8 first = reverse ? B : A;
        op.signature =
            bytes.concat(approval(first, p), approval(duplicate ? first : (reverse ? A : B), p), approval(A, f));
        expectOp(op, 0, true, duplicate || reverse);
    }

    function pair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a > b ? keccak256(abi.encodePacked(b, a)) : keccak256(abi.encodePacked(a, b));
    }

    // Both proofs must reach the signed roots, with sorted pairs and chain-independent root approvals.
    function check_batch(bytes32 hash, bytes32 left, bytes32 right, bool badProposal, bool badFinal, bool repeat)
        public
    {
        PackedUserOperation memory op = operation(0, 0);
        (bytes32 p, bytes32 f) = leaves(op, hash, install(1, 1, 2));
        bytes32 root = pair(f, right);
        bytes32 proposals = pair(p, left);
        bytes memory header = abi.encodePacked(
            hex"ff", root, hex"01", badFinal ? ~right : right, proposals, hex"01", badProposal ? ~left : left
        );
        p = typed(keccak256(abi.encode(keccak256("WeightedProposals(bytes32 root)"), proposals)), true);
        f = typed(keccak256(abi.encode(keccak256("WeightedUserOperations(bytes32 root)"), root)), true);
        op.signature = bytes.concat(header, approval(A, p), approval(repeat ? A : B, f));
        expectOp(op, hash, !badProposal && !badFinal && !repeat, false);
    }

    // Unknown, refused and code-less keys never authorize either a message or an operation.
    function check_refusal(bytes32 hash, bool missing, bool stranger, bool refused) public {
        bytes32 epoch = install(1, 1, 1);
        if (missing) vm.etch(VERIFIER, hex"");
        uint8 key = stranger ? C : A;
        bool valid = !missing && !stranger && !refused;
        bytes32 digest = message(hash, epoch);
        expectMessage(hash, approval(key, refused ? ~digest : digest), valid);
        PackedUserOperation memory op = operation(0, 0);
        (bytes32 p, bytes32 f) = leaves(op, hash, epoch);
        op.signature = approval(key, refused ? ~f : f);
        expectOp(op, hash, valid, false);
        op.signature = bytes.concat(approval(key, refused ? ~p : p), approval(B, f));
        expectOp(op, hash, valid, !valid);
    }

    // Even an otherwise sufficient message approval cannot carry a partial or unknown trailing record.
    function check_malformed(bytes32 hash, bytes1 kind, bytes2 length) public {
        bytes32 digest = message(hash, install(1, 1, 1));
        expectMessage(hash, abi.encodePacked(approval(A, digest), kind, length), false);
    }

    // Halmos treats ECRECOVER as uninterpreted. This checks recovery inputs and weight lookup.
    // Concrete Foundry tests in test/WeightedOwners/ cover signature validity.
    function check_wallet(bytes32 hash, bytes32 r, bytes32 s, uint8 recovery) public {
        bytes32 digest = message(hash, install(1, 2, 2));
        address recovered = ecrecover(digest, recovery, r, s);
        expectMessage(hash, abi.encodePacked(hex"00", r, s, recovery), recovered == id(B));
    }

    // Reinstalling the same bytes preserves approvals, while a changed salt invalidates both kinds.
    function check_reinstall(bytes32 original, bytes32 salt, bytes32 hash) public {
        bytes memory beforeData = config(1, 1, 1, original);
        callAs(ACCOUNT, abi.encodeCall(v.onInstall, (beforeData)), 0);
        bytes32 epoch = keccak256(beforeData);
        callAs(ACCOUNT, abi.encodeCall(v.onUninstall, ("")), 0);
        assert(installHash(ACCOUNT) == 0 && configurationHash(ACCOUNT) == 0);
        bytes memory data = config(1, 1, 1, salt);
        callAs(ACCOUNT, abi.encodeCall(v.onInstall, (data)), 0);
        expectMessage(hash, approval(A, message(hash, epoch)), salt == original);
        PackedUserOperation memory op = operation(0, 0);
        (, bytes32 f) = leaves(op, hash, epoch);
        op.signature = approval(A, f);
        expectOp(op, hash, salt == original, false);
    }

    // Threshold changes and weight increases retire old approvals even when the owner still has sufficient weight.
    function check_rekey(bytes32 hash, bool threshold, uint8 delta, bytes32 salt) public {
        bytes memory data = config(2, 1, 1, salt);
        callAs(ACCOUNT, abi.encodeCall(v.onInstall, (data)), 0);
        bytes32 epoch = keccak256(data);
        if (threshold) callAs(ACCOUNT, abi.encodeCall(v.setThreshold, (2)), 0);
        else callAs(ACCOUNT, abi.encodeCall(v.setWeight, (id(A), uint24(delta) + 1)), 0);
        bool preserved = !threshold && delta <= 1;
        expectMessage(hash, approval(A, message(hash, epoch)), preserved);
        PackedUserOperation memory op = operation(0, 0);
        (, bytes32 f) = leaves(op, hash, epoch);
        op.signature = approval(A, f);
        expectOp(op, hash, preserved, false);
    }

    // A correct final approval cannot redeem a proposal for a different nonce or call.
    function check_proposal(uint256 nonce, uint256 signedNonce, bytes32 data, bytes32 signedData, bytes32 hash) public {
        bytes32 epoch = install(1, 1, 2);
        PackedUserOperation memory op = operation(nonce, data);
        (bytes32 p,) = leaves(operation(signedNonce, signedData), hash, epoch);
        (, bytes32 f) = leaves(op, hash, epoch);
        op.signature = bytes.concat(approval(A, p), approval(B, f));
        expectOp(op, hash, true, nonce != signedNonce || data != signedData);
    }

    // One final approval can authorize a batch with both leaves as roots, but truncated proof headers fail.
    function check_singleBatch(bytes32 hash, uint8 count) public {
        PackedUserOperation memory op = operation(0, 0);
        (bytes32 p, bytes32 f) = leaves(op, hash, install(1, 1, 1));
        bytes32 digest = typed(keccak256(abi.encode(keccak256("WeightedUserOperations(bytes32 root)"), f)), true);
        op.signature = abi.encodePacked(hex"ff", f, hex"00", p, hex"00", approval(A, digest));
        expectOp(op, hash, true, false);
        op.signature = abi.encodePacked(hex"ff", f, count, p);
        expectOp(op, hash, false, false);
    }

    // Proposals ascend strictly. The final owner can be anywhere, including either proposal position, and counts once.
    function check_three(uint8 proposals, uint8 last, bool all) public {
        bytes32 epoch = install(2, 3, 5);
        callAs(ACCOUNT, abi.encodeCall(v.addOwner, (id(C), 4)), 0);
        if (all) {
            bytes memory change = abi.encodeCall(v.setThreshold, (9));
            callAs(ACCOUNT, change, 0);
            epoch = keccak256(abi.encode(epoch, keccak256(change)));
        }
        assert(installHash(ACCOUNT) == epoch);
        uint8 first = proposals == 0 ? A : C;
        uint8 second = proposals == 1 ? A : B;
        uint8 finalKey = last == 0 ? A : last == 1 ? B : C;
        PackedUserOperation memory op = operation(0, 0);
        (bytes32 p, bytes32 f) = leaves(op, 0, epoch);
        op.signature = bytes.concat(approval(first, p), approval(second, p), approval(finalKey, f));
        expectOp(op, 0, !all || (finalKey != first && finalKey != second), false);
    }

    // A message ends at the first sufficient prefix. All its signers must ascend strictly.
    function check_fullWidth(uint24 a, uint24 b, uint24 threshold, bytes32 hash) public {
        uint256 sum = uint256(a) + b;
        vm.assume(a > 0 && b > 0 && sum <= type(uint24).max); // Positive owners with a representable total.
        vm.assume(threshold > 0 && threshold <= sum); // Only reachable thresholds install.
        bytes32 epoch = install(a, b, threshold);
        bytes32 digest = message(hash, epoch);
        expectMessage(hash, approval(A, digest), uint256(a) >= threshold);
        expectMessage(
            hash, bytes.concat(approval(A, digest), approval(B, digest)), uint256(a) < threshold && sum >= threshold
        );
        PackedUserOperation memory op = operation(0, 0);
        (bytes32 p, bytes32 f) = leaves(op, hash, epoch);
        op.signature = bytes.concat(approval(B, p), approval(A, f));
        expectOp(op, hash, sum >= threshold, false);
        op.signature = bytes.concat(approval(B, p), approval(B, f));
        expectOp(op, hash, uint256(b) >= threshold, false);
    }

    function check_staleProposal(bytes32 hash, uint256 nonce) public {
        bytes32 epoch = install(1, 1, 1);
        PackedUserOperation memory op = operation(nonce, 0);
        (bytes32 p,) = leaves(op, hash, epoch);
        bytes memory change = abi.encodeCall(v.setThreshold, (2));
        callAs(ACCOUNT, change, 0);
        (, bytes32 f) = leaves(op, hash, keccak256(abi.encode(epoch, keccak256(change))));
        op.signature = bytes.concat(approval(A, p), approval(B, f));
        expectOp(op, hash, false, true);
    }

    function check_verifierFailure(bytes32 hash, bool reverts, bool short) public {
        bytes32 epoch = install(1, 1, 1);
        // Return the magic prefix with 4 or 64 bytes, or revert with the exact magic word.
        bytes memory end = reverts ? bytes(hex"60206000fd") : short ? bytes(hex"60046000f3") : bytes(hex"60406000f3");
        vm.etch(VERIFIER, bytes.concat(hex"63024ad31860e01b600052", end));
        expectMessage(hash, approval(A, message(hash, epoch)), false);
        PackedUserOperation memory op = operation(0, 0);
        (bytes32 p, bytes32 f) = leaves(op, hash, epoch);
        op.signature = approval(A, f);
        expectOp(op, hash, false, false);
        op.signature = bytes.concat(approval(A, p), approval(B, f));
        expectOp(op, hash, false, true);
    }

    function check_unlisted(bytes32 hash) public {
        bytes32 epoch = install(1, 1, 1);
        vm.etch(VERIFIER, type(WeightedValidatorUnlisted).runtimeCode);
        expectMessage(hash, approval(C, message(hash, epoch)), false);
        PackedUserOperation memory op = operation(0, 0);
        (bytes32 p, bytes32 f) = leaves(op, hash, epoch);
        op.signature = approval(C, f);
        expectOp(op, hash, false, false);
        op.signature = bytes.concat(approval(C, p), approval(B, f));
        expectOp(op, hash, false, true);
    }

    function check_unknownFirst(bytes32 hash) public {
        bytes32 epoch = install(1, 1, 1);
        bytes32 digest = message(hash, epoch);
        expectMessage(hash, bytes.concat(approval(C, digest), approval(B, digest)), false);
    }

    function check_truncated(bytes32 hash, bool signer) public {
        bytes32 epoch = install(1, 1, 1);
        bytes memory partialRecord = signer
            ? abi.encodePacked(hex"010015", VERIFIER)
            : abi.encodePacked(hex"010015", VERIFIER, A, hex"0021", A, bytes31(message(hash, epoch)));
        expectMessage(hash, bytes.concat(approval(B, message(hash, epoch)), partialRecord), false);
        PackedUserOperation memory op = operation(0, 0);
        (, bytes32 f) = leaves(op, hash, epoch);
        op.signature = bytes.concat(approval(B, f), partialRecord);
        expectOp(op, hash, false, false);
    }

    function check_lengths(bytes32 hash, bool longKey, bool longToken) public {
        address verifier = address(0xcafe);
        vm.etch(verifier, type(WeightedValidatorVariableVerifier).runtimeCode);
        bytes memory key = longKey ? abi.encode(bytes32("key"), bytes32("suffix")) : bytes(hex"1234");
        bytes memory signer = abi.encodePacked(verifier, key);
        address owner = address(uint160(uint256(keccak256(signer))));
        bytes32 epoch = install(1, 1, 2);
        callAs(ACCOUNT, abi.encodeCall(v.addOwner, (owner, 1)), 0);
        bytes32 digest = message(hash, epoch);
        bytes32 commitment = keccak256(abi.encodePacked(key, digest));
        bytes memory token = longToken ? abi.encode(commitment, digest) : abi.encode(commitment);
        bytes memory record = abi.encodePacked(hex"01", uint16(signer.length), signer, uint16(token.length), token);
        bytes memory other = approval(A, digest);
        expectMessage(hash, owner < id(A) ? bytes.concat(record, other) : bytes.concat(other, record), true);
    }

    // Depths (0,2) and (2,1). Each fault changes only one sibling or one signed root.
    function check_asymmetric(bool deepFinal, bool replayable, uint8 fault) public {
        PackedUserOperation memory op = operation(replayable ? uint256(0x40) << 248 : 0, 0);
        (bytes32 p, bytes32 f) = leaves(op, 0, install(1, 1, 2));
        bytes memory finalProof;
        bytes memory proposalProof;
        if (deepFinal) {
            (f, finalProof) = twoLevels(f, fault);
            bytes32 sibling = bytes32("proposal");
            p = pair(p, sibling);
            proposalProof = abi.encodePacked(p, hex"01", fault == 3 ? ~sibling : sibling);
        } else {
            finalProof = abi.encodePacked(f, hex"00");
            (p, proposalProof) = twoLevels(p, fault);
        }
        bytes32 signedP =
            typed(keccak256(abi.encode(keccak256("WeightedProposals(bytes32 root)"), fault == 4 ? ~p : p)), true);
        bytes32 signedF =
            typed(keccak256(abi.encode(keccak256("WeightedUserOperations(bytes32 root)"), fault == 5 ? ~f : f)), true);
        op.signature = bytes.concat(hex"ff", finalProof, proposalProof, approval(A, signedP), approval(B, signedF));
        bool corrupted = fault == 1 || fault == 2 || (deepFinal && fault == 3);
        expectOp(op, 0, !corrupted && fault != 4 && fault != 5, fault == 4);
    }

    function twoLevels(bytes32 leaf, uint8 fault) internal pure returns (bytes32 root, bytes memory proof) {
        bytes32 lower = bytes32("lower");
        bytes32 upper = bytes32("upper");
        root = pair(pair(leaf, lower), upper);
        proof = abi.encodePacked(root, hex"02", fault == 1 ? ~lower : lower, fault == 2 ? ~upper : upper);
    }
}
