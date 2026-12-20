// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC7579Account} from "src/interfaces/IERC7579Account.sol";
import {Test} from "forge-std/Test.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {DenySignaturePolicy} from "src/policies/DenySignaturePolicy.sol";

contract DenySignaturePolicySymbolic is Test {
    DenySignaturePolicy private policy;

    function setUp() public {
        policy = new DenySignaturePolicy();
    }

    /// Every operation passes, independently of its fields, account and permission.
    /// @custom:halmos --default-bytes-lengths 0,32
    function check_operation(address account, bytes32 id, PackedUserOperation calldata op) public {
        _operation(account, id, op);
    }

    function check_kernelExecution(address account, bytes32 id, address target, uint256 value, bytes4 selector) public {
        PackedUserOperation memory op;
        op.sender = account;
        op.callData = abi.encodeCall(IERC7579Account.execute, (bytes32(0), abi.encodePacked(target, value, selector)));
        assert(op.callData.length == 164);
        _operation(account, id, op);
    }

    function _operation(address account, bytes32 id, PackedUserOperation memory op) private {
        vm.prank(account);
        (bool ok, bytes memory result) = address(policy).call(abi.encodeCall(policy.checkUserOpPolicy, (id, op)));
        assertTrue(ok);
        assert(result.length == 32 && bytes32(result) == 0);
    }

    /// Every requester, digest and signature gets the ERC-1271 policy failure value.
    /// @custom:halmos --default-bytes-lengths 0,1,32,64,65
    function check_signature(address account, bytes32 id, address requester, bytes32 digest, bytes calldata sig)
        public
    {
        _signature(account, id, requester, digest, sig);
    }

    /// @custom:halmos --default-bytes-lengths 96
    function check_signature96(address account, bytes32 id, address requester, bytes32 digest, bytes calldata sig)
        public
    {
        _signature(account, id, requester, digest, sig);
    }

    /// @custom:halmos --default-bytes-lengths 128,256
    function check_longSignature(address account, bytes32 id, address requester, bytes32 digest, bytes calldata sig)
        public
    {
        _signature(account, id, requester, digest, sig);
    }

    /// @custom:halmos --default-bytes-lengths 0,1,32,65
    function check_lifecycle(
        address account,
        bytes32 id,
        address requester,
        bytes32 digest,
        bytes32 signature,
        bytes calldata configuration
    ) public {
        bytes memory data = bytes.concat(id, configuration);
        bytes memory sig = bytes.concat(signature);
        PackedUserOperation memory op;
        op.sender = account;

        _operation(account, id, op);
        _signature(account, id, requester, digest, sig);
        vm.prank(account);
        (bool installed,) = address(policy).call(abi.encodeCall(policy.onInstall, (data)));
        assertTrue(installed);
        _operation(account, id, op);
        _signature(account, id, requester, digest, sig);
        vm.prank(account);
        (bool removed,) = address(policy).call(abi.encodeCall(policy.onUninstall, (data)));
        assertTrue(removed);
        _operation(account, id, op);
        _signature(account, id, requester, digest, sig);
    }

    function _signature(address account, bytes32 id, address requester, bytes32 digest, bytes memory sig) private {
        vm.prank(account);
        (bool ok, bytes memory result) =
            address(policy).staticcall(abi.encodeCall(policy.checkSignaturePolicy, (id, requester, digest, sig)));
        assertTrue(ok);
        assert(result.length == 32 && uint256(bytes32(result)) == 1);
    }

    /// @custom:halmos --default-bytes-lengths 0,32
    function reach_operation(address account, bytes32 id, PackedUserOperation calldata op) public {
        check_operation(account, id, op);
        assert(false);
    }

    function reach_kernelExecution(address account, bytes32 id, address target, uint256 value, bytes4 selector) public {
        check_kernelExecution(account, id, target, value, selector);
        assert(false);
    }

    /// @custom:halmos --default-bytes-lengths 0,1,32,64,65
    function reach_signature(address account, bytes32 id, address requester, bytes32 digest, bytes calldata sig)
        public
    {
        check_signature(account, id, requester, digest, sig);
        assert(false);
    }

    /// @custom:halmos --default-bytes-lengths 96
    function reach_signature96(address account, bytes32 id, address requester, bytes32 digest, bytes calldata sig)
        public
    {
        check_signature96(account, id, requester, digest, sig);
        assert(false);
    }

    /// @custom:halmos --default-bytes-lengths 128,256
    function reach_longSignature(address account, bytes32 id, address requester, bytes32 digest, bytes calldata sig)
        public
    {
        check_longSignature(account, id, requester, digest, sig);
        assert(false);
    }

    /// @custom:halmos --default-bytes-lengths 0,1,32,65
    function reach_lifecycle(
        address account,
        bytes32 id,
        address requester,
        bytes32 digest,
        bytes32 signature,
        bytes calldata configuration
    ) public {
        check_lifecycle(account, id, requester, digest, signature, configuration);
        assert(false);
    }
}
