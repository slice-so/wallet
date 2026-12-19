// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {
    ScopedCallPolicy,
    Permission,
    ParamRule,
    ParamCondition,
    CallType,
    Status
} from "src/policies/ScopedCallPolicy.sol";
import {IERC7579Account} from "src/interfaces/IERC7579Account.sol";
import {IAccountExecute} from "src/interfaces/IAccountExecute.sol";
import {Execution} from "src/kernel-v3/src/types/Structs.sol";

abstract contract ScopedCallPolicyFixture is Test {
    ScopedCallPolicy internal policy;
    address internal constant ACCOUNT = address(0xaaaa);
    address internal constant TARGET = address(0xbbbb);
    bytes4 internal constant SELECTOR = 0x12345678;
    bytes32 internal constant ID = bytes32(bytes4(0x11223344));

    function setUp() public {
        policy = new ScopedCallPolicy();
    }

    function _plain(address target, bytes4 selector) internal pure returns (Permission memory) {
        return Permission(CallType.wrap(0), target, selector, 0, new ParamRule[](0));
    }

    function _one(address target, bytes4 selector) internal pure returns (Permission[] memory rules) {
        rules = new Permission[](1);
        rules[0] = _plain(target, selector);
    }

    bytes4 internal constant BARE_REVERT = 0xffffffff;

    function _install(address account, bytes32 id, Permission[] memory rules) internal {
        _expectInstall(account, id, rules, true, "");
    }

    function _expectInstall(address account, bytes32 id, Permission[] memory rules, bool success, bytes memory expected)
        internal
    {
        vm.prank(account);
        (bool ok, bytes memory result) =
            address(policy).call(abi.encodeCall(policy.onInstall, (bytes.concat(id, abi.encode(rules)))));
        assert(ok == success);
        assert(result.length == expected.length && keccak256(result) == keccak256(expected));
    }

    function _execute(bytes32 mode, bytes memory data, bool hooked) internal pure returns (bytes memory) {
        bytes memory callData = abi.encodeCall(IERC7579Account.execute, (mode, data));
        return hooked ? bytes.concat(IAccountExecute.executeUserOp.selector, callData) : callData;
    }

    function _expectOp(address account, bytes32 id, bytes memory callData, bytes4 expectedError) internal {
        PackedUserOperation memory op;
        op.sender = account;
        op.callData = callData;
        vm.prank(account);
        (bool ok, bytes memory result) = address(policy).call(abi.encodeCall(policy.checkUserOpPolicy, (id, op)));
        if (expectedError == 0) {
            assert(ok);
            assert(result.length == 32 && bytes32(result) == 0);
        } else {
            assert(!ok);
            if (expectedError == BARE_REVERT) assert(result.length == 0);
            else assert(result.length == 4 && bytes4(result) == expectedError);
        }
    }

    function _single(address target, uint256 value, bytes memory data, bool hooked, bytes4 expectedError) internal {
        _expectOp(ACCOUNT, ID, _execute(0, abi.encodePacked(target, value, data), hooked), expectedError);
    }

    function _valueError(uint256 value, uint256 limit) internal pure returns (bytes4) {
        return value > limit ? ScopedCallPolicy.CallViolatesValueRule.selector : bytes4(0);
    }
}

