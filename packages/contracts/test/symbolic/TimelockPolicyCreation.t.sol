// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {TimelockPolicy} from "src/policies/TimelockPolicy.sol";
import {TimelockPolicyFixture} from "./TimelockPolicy.t.sol";

contract TimelockActiveEntryPoint {
    function getCurrentUserOpHash() external pure returns (bytes32) {
        return bytes32(uint256(1));
    }
}

/// @custom:halmos --storage-layout generic
contract TimelockPolicyCreationSymbolic is TimelockPolicyFixture {
    function operation(bytes memory data) internal returns (PackedUserOperation memory op) {
        vm.warp(100);
        install(abi.encode(10, 20, GUARDIAN, address(this)));
        op.sender = ACCOUNT;
        op.nonce = NONCE - 1;
        op.callData = creation(data, NONCE);
    }

    function commitment(bytes32 key, bytes32 id, address account, uint256 epoch) internal view {
        read(abi.encodeCall(policy.proposalCommitments, (getCurrentUserOpHash, key, id, account)), abi.encode(epoch));
    }

    function keyOf(bytes memory data, uint256 nonce) internal pure returns (bytes32) {
        return keccak256(abi.encode(ACCOUNT, keccak256(data), nonce));
    }

    // At an unused ID the zero epoch and empty commitment coincide even during an operation.
    function check_unusedPermission(bytes32 payload) public {
        vm.etch(policy.DEFAULT_ENTRYPOINT_V09(), type(TimelockActiveEntryPoint).runtimeCode);
        authorization(abi.encodeCall(policy.createProposal, (ID, abi.encode(payload), NONCE)), false);
    }

    function check_sponsoredCreation(bytes32 payload, uint64 gasLimit, bool sponsored) public {
        bytes memory data = abi.encode(payload);
        PackedUserOperation memory op = operation(data);
        op.initCode = abi.encodePacked(address(0xfac7), hex"deadbeef", payload);
        op.accountGasLimits = bytes32(uint256(300000) << 128 | gasLimit);
        op.preVerificationGas = 50000;
        op.gasFees = bytes32(uint256(1) << 128 | 3);
        op.signature = abi.encode(payload);
        if (sponsored) op.paymasterAndData = abi.encodePacked(address(0xbeef), uint128(50000), uint128(30000));
        uint256 result = validateOperation(ID, op);
        bytes32 key = keyOf(data, NONCE);
        read(abi.encodeCall(policy.computeUserOpKey, (ACCOUNT, data, NONCE)), abi.encode(key));
        read(abi.encodeCall(policy.getEntryPointUserOpHash, (ID, ACCOUNT, op)), abi.encode(getCurrentUserOpHash));
        assert(result == (sponsored ? 0 : 1));
        commitment(key, ID, ACCOUNT, sponsored ? 1 : 0);
        proposal(data, NONCE, TimelockPolicy.ProposalStatus.None, 0, 0, 0);
        bytes memory input = abi.encodeCall(policy.createProposal, (ID, data, NONCE));
        if (!sponsored) {
            missing(input);
            return;
        }
        authorization(input, true);
        callAs(ACCOUNT, input, "");
        commitment(key, ID, ACCOUNT, 0);
        missing(input);
        proposal(data, NONCE, TimelockPolicy.ProposalStatus.Pending, 110, 130, 1);
    }

    function check_marker(uint8 form) public {
        vm.assume(form < 4); // Bare, partially padded, fully padded, or followed by initialization data.
        bytes memory data = hex"1234";
        PackedUserOperation memory op = operation(data);
        if (form == 0) op.initCode = hex"7702";
        else if (form == 1) op.initCode = hex"770200";
        else if (form == 2) op.initCode = abi.encodePacked(bytes20(bytes2(0x7702)));
        else op.initCode = abi.encodePacked(bytes20(bytes2(0x7702)), hex"abcd");
        assert(validateOperation(ID, op) == 1);
        commitment(keyOf(data, NONCE), ID, ACCOUNT, 0);
        (bool ok, bytes memory reason) =
            address(policy).staticcall(abi.encodeCall(policy.getEntryPointUserOpHash, (ID, ACCOUNT, op)));
        assert(!ok && reason.length == 4 && bytes4(reason) == TimelockPolicy.UnsupportedCreationInitCode.selector);
    }

    function check_malformedCreation(uint8 field) public {
        vm.assume(field < 8); // Change one field of execute or its nested createProposal.
        bytes memory data = hex"1234";
        PackedUserOperation memory op = operation(data);
        if (field == 0) op.callData[67] = 0x60; // Execution offset.
        else if (field == 1) op.callData[99] = 0xf8; // Execution length.
        else if (field == 2) op.callData[119] ^= 0x01; // Target.
        else if (field == 3) op.callData[151] = 0x01; // Value.
        else if (field == 4) op.callData[4] = 0x01; // Batch.
        else if (field == 5) op.callData[5] = 0x01; // Try execution.
        else if (field == 6) op.callData[219] = 0x80; // Proposal offset.
        else op.callData[283] = 0x21; // Proposal length.
        uint256 result = validateOperation(ID, op);
        commitment(keyOf(data, NONCE), ID, ACCOUNT, 0);
        assert(result == 1);
        missing(abi.encodeCall(policy.createProposal, (ID, data, NONCE)));
    }

    function check_isolation(uint8 field, uint192 nonceKey) public {
        vm.assume(field < 3); // Vary only the wallet, policy id, or nonce key.
        vm.assume(nonceKey != NONCE >> 64); // Keep the sequence and change the upper key.
        bytes memory data = hex"1234";
        PackedUserOperation memory op = operation(data);
        address wallet = field == 0 ? address(0xb0b) : ACCOUNT;
        bytes32 id = field == 1 ? bytes32(bytes4(0xa1100002)) : ID;
        uint256 nonce = field == 2 ? uint256(nonceKey) << 64 | uint64(NONCE) : NONCE;
        if (field != 2) {
            callAs(wallet, abi.encodeCall(policy.onInstall, (abi.encode(id, 10, 20, address(0), address(this)))), "");
            callAs(
                GUARDIAN,
                abi.encodeCall(policy.cancelProposal, (id, wallet, data, nonce)),
                abi.encodeWithSelector(TimelockPolicy.OnlyAccount.selector)
            );
        }
        read(
            abi.encodeCall(policy.timelockConfig, (id, wallet)),
            abi.encode(10, 20, field == 2 ? GUARDIAN : address(0), true)
        );
        assert(validateOperation(ID, op) == 0);
        commitment(keyOf(data, NONCE), ID, ACCOUNT, 1);
        bytes32 key = keyOf(data, nonce);
        commitment(key, id, wallet, 0);
        bytes memory other = abi.encodeCall(policy.createProposal, (id, data, nonce));
        read(abi.encodeCall(policy.isProposalCreationAuthorized, (wallet, other)), abi.encode(bytes4(0)));
        callAs(wallet, other, abi.encodeWithSelector(TimelockPolicy.MissingProposalCommitment.selector));
        callAs(ACCOUNT, abi.encodeCall(policy.createProposal, (ID, data, NONCE)), "");
        read(
            abi.encodeCall(policy.proposals, (key, id, wallet)), abi.encode(TimelockPolicy.ProposalStatus.None, 0, 0, 0)
        );
        vm.warp(111);
        op.sender = wallet;
        op.callData = data;
        op.nonce = nonce;
        assert(validateOperation(id, op) == 1);
        proposal(data, NONCE, TimelockPolicy.ProposalStatus.Pending, 110, 130, 1);
    }
}
