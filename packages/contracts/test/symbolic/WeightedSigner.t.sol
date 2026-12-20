// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SignerModel} from "./WeightedSignerModel.sol";
import {GuardianSignatures as Guardian} from "../WeightedOwners/GuardianSignatures.sol";
import {WeightedSigner} from "../../src/signers/WeightedSigner.sol";
import {PackedUserOperation} from "../../src/account-abstraction/interfaces/PackedUserOperation.sol";
import {Vm} from "forge-std/Vm.sol";

contract WeightedSignerUnlisted {
    fallback() external {
        Vm(address(uint160(uint256(keccak256("hevm cheat code"))))).assertTrue(false);
    }
}

/// @custom:halmos --loop 4
contract WeightedSignerSymbolic is SignerModel {
    WeightedSigner private module;
    bytes1 private constant A = 0x02;
    bytes1 private constant B = 0x01;
    bytes1 private constant C = 0x03;

    function setUp() public override {
        super.setUp();
        module = new WeightedSigner();
    }

    function member(bytes1 key) private pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(VERIFIER, key)))));
    }

    function approval(bytes1 key, bytes32 digest, bool signed) private pure returns (bytes memory) {
        return abi.encodePacked(hex"010015", VERIFIER, key, uint16(32), proofFor(key, digest, signed));
    }

    function pair(uint24 a, uint24 b) private pure returns (address[] memory ids, uint24[] memory weights) {
        ids = new address[](2);
        weights = new uint24[](2);
        ids[0] = member(A);
        ids[1] = member(B);
        weights[0] = a;
        weights[1] = b;
    }

    function single(bytes32 salt) private pure returns (bytes memory) {
        address[] memory ids = new address[](1);
        uint24[] memory weights = new uint24[](1);
        ids[0] = member(A);
        weights[0] = 1;
        return abi.encode(ids, weights, uint24(1), salt);
    }

    function install(bytes32 id, bytes memory data) private returns (bytes32) {
        lifecycle(ACCOUNT, address(module), abi.encodeCall(module.onInstall, (bytes.concat(id, data))));
        return keccak256(data);
    }

    function installPair(uint24 a, uint24 b, uint24 threshold) private returns (bytes32) {
        // Exactly the positive weights and thresholds that fit an installed pair.
        vm.assume(a > 0 && b > 0 && uint256(a) + b <= type(uint24).max);
        // The installed threshold must be reachable and nonzero.
        vm.assume(threshold > 0 && threshold <= a + b);
        (address[] memory ids, uint24[] memory weights) = pair(a, b);
        return install(ID, abi.encode(ids, weights, threshold, bytes32(0)));
    }

    function message(bytes32 id, bytes32 hash, bytes32 config) private view returns (bytes32) {
        return typed(
            address(module),
            keccak256("WeightedSigner"),
            keccak256(
                abi.encode(
                    keccak256("WeightedMessage(bytes32 id,bytes32 hash,bytes32 configurationHash)"), id, hash, config
                )
            ),
            true
        );
    }

    function expectMessage(bytes32 id, bytes32 hash, bytes memory sig, bool valid) private {
        expectCall(
            ACCOUNT,
            address(module),
            abi.encodeCall(module.checkSignature, (id, address(this), hash, sig)),
            abi.encode(valid ? bytes4(0x1626ba7e) : bytes4(0xffffffff))
        );
    }

    function expectBadProposal(PackedUserOperation memory op, bytes32 hash) private {
        vm.prank(ACCOUNT);
        (bool ok, bytes memory reason) =
            address(module).call(abi.encodeCall(module.checkUserOpSignature, (ID, op, hash)));
        assert(!ok && reason.length == 4 && bytes4(reason) == WeightedSigner.SignersNotSorted.selector);
    }

    /// The final signer must approve the full operation and contributes only once, even after a proposal.
    function check_operationPair(
        uint24 a,
        uint24 b,
        uint24 threshold,
        uint256 nonce,
        bytes4 calls,
        bytes32 hash,
        bool proposalSigned,
        bool finalSigned,
        bool repeat
    ) public {
        bytes32 config = installPair(a, b, threshold);
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.nonce = nonce;
        op.callData = abi.encodePacked(calls);
        {
            bytes32 proposal = Guardian.proposalDigest(address(module), ACCOUNT, ID, op.callData, nonce, config);
            bytes32 finalHash = Guardian.finalDigest(address(module), hash, config, Guardian.isReplayable(nonce));
            op.signature =
                bytes.concat(approval(A, proposal, proposalSigned), approval(repeat ? A : B, finalHash, finalSigned));
        }
        if (proposalSigned) expectOperation(op, hash, finalSigned && (!repeat || a >= threshold) ? 0 : 1);
        else expectBadProposal(op, hash);
    }

    /// A valid final signature cannot rescue a proposal for a different permission or configuration.
    function check_proposal(bytes4 permission, bytes32 salt, bytes32 installed, uint256 nonce, bytes32 hash) public {
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.nonce = nonce;
        (address[] memory ids, uint24[] memory weights) = pair(1, 1);
        bytes32 config = install(ID, abi.encode(ids, weights, uint24(2), installed));
        bytes32 signedConfig = keccak256(abi.encode(ids, weights, uint24(2), salt));
        bytes32 proposal =
            Guardian.proposalDigest(address(module), ACCOUNT, permission, op.callData, nonce, signedConfig);
        bytes32 finalHash = Guardian.finalDigest(address(module), hash, config, Guardian.isReplayable(nonce));
        op.signature = bytes.concat(approval(A, proposal, true), approval(B, finalHash, true));
        bool matches = permission == bytes4(ID) && salt == installed;
        if (matches) expectOperation(op, hash, 0);
        else expectBadProposal(op, hash);
    }

    function triple(uint24 threshold) private returns (bytes32) {
        address[] memory ids = new address[](3);
        uint24[] memory weights = new uint24[](3);
        ids[0] = member(A);
        ids[1] = member(B);
        ids[2] = member(C);
        weights[0] = weights[1] = weights[2] = 1;
        return install(ID, abi.encode(ids, weights, threshold, bytes32(0)));
    }

    function expectOperation(PackedUserOperation memory op, bytes32 hash, uint256 expected) private {
        expectCall(
            ACCOUNT, address(module), abi.encodeCall(module.checkUserOpSignature, (ID, op, hash)), abi.encode(expected)
        );
    }

    /// B < C < A. The final approver may lie before, between or after the proposal approvers.
    function check_operation(uint256 nonce, bytes32 hash, bytes4 calls, bool low, bool high) public {
        assert(member(B) < member(C) && member(C) < member(A));
        bytes32 config = triple(3);
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.nonce = nonce;
        op.callData = abi.encodeWithSelector(calls, ACCOUNT, nonce);
        bytes32 proposal = Guardian.proposalDigest(address(module), ACCOUNT, ID, op.callData, nonce, config);
        bytes32 finalHash = Guardian.finalDigest(address(module), hash, config, Guardian.isReplayable(nonce));
        bytes1 first = low ? C : B;
        bytes1 second = !low && high ? C : A;
        bytes1 last = low ? B : high ? A : C;
        bytes memory proposals = bytes.concat(approval(first, proposal, true), approval(second, proposal, true));
        op.signature = bytes.concat(proposals, approval(last, finalHash, true));
        expectOperation(op, hash, 0);
        op.signature = bytes.concat(proposals, approval(first, finalHash, true));
        expectOperation(op, hash, 1);
        op.signature = bytes.concat(proposals, approval(second, finalHash, true));
        expectOperation(op, hash, 1);
    }

    /// Proposal ids must strictly increase, while the final signer may repeat without adding weight.
    function check_order(uint256 nonce, bytes32 hash, bool reverse, bool duplicate, bool needsAll) public {
        bytes32 config = triple(needsAll ? 3 : 2);
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.nonce = nonce;
        bytes32 proposal = Guardian.proposalDigest(address(module), ACCOUNT, ID, op.callData, nonce, config);
        bytes32 finalHash = Guardian.finalDigest(address(module), hash, config, Guardian.isReplayable(nonce));
        bytes1 first = reverse ? B : A;
        bytes1 second = duplicate ? first : (reverse ? A : B);
        op.signature = bytes.concat(
            approval(first, proposal, true), approval(second, proposal, true), approval(A, finalHash, true)
        );
        if (member(first) < member(second)) expectOperation(op, hash, needsAll ? 1 : 0);
        else expectBadProposal(op, hash);
    }

    /// Message approvals must reach threshold exactly on the last distinct ascending signer.
    function check_message(
        bytes32 hash,
        uint24 a,
        uint24 b,
        uint24 threshold,
        bool signed,
        bool reverse,
        bool duplicate
    ) public {
        bytes32 digest = message(ID, hash, installPair(a, b, threshold));
        bytes1 first = reverse ? B : A;
        bytes1 second = duplicate ? first : (reverse ? A : B);
        bytes memory sig = approval(first, digest, signed);
        bool enough = (reverse ? b : a) >= threshold;
        expectMessage(ID, hash, sig, signed && enough);
        expectMessage(
            ID,
            hash,
            bytes.concat(sig, approval(second, digest, true)),
            signed && !enough && member(first) < member(second)
        );
    }

    /// Short, truncated or trailing bytes never authorize a message or cause a revert.
    /// @custom:halmos --array-lengths junk={0,1,2,3,25}
    function check_malformed(bytes32 hash, bytes calldata junk, bool truncated) public {
        bytes32 digest = message(ID, hash, install(ID, single(0)));
        expectMessage(ID, hash, junk, false);
        bytes memory sig =
            abi.encodePacked(hex"010015", VERIFIER, A, truncated ? uint16(33) : uint16(31), proofFor(A, digest, true));
        expectMessage(ID, hash, sig, false);
        expectMessage(ID, hash, bytes.concat(approval(A, digest, true), junk), junk.length == 0);
    }

    /// Reinstall preserves a message only for identical data and the same permission.
    function check_reinstall(bytes32 salt, bytes32 next, bytes4 permission, bytes32 hash) public {
        bytes memory sig = approval(A, message(ID, hash, install(ID, single(salt))), true);
        lifecycle(ACCOUNT, address(module), abi.encodeCall(module.onUninstall, (abi.encode(ID))));
        expectMessage(ID, hash, sig, false);
        install(permission, single(next));
        expectMessage(permission, hash, sig, salt == next && bytes32(permission) == ID);
    }

    /// Both stateless methods use the supplied weights, strict order and the raw digest.
    function check_stateless(
        bytes32 hash,
        uint24 a,
        uint24 b,
        uint24 threshold,
        bool signed,
        bool duplicate,
        address requester
    ) public {
        bytes memory data = pairData(a, b, threshold);
        bytes memory first = approval(A, hash, true);
        bytes memory second = approval(B, hash, true);
        stateless(hash, first, data, requester, threshold > 0 && a >= threshold);
        stateless(hash, second, data, requester, threshold > 0 && b >= threshold);
        stateless(hash, bytes.concat(first, approval(duplicate ? A : B, hash, signed)), data, requester, false);
        bool valid = signed && !duplicate && b > 0 && b < threshold && uint256(a) + b >= threshold;
        stateless(hash, bytes.concat(second, approval(duplicate ? B : A, hash, signed)), data, requester, valid);
    }

    /// Strict order applies to the whole stateless prefix, including the two approvals before A.
    function check_statelessPrefix(bytes32 hash, address requester) public {
        address[] memory ids = new address[](3);
        uint24[] memory weights = new uint24[](3);
        ids[0] = member(B);
        ids[1] = member(C);
        ids[2] = member(A);
        weights[0] = weights[1] = weights[2] = 1;
        bytes memory data = abi.encode(ids, weights, uint24(3));
        bytes memory b = approval(B, hash, true);
        bytes memory c = approval(C, hash, true);
        bytes memory a = approval(A, hash, true);
        stateless(hash, bytes.concat(b, c, a), data, requester, true);
        stateless(hash, bytes.concat(c, b, a), data, requester, false);
        stateless(hash, bytes.concat(b, b, a), data, requester, false);
    }

    function pairData(uint24 a, uint24 b, uint24 threshold) private pure returns (bytes memory) {
        (address[] memory ids, uint24[] memory weights) = pair(a, b);
        return abi.encode(ids, weights, threshold);
    }

    function stateless(bytes32 hash, bytes memory sig, bytes memory data, address requester, bool valid) private {
        expectCall(
            ACCOUNT,
            address(module),
            abi.encodeCall(module.validateSignatureWithData, (hash, sig, data)),
            abi.encode(valid)
        );
        expectCall(
            ACCOUNT,
            address(module),
            abi.encodeCall(module.validateSignatureWithDataWithSender, (requester, hash, sig, data)),
            abi.encode(valid)
        );
    }

    /// An unlisted verifier must never run, and a listed key without verifier code cannot authorize.
    function check_verifier(bytes32 hash, bool listed) public {
        if (!listed) vm.etch(VERIFIER, type(WeightedSignerUnlisted).runtimeCode);
        else vm.etch(VERIFIER, hex"");
        bytes1 key = listed ? A : C;
        bytes32 config = install(ID, single(0));
        expectMessage(ID, hash, approval(key, message(ID, hash, config), true), false);
        (address[] memory ids, uint24[] memory weights) = pair(1, 1);
        stateless(hash, approval(key, hash, true), abi.encode(ids, weights, uint24(1)), ACCOUNT, false);
    }

    /// An EOA counts exactly when recovery of the bound message returns the listed address.
    function check_wallet(bytes32 hash, bytes32 r, bytes32 s, uint8 v) public {
        address wallet = address(0xccdd);
        address[] memory ids = new address[](1);
        uint24[] memory weights = new uint24[](1);
        ids[0] = wallet;
        weights[0] = 1;
        bytes32 config = install(ID, abi.encode(ids, weights, uint24(1), bytes32(0)));
        bytes memory sig = abi.encodePacked(hex"00", r, s, v);
        bool valid = ecrecover(message(ID, hash, config), v, r, s) == wallet;
        expectMessage(ID, hash, sig, valid);
    }

    /// One byte on either side of the full EOA approval must fail even for a listed wallet.
    function check_walletLength(bytes32 hash, bytes32 r, bytes32 s) public {
        (address[] memory ids, uint24[] memory weights) = pair(1, 2);
        ids[0] = address(0xccdd);
        bytes32 digest = message(ID, hash, install(ID, abi.encode(ids, weights, uint24(1), bytes32(0))));
        bytes memory short = abi.encodePacked(hex"00", r, s);
        bytes memory whole = bytes.concat(short, hex"1b");
        expectMessage(ID, hash, short, false);
        // A wallet approval counts for whichever listed member it recovers.
        address recovered = ecrecover(digest, 27, r, s);
        expectMessage(ID, hash, whole, recovered == ids[0] || recovered == ids[1]);
        expectMessage(ID, hash, bytes.concat(whole, hex"00"), false);
    }

    function check_keyLength(bytes32 hash) public {
        bytes32 digest = message(ID, hash, install(ID, single(0)));
        bytes memory header = abi.encodePacked(hex"010015", VERIFIER, A);
        bytes32 proof = proofFor(A, digest, true);
        expectMessage(ID, hash, abi.encodePacked(hex"010014", VERIFIER, uint16(32), proof), false);
        expectMessage(ID, hash, abi.encodePacked(hex"010016", VERIFIER, A, uint16(32), proof), false);
        expectMessage(ID, hash, header, false);
        expectMessage(ID, hash, bytes.concat(header, hex"00"), false);
        expectMessage(ID, hash, bytes.concat(header, hex"0000"), false);
        expectMessage(ID, hash, bytes.concat(header, hex"0020", bytes31(proof)), false);
        expectMessage(ID, hash, bytes.concat(header, hex"0020", proof), true);
    }

    /// The same approvals over the installed digest must agree with both stateless methods.
    function check_secondVerifier(bytes32 hash, bool signed, bool reverse) public {
        (address[] memory ids, uint24[] memory weights) = pair(1, 2);
        ids[1] = address(uint160(uint256(keccak256(abi.encodePacked(SECOND, C)))));
        assert(ids[1] < ids[0]);
        bytes32 digest = message(ID, hash, install(ID, abi.encode(ids, weights, uint24(3), bytes32(0))));
        bytes memory echo = abi.encodePacked(hex"010015", SECOND, C, uint16(33), signed ? C : ~C, digest);
        bytes memory key = approval(A, digest, true);
        bytes memory sig = reverse ? bytes.concat(key, echo) : bytes.concat(echo, key);
        expectMessage(ID, hash, sig, signed && !reverse);
        stateless(digest, sig, abi.encode(ids, weights, uint24(3)), OTHER, signed && !reverse);
    }

    function check_mixed(bytes32 hash, bytes32 r, bytes32 s, bool reverse) public {
        (address[] memory ids, uint24[] memory weights) = pair(1, 2);
        ids[1] = address(0xccdd);
        bytes32 digest = message(ID, hash, install(ID, abi.encode(ids, weights, uint24(3), bytes32(0))));
        bytes memory wallet = abi.encodePacked(hex"00", r, s, hex"1b");
        bytes memory key = approval(A, digest, true);
        bytes memory sig = reverse ? bytes.concat(key, wallet) : bytes.concat(wallet, key);
        bool valid = !reverse && ecrecover(digest, 27, r, s) == ids[1];
        expectMessage(ID, hash, sig, valid);
        stateless(digest, sig, abi.encode(ids, weights, uint24(3)), OTHER, valid);
    }

    function check_badVerifier(bytes32 hash, bool reverts) public {
        // Revert or return only the four magic bytes instead of a full ABI word.
        if (reverts) vm.etch(VERIFIER, hex"60006000fd");
        else vm.etch(VERIFIER, hex"63024ad3186000526004601cf3");
        bytes32 digest = message(ID, hash, installPair(1, 2, 1));
        bytes memory sig = approval(A, digest, true);
        expectMessage(ID, hash, sig, false);
        stateless(digest, sig, pairData(1, 2, 1), OTHER, false);
    }

    /// The final approval alone needs a current configuration, its exact digest and a listed key.
    function check_final(bytes32 hash, bytes32 salt, bytes32 next, bool listed, bool signed) public {
        bytes32 config = install(ID, single(salt));
        PackedUserOperation memory op;
        op.sender = ACCOUNT;
        op.signature = approval(listed ? A : B, Guardian.finalDigest(address(module), hash, config, false), signed);
        lifecycle(ACCOUNT, address(module), abi.encodeCall(module.onUninstall, (abi.encode(ID))));
        expectOperation(op, hash, 1);
        install(ID, single(next));
        expectOperation(op, hash, listed && signed && salt == next ? 0 : 1);
    }

    /// Installation refuses every nonzero permission suffix.
    function check_id(bytes32 id) public {
        bytes memory input = abi.encodeCall(module.onInstall, (bytes.concat(id, single(0))));
        if (id == bytes32(bytes4(id))) {
            lifecycle(ACCOUNT, address(module), input);
            return;
        }
        vm.prank(ACCOUNT);
        (bool ok, bytes memory reason) = address(module).call(input);
        assert(
            !ok && reason.length == 36
                && keccak256(reason)
                    == keccak256(abi.encodeWithSelector(WeightedSigner.InvalidPermissionId.selector, id))
        );
    }

    /// A second account installing and removing the same permission cannot change the first account's records.
    function check_isolation(bytes32 hash, bytes32 other) public {
        bytes32 config = installPair(1, 2, 3);
        lifecycle(OTHER, address(module), abi.encodeCall(module.onInstall, (bytes.concat(ID, single(other)))));
        expectPair(hash, config);
        lifecycle(OTHER, address(module), abi.encodeCall(module.onUninstall, (abi.encode(ID))));
        expectPair(hash, config);
    }

    function expectPair(bytes32 hash, bytes32 config) private {
        expectCall(
            ACCOUNT, address(module), abi.encodeCall(module.configurationHash, (ID, ACCOUNT)), abi.encode(config)
        );
        expectCall(
            ACCOUNT, address(module), abi.encodeCall(module.weightedStorage, (ID, ACCOUNT)), abi.encode(3, 3, member(B))
        );
        expectCall(
            ACCOUNT, address(module), abi.encodeCall(module.signers, (member(B), ID, ACCOUNT)), abi.encode(2, member(A))
        );
        expectCall(
            ACCOUNT, address(module), abi.encodeCall(module.signers, (member(A), ID, ACCOUNT)), abi.encode(1, ACCOUNT)
        );
        bytes32 digest = message(ID, hash, config);
        expectMessage(ID, hash, approval(A, digest, true), false);
        expectMessage(ID, hash, bytes.concat(approval(B, digest, true), approval(A, digest, true)), true);
    }
}