/// @custom:halmos --storage-layout generic --solver-timeout-branching 50 --loop 4
contract ScopedCallPolicySymbolic is ScopedCallPolicyFixture {
    /// The two packed selectors and the separate plain rule authorize exactly their own calls.
    function check_packed(address target, bytes4 selector, uint256 value, bool hooked) public {
        Permission[] memory rules = new Permission[](3);
        rules[0] = _plain(TARGET, SELECTOR);
        rules[1] = _plain(TARGET, 0xdeadbeef);
        rules[2] = _plain(address(0xcccc), 0x87654321);
        _install(ACCOUNT, ID, rules);
        bool matchRule = (target == TARGET && (selector == SELECTOR || selector == 0xdeadbeef))
            || (target == address(0xcccc) && selector == 0x87654321);
        bytes4 expectedError = target == ACCOUNT
            ? ScopedCallPolicy.AccountTargetNotAllowed.selector
            : !matchRule ? ScopedCallPolicy.InvalidCallData.selector : _valueError(value, 0);
        _single(target, value, abi.encodePacked(selector), hooked, expectedError);
    }

    /// A batch passes only if both calls independently satisfy the same installed rule.
    /// @custom:halmos --loop 3
    function check_batch(address first, bytes4 second, uint256 a, uint256 b, bool hooked, bytes1 executionType) public {
        Permission[] memory rules = _one(TARGET, SELECTOR);
        rules[0].valueLimit = 17;
        _install(ACCOUNT, ID, rules);
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution(first, a, abi.encodePacked(SELECTOR));
        calls[1] = Execution(TARGET, b, abi.encodePacked(second));
        bytes32 mode = bytes32(bytes2(0x0100) | (bytes2(executionType) >> 8));
        bytes4 expectedError;
        if (executionType > 0x01) expectedError = ScopedCallPolicy.InvalidCallType.selector;
        else if (first == ACCOUNT) expectedError = ScopedCallPolicy.AccountTargetNotAllowed.selector;
        else if (first != TARGET) expectedError = ScopedCallPolicy.InvalidCallData.selector;
        else if (a > 17) expectedError = ScopedCallPolicy.CallViolatesValueRule.selector;
        else if (second != SELECTOR) expectedError = ScopedCallPolicy.InvalidCallData.selector;
        else expectedError = _valueError(b, 17);
        _expectOp(ACCOUNT, ID, _execute(mode, abi.encode(calls), hooked), expectedError);
    }

    /// Wildcards exclude self, delegatecall, unknown call or execution types and reserved mode bits.
    function check_mode(address target, bytes32 mode, bool hooked) public {
        _install(ACCOUNT, ID, _one(address(0), SELECTOR));
        // A batch has its own ABI and is checked separately.
        if (mode[0] == 0x01) return;
        bytes4 expectedError;
        if (mode != bytes32(bytes2(mode)) || mode[1] > 0x01) expectedError = ScopedCallPolicy.InvalidCallType.selector;
        else if (mode[0] == 0xff) expectedError = ScopedCallPolicy.DelegateCallNotAllowed.selector;
        else if (mode[0] != 0) expectedError = ScopedCallPolicy.InvalidCallType.selector;
        else if (target == ACCOUNT) expectedError = ScopedCallPolicy.AccountTargetNotAllowed.selector;
        _expectOp(ACCOUNT, ID, _execute(mode, abi.encodePacked(target, uint256(0), SELECTOR), hooked), expectedError);
    }

    /// Only single-call rules for targets other than the account can be installed.
    function check_ruleType(address target, bytes1 kind) public {
        Permission[] memory rules = _one(target, SELECTOR);
        rules[0].callType = CallType.wrap(kind);
        bytes4 expectedError;
        if (kind == 0xff) expectedError = ScopedCallPolicy.DelegateCallNotAllowed.selector;
        else if (kind != 0) expectedError = ScopedCallPolicy.InvalidCallType.selector;
        else if (target == ACCOUNT) expectedError = ScopedCallPolicy.AccountTargetNotAllowed.selector;
        if (expectedError == 0) _install(ACCOUNT, ID, rules);
        else _expectInstall(ACCOUNT, ID, rules, false, abi.encodePacked(expectedError));
    }

    /// Selector zero accepts only an empty payload, even when nonempty data starts with zero.
    /// @custom:halmos --default-bytes-lengths 0,1,2,3,4,36
    function check_empty(bytes calldata data, uint256 value) public {
        Permission[] memory rules = _one(TARGET, 0);
        rules[0].valueLimit = 5;
        _install(ACCOUNT, ID, rules);
        _single(
            TARGET,
            value,
            data,
            false,
            data.length == 0 ? _valueError(value, 5) : ScopedCallPolicy.InvalidCallData.selector
        );
    }

    function _params(uint256 count) internal pure returns (Permission[] memory rules) {
        rules = _one(TARGET, SELECTOR);
        rules[0].rules = new ParamRule[](1);
        rules[0].rules[0] = ParamRule(ParamCondition.ONE_OF, 0, new bytes32[](count));
    }

    /// The six comparisons on the first argument and membership on the second must both hold.
    /// @custom:halmos --loop 16 --solver-timeout-branching 1
    function check_parameters(uint8 comparison, uint256 x, uint256 bound, bytes32 y, uint256 value, uint256 limit)
        public
    {
        vm.assume(comparison < 6); // ONE_OF is the second condition. The other six take one operand each.
        Permission[] memory rules = _one(TARGET, SELECTOR);
        ParamRule[] memory params = new ParamRule[](2);
        params[0] = ParamRule(ParamCondition(comparison), 0, new bytes32[](1));
        params[0].params[0] = bytes32(bound);
        params[1] = ParamRule(ParamCondition.ONE_OF, 32, new bytes32[](2));
        params[1].params[0] = bytes32(uint256(7));
        params[1].params[1] = bytes32(uint256(11));
        rules[0].rules = params;
        rules[0].valueLimit = limit;
        _install(ACCOUNT, ID, rules);

        bool matches = _matches(comparison, x, bound) && (uint256(y) == 7 || uint256(y) == 11);
        bytes4 expectedError = _valueError(value, limit);
        if (expectedError == 0 && !matches) expectedError = ScopedCallPolicy.CallViolatesParamRule.selector;
        _single(TARGET, value, abi.encodePacked(SELECTOR, x, y), false, expectedError);
    }

    /// ONE_OF with 119 operands fits 127 words, while one more operand exceeds the limit.
    /// @custom:halmos --loop 128
    function check_size(bool extra, bytes32 operand) public {
        Permission[] memory rules = _params(extra ? 120 : 119);
        rules[0].rules[0].params[0] = operand;
        rules[0].rules[0].params[118] = bytes32(uint256(1));
        if (extra) {
            _expectInstall(
                ACCOUNT, ID, rules, false, abi.encodeWithSelector(ScopedCallPolicy.PermissionTooLarge.selector)
            );
        } else {
            _install(ACCOUNT, ID, rules);
            _readBack(ACCOUNT, rules[0]);
        }
    }

    /// A live permission cannot be replaced, and removal permanently disables calls and signatures.
    function check_lifecycle(bytes32 id, bytes4 other, bytes32 digest) public {
        _install(ACCOUNT, id, _one(TARGET, SELECTOR));
        _expectInstall(ACCOUNT, id, _one(TARGET, other), false, "");
        bytes memory callData = _execute(0, abi.encodePacked(TARGET, uint256(0), SELECTOR), false);
        _expectOp(ACCOUNT, id, callData, 0);
        bytes memory signature = abi.encodeCall(policy.checkSignaturePolicy, (id, TARGET, digest, ""));
        vm.prank(ACCOUNT);
        (bool live, bytes memory result) = address(policy).staticcall(signature);
        assert(live && result.length == 32 && bytes32(result) == 0);
        vm.prank(ACCOUNT);
        (bool removed, bytes memory output) =
            address(policy).call(abi.encodeCall(policy.onUninstall, (bytes.concat(id))));
        assert(removed && output.length == 0);
        (bool ok, bytes memory state) = address(policy).staticcall(abi.encodeCall(policy.status, (id, ACCOUNT)));
        assert(ok && state.length == 32 && uint256(bytes32(state)) == uint256(Status.Deprecated));
        _expectInstall(ACCOUNT, id, _one(TARGET, other), false, "");
        _expectOp(ACCOUNT, id, callData, BARE_REVERT);
        vm.prank(ACCOUNT);
        (bool deprecated, bytes memory reason) = address(policy).staticcall(signature);
        assert(!deprecated && reason.length == 0);
    }

    /// Other live accounts and IDs with their own rules cannot borrow this permission's call.
    function check_isolation(bool otherAccount, bool otherId, uint256 value) public {
        address account = otherAccount ? address(0xdddd) : ACCOUNT;
        bytes32 id = otherId ? bytes32(bytes4(0x99887766)) : ID;
        Permission[] memory rules = _one(TARGET, SELECTOR);
        rules[0].valueLimit = 1;
        _install(ACCOUNT, ID, rules);
        if (otherAccount || otherId) _install(account, id, _one(TARGET, 0xdeadbeef));
        bytes memory callData = _execute(0, abi.encodePacked(TARGET, value, SELECTOR), false);
        _expectOp(
            account,
            id,
            callData,
            otherAccount || otherId ? ScopedCallPolicy.InvalidCallData.selector : _valueError(value, 1)
        );
        _expectOp(ACCOUNT, ID, callData, _valueError(value, 1));
    }

    /// An execution ending one byte before its advertised payload cannot use adjacent ABI padding.
    function check_truncated(bool hooked, bool batch, uint256 value) public {
        Permission[] memory rules = _one(TARGET, 0x12345600);
        rules[0].valueLimit = type(uint256).max;
        _install(ACCOUNT, ID, rules);
        bytes memory data = abi.encodePacked(TARGET, value, bytes4(0x12345600));
        bytes memory callData;
        if (batch) {
            Execution[] memory calls = new Execution[](1);
            calls[0] = Execution(TARGET, value, hex"12345600");
            data = abi.encode(calls);
            assembly {
                mstore(data, sub(mload(data), 29))
            }
            callData = _execute(bytes32(bytes1(0x01)), data, hooked);
        } else {
            callData = _execute(0, data, hooked);
            assembly {
                mstore(callData, sub(mload(callData), 9))
            }
        }
        _expectOp(ACCOUNT, ID, callData, batch ? bytes4(keccak256("DecodingError()")) : BARE_REVERT);
    }

    /// Missing argument bytes cannot be supplied by padding even when the expected word ends in zero.
    function check_shortArgument(bytes31 prefix, bool hooked) public {
        Permission[] memory rules = _params(1);
        rules[0].rules[0].params[0] = bytes32(prefix);
        _install(ACCOUNT, ID, rules);
        _single(TARGET, 0, abi.encodePacked(SELECTOR, prefix), hooked, BARE_REVERT);
    }

    function _matches(uint8 comparison, uint256 x, uint256 bound) internal pure returns (bool) {
        if (comparison == 0) return x == bound;
        if (comparison == 1) return x > bound;
        if (comparison == 2) return x < bound;
        if (comparison == 3) return x >= bound;
        if (comparison == 4) return x <= bound;
        return x != bound;
    }

    /// The delegatecall encoding is refused even for a selector allowed at every target.
    function check_delegate(address target, bool hooked, bool tryMode) public {
        _install(ACCOUNT, ID, _one(address(0), SELECTOR));
        bytes32 mode = tryMode ? bytes32(bytes2(0xff01)) : bytes32(bytes2(0xff00));
        _expectOp(
            ACCOUNT,
            ID,
            _execute(mode, abi.encodePacked(target, SELECTOR), hooked),
            ScopedCallPolicy.DelegateCallNotAllowed.selector
        );
    }

    /// A target-specific rule takes precedence over a more permissive wildcard.
    function check_specific(bool specific, uint256 value) public {
        address target = specific ? TARGET : address(0xcccc);
        Permission[] memory rules = new Permission[](2);
        rules[0] = _plain(address(0), SELECTOR);
        rules[0].valueLimit = 12;
        rules[1] = _plain(TARGET, SELECTOR);
        _install(ACCOUNT, ID, rules);
        _single(target, value, abi.encodePacked(SELECTOR), false, _valueError(value, specific ? 0 : 12));
    }

    /// Duplicate selector keys are rejected whether the first rule is packed or stored separately.
    function check_duplicate(bool duplicate, uint256 limit) public {
        Permission[] memory rules = new Permission[](2);
        rules[0] = _plain(TARGET, SELECTOR);
        rules[0].valueLimit = limit;
        rules[1] = _plain(TARGET, duplicate ? SELECTOR : bytes4(0xdeadbeef));
        if (duplicate) {
            _expectInstall(
                ACCOUNT, ID, rules, false, abi.encodeWithSignature("Error(string)", "duplicate permissionHash")
            );
        } else {
            _install(ACCOUNT, ID, rules);
        }
    }

    function _encoded(address account, bytes1 kind, address target, bytes4 selector, bytes memory expected)
        private
        view
    {
        bytes32 key = keccak256(abi.encodePacked(kind, target, selector));
        (bool ok, bytes memory result) =
            address(policy).staticcall(abi.encodeCall(policy.encodedPermissions, (ID, key, account)));
        assert(ok);
        bytes memory output = abi.encode(expected);
        assert(result.length == output.length && keccak256(result) == keccak256(output));
    }

    function _readBack(address account, Permission memory rule) private view {
        _encoded(account, 0, rule.target, rule.selector, abi.encode(rule.valueLimit, rule.rules));
    }

    function check_plainOrder(bool swap, bool interleave) public {
        address first = swap ? address(0xcccc) : TARGET;
        address other = swap ? TARGET : address(0xcccc);
        Permission[] memory rules = new Permission[](4);
        rules[0] = _plain(first, SELECTOR);
        rules[interleave ? 1 : 2] = _plain(other, SELECTOR);
        rules[interleave ? 2 : 1] = _plain(first, 0xdeadbeef);
        rules[3] = _plain(first, 0xabcdef01);
        _install(ACCOUNT, ID, rules);
        for (uint256 i; i < rules.length; ++i) {
            _readBack(ACCOUNT, rules[i]);
        }
        _single(first, 0, hex"abcdef01", false, 0);
        _encoded(ACCOUNT, 0, other, 0xdeadbeef, "");
        _encoded(ACCOUNT, 0, first, 0, "");
        _encoded(ACCOUNT, 0x01, first, SELECTOR, "");
        _encoded(ACCOUNT, 0xff, first, 0xabcdef01, "");
    }

    /// The same key can be plain for one account and value-limited for another.
    function check_accountRules(uint128 limit) public {
        address other = address(0xdddd);
        Permission[] memory a = new Permission[](3);
        a[0] = _plain(TARGET, SELECTOR);
        a[1] = _plain(TARGET, 0xdeadbeef);
        a[2] = _plain(TARGET, 0xabcdef01);
        Permission[] memory b = _one(TARGET, 0xabcdef01);
        b[0].valueLimit = uint256(limit) + 1;
        _install(ACCOUNT, ID, a);
        _install(other, ID, b);
        for (uint256 i; i < a.length; ++i) {
            _readBack(ACCOUNT, a[i]);
        }
        _readBack(other, b[0]);
        _encoded(other, 0, TARGET, SELECTOR, "");
    }

    /// @custom:halmos --loop 10
    function check_offsets(uint8 choice, bytes32 word, bytes32 expected) public {
        uint64 offset = choice == 0 ? 1 : choice == 1 ? 31 : choice == 2 ? 33 : 64;
        Permission[] memory rules = _params(1);
        rules[0].rules[0].offset = offset;
        rules[0].rules[0].params[0] = expected;
        _install(ACCOUNT, ID, rules);
        bytes memory data = abi.encodePacked(SELECTOR, new bytes(offset), word);
        _single(TARGET, 0, data, false, word == expected ? bytes4(0) : ScopedCallPolicy.CallViolatesParamRule.selector);
    }

    /// @custom:halmos --loop 10
    function check_pastEnd(bytes32 word) public {
        Permission[] memory rules = _params(1);
        rules[0].rules[0].offset = 64;
        _install(ACCOUNT, ID, rules);
        _single(TARGET, 0, abi.encodePacked(SELECTOR, word), false, BARE_REVERT);
    }

    /// @custom:halmos --loop 12
    function check_membership(bool empty, uint256 word) public {
        Permission[] memory rules = _params(empty ? 0 : 4);
        if (!empty) {
            for (uint256 i; i < 4; ++i) {
                rules[0].rules[0].params[i] = bytes32(i + 1);
            }
        }
        _install(ACCOUNT, ID, rules);
        bool matchRule = !empty && word >= 1 && word <= 4;
        _single(
            TARGET,
            0,
            abi.encodePacked(SELECTOR, word),
            false,
            matchRule ? bytes4(0) : ScopedCallPolicy.CallViolatesParamRule.selector
        );
    }

    /// @custom:halmos --loop 20
    function check_thirdCondition(bytes32 word) public {
        Permission[] memory rules = _one(TARGET, SELECTOR);
        rules[0].rules = new ParamRule[](3);
        for (uint64 i; i < 3; ++i) {
            rules[0].rules[i] = ParamRule(ParamCondition.EQUAL, i * 32, new bytes32[](1));
            rules[0].rules[i].params[0] = bytes32(uint256(i + 1));
        }
        _install(ACCOUNT, ID, rules);
        bytes memory data = abi.encodePacked(SELECTOR, uint256(1), uint256(2), word);
        _single(
            TARGET, 0, data, false, uint256(word) == 3 ? bytes4(0) : ScopedCallPolicy.CallViolatesParamRule.selector
        );
    }
}
