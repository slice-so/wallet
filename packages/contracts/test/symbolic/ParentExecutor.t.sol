// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC7579Account} from "src/interfaces/IERC7579Account.sol";
import {IAccountExecute} from "src/interfaces/IAccountExecute.sol";
import {Execution} from "src/kernel-v3/src/types/Structs.sol";
import {Test} from "forge-std/Test.sol";
import {ParentExecutor, IExecutorAccount} from "src/executors/ParentExecutor.sol";

contract ParentExecutorChild is IExecutorAccount {
    bytes32 public received;

    function executeFromExecutor(bytes32 mode, bytes calldata data) external payable returns (bytes[] memory result) {
        received = keccak256(abi.encode(msg.sender, mode, data, msg.value));
        result = new bytes[](1);
        result[0] = data;
    }
}

contract ParentExecutorBatchChild is IExecutorAccount {
    error ChildFailed(bytes32 reason);

    function executeFromExecutor(bytes32 mode, bytes calldata data) external payable returns (bytes[] memory result) {
        if (mode == 0) revert ChildFailed(bytes32(data));
        result = new bytes[](3);
        result[0] = hex"01";
        result[1] = data;
        result[2] = hex"abcd";
    }
}

contract ParentExecutorSymbolic is Test {
    ParentExecutor private executor;
    ParentExecutorChild private child;
    address private constant PARENT = address(0x1234);

    function setUp() public {
        executor = new ParentExecutor();
        child = new ParentExecutorChild();
    }

    function _read(address target, bytes memory query) private view returns (bytes32) {
        (bool ok, bytes memory result) = target.staticcall(query);
        assertTrue(ok);
        assert(result.length == 32);
        return bytes32(result);
    }

    function _link(address account, address parent, uint256 generation, bytes memory expectedError) private {
        vm.prank(account);
        (bool ok, bytes memory result) =
            address(executor).call(abi.encodeCall(executor.onInstall, (abi.encode(parent, generation))));
        if (expectedError.length == 0) assertTrue(ok);
        else assertFalse(ok);
        assert(result.length == expectedError.length && keccak256(result) == keccak256(expectedError));
    }

    function _remove(address account) private {
        vm.prank(account);
        (bool ok,) = address(executor).call(abi.encodeCall(executor.onUninstall, ("")));
        assertTrue(ok);
    }

    function _state(address account, address parent, uint256 generation) private view {
        assert(
            _read(address(executor), abi.encodeCall(executor.isInitialized, (account)))
                == bytes32(uint256(parent == address(0) ? 0 : 1))
        );
        assert(
            _read(address(executor), abi.encodeCall(executor.parent, (account))) == bytes32(uint256(uint160(parent)))
        );
        assert(_read(address(executor), abi.encodeCall(executor.generation, (account))) == bytes32(generation));
    }

    function _stale(address account, uint256 generation) private pure returns (bytes memory) {
        return abi.encodeWithSelector(ParentExecutor.StaleLink.selector, account, generation);
    }

    function check_install(address parent, uint256 generation) public {
        address account = address(child);
        bytes memory expectedError;
        if (parent == address(0) || parent == account) {
            expectedError = abi.encodeWithSelector(ParentExecutor.InvalidParent.selector);
        } else if (generation != 0) {
            expectedError = _stale(account, 0);
        }
        _link(account, parent, generation, expectedError);
        _state(account, expectedError.length == 0 ? parent : address(0), 0);
    }

    /// Only the active parent can forward mode, data and value and receive the child's answer.
    /// @custom:halmos --default-bytes-lengths 0,52,56
    function check_execute(address caller, bytes32 mode, bytes calldata data, uint96 value) public {
        vm.assume(caller != address(0)); // A real caller cannot be the uninstalled sentinel.
        _exercise(caller, mode, data, value);
    }

    function check_transfer(address recipient, uint256 amount) public {
        bytes memory transfer = abi.encodeWithSignature("transfer(address,uint256)", recipient, amount);
        _exercise(PARENT, 0, abi.encodePacked(address(0xbeef), uint256(0), transfer), 0);
    }

    function check_payload100(bytes32 a, bytes32 b, bytes32 c) public {
        bytes memory data = abi.encodeWithSelector(bytes4(0x12345678), a, b, c);
        assert(data.length == 100);
        _exercise(PARENT, 0, data, 0);
    }

    function check_batch(uint256 value) public {
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution(PARENT, value, "");
        calls[1] = Execution(address(0xbeef), 0, hex"12345678");
        _exercise(PARENT, bytes32(bytes1(0x01)), abi.encode(calls), 0);
    }

    function check_wrapped(address target, uint256 value) public {
        bytes memory inner = abi.encodeCall(IERC7579Account.execute, (bytes32(0), abi.encodePacked(target, value)));
        _exercise(PARENT, 0, bytes.concat(IAccountExecute.executeUserOp.selector, inner), 0);
    }

    function check_batchResults(bytes32 payload) public {
        address account = address(new ParentExecutorBatchChild());
        _link(account, PARENT, 0, "");
        vm.prank(PARENT);
        (bool ok, bytes memory result) = address(executor)
            .call(abi.encodeCall(executor.execute, (account, bytes32(bytes1(0x01)), bytes.concat(payload))));
        assertTrue(ok);
        bytes[] memory expected = new bytes[](3);
        expected[0] = hex"01";
        expected[1] = bytes.concat(payload);
        expected[2] = hex"abcd";
        bytes memory encoded = abi.encode(expected);
        assert(result.length == encoded.length && keccak256(result) == keccak256(encoded));
    }

    function check_childRevert(bytes32 reason) public {
        address account = address(new ParentExecutorBatchChild());
        _link(account, PARENT, 0, "");
        vm.prank(PARENT);
        (bool ok, bytes memory result) =
            address(executor).call(abi.encodeCall(executor.execute, (account, bytes32(0), bytes.concat(reason))));
        assertFalse(ok);
        bytes memory expected = abi.encodeWithSelector(ParentExecutorBatchChild.ChildFailed.selector, reason);
        assert(result.length == expected.length && keccak256(result) == keccak256(expected));
    }

    function _exercise(address caller, bytes32 mode, bytes memory data, uint96 value) private {
        _denied(caller);
        _link(address(child), PARENT, 0, "");
        _forward(caller, mode, data, value, caller == PARENT);
        _remove(address(child));
        _denied(caller);
    }

    function _forward(address caller, bytes32 mode, bytes memory data, uint96 value, bool allowed) private {
        vm.deal(caller, value);
        vm.prank(caller);
        (bool ok, bytes memory result) =
            address(executor).call{value: value}(abi.encodeCall(executor.execute, (address(child), mode, data)));
        if (allowed) assertTrue(ok);
        else assertFalse(ok);
        bytes32 received = _read(address(child), abi.encodeCall(child.received, ()));
        if (allowed) {
            assert(received == keccak256(abi.encode(address(executor), mode, data, uint256(value))));
            bytes[] memory expected = new bytes[](1);
            expected[0] = data;
            assert(result.length == abi.encode(expected).length && keccak256(result) == keccak256(abi.encode(expected)));
        } else {
            assert(result.length == 4 && bytes4(result) == ParentExecutor.Unauthorized.selector);
            assert(received == 0);
        }
    }

    function _denied(address caller) private {
        vm.prank(caller);
        (bool ok, bytes memory result) =
            address(executor).call(abi.encodeCall(executor.execute, (address(child), bytes32(0), "")));
        assert(!ok && result.length == 4 && bytes4(result) == ParentExecutor.Unauthorized.selector);
    }

    /// Only removal changes a live link, and each new approval must name the derived generation.
    function check_generation(address replacement, uint256 proposed) public {
        address account = address(child);
        vm.prank(account);
        (bool ok, bytes memory result) = address(executor).call(abi.encodeCall(executor.onUninstall, ("")));
        assert(
            !ok && result.length == 36
                && keccak256(result)
                    == keccak256(abi.encodeWithSelector(ParentExecutor.NotInitialized.selector, account))
        );
        _link(account, PARENT, 0, "");
        _link(account, replacement, 0, abi.encodeWithSelector(ParentExecutor.AlreadyInitialized.selector, account));
        _state(account, PARENT, 0);
        _remove(account);
        uint96 next = _next(account, 0);
        _state(account, address(0), next);
        if (proposed != next) _link(account, PARENT, proposed, _stale(account, next));
        _link(account, PARENT, next, "");
        _remove(account);
        _state(account, address(0), _next(account, next));
    }

    function _next(address account, uint96 previous) private view returns (uint96) {
        return uint96(uint256(keccak256(abi.encode(block.chainid, account, previous))));
    }

    function check_crossGeneration() public {
        vm.chainId(8453);
        address a = address(child);
        address b = address(new ParentExecutorChild());
        _link(a, PARENT, 0, "");
        _link(b, PARENT, 0, "");
        _remove(a);
        _remove(b);
        uint96 ga = _next(a, 0);
        uint96 gb = _next(b, 0);
        assert(ga != 0 && gb != 0 && ga != gb);
        _state(a, address(0), ga);
        _state(b, address(0), gb);
        _link(a, PARENT, gb, _stale(a, ga));
        _link(b, PARENT, ga, _stale(b, gb));
        _link(a, b, gb, _stale(a, ga));
        _link(a, b, ga, "");
        _state(a, b, ga);
        _denied(PARENT);
        _forward(b, 0, abi.encodePacked(PARENT, uint256(0)), 0, true);
        _state(b, address(0), gb);
    }
}
