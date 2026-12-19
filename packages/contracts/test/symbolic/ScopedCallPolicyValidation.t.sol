// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ScopedCallPolicyFixture} from "./ScopedCallPolicy.t.sol";
import {Permission, ParamCondition, ParamRule} from "src/policies/ScopedCallPolicy.sol";
import {IERC7579Account} from "src/interfaces/IERC7579Account.sol";
import {IAccountExecute} from "src/interfaces/IAccountExecute.sol";

/// @custom:halmos --storage-layout generic --solver-timeout-branching 50 --loop 4
contract ScopedCallPolicyValidationSymbolic is ScopedCallPolicyFixture {
    /// Only execute may follow zero or one executeUserOp prefix.
    function check_operationSelector(bytes4 selector) public {
        _install(ACCOUNT, ID, _one(TARGET, SELECTOR));
        bytes memory data = abi.encodePacked(TARGET, uint256(0), SELECTOR);
        bytes memory callData = abi.encodeWithSelector(selector, bytes32(0), data);
        bytes4 reason = selector == IERC7579Account.execute.selector ? bytes4(0) : BARE_REVERT;
        _expectOp(ACCOUNT, ID, callData, reason);
        bytes4 prefix = IAccountExecute.executeUserOp.selector;
        _expectOp(ACCOUNT, ID, bytes.concat(prefix, callData), reason);
        _expectOp(ACCOUNT, ID, bytes.concat(prefix, prefix, callData), BARE_REVERT);
    }

    /// Empty ONE_OF membership is covered by check_membership.
    function check_missingOperand(uint8 condition) public {
        vm.assume(condition < uint8(ParamCondition.ONE_OF)); // The six comparisons each require one operand.
        Permission[] memory rules = _one(TARGET, SELECTOR);
        rules[0].rules = new ParamRule[](1);
        rules[0].rules[0] = ParamRule(ParamCondition(condition), 0, new bytes32[](0));
        _expectInstall(
            ACCOUNT,
            ID,
            rules,
            false,
            abi.encodeWithSignature("Error(string)", "only OneOf condition can have multiple params")
        );
    }

    function _expectRemoval(bool success) private {
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) = address(policy).call(abi.encodeCall(policy.onUninstall, (bytes.concat(ID))));
        assert(ok == success && result.length == 0);
    }

    /// @custom:halmos --default-bytes-lengths 1,32,65
    function check_permissionStates(address sender, bytes32 digest, bytes calldata signature, bool hooked) public {
        bytes memory request = abi.encodeCall(policy.checkSignaturePolicy, (ID, sender, digest, signature));
        _expectInactive(request, hooked);
        _install(ACCOUNT, ID, _one(TARGET, SELECTOR));
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) = address(policy).staticcall(request);
        assert(ok && result.length == 32 && bytes32(result) == 0);
        _expectRemoval(true);
        _expectInactive(request, hooked);
    }

    function _expectInactive(bytes memory request, bool hooked) private {
        _single(TARGET, 0, abi.encodePacked(SELECTOR), hooked, BARE_REVERT);
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) = address(policy).staticcall(request);
        assert(!ok && result.length == 0);
        _expectRemoval(false);
    }
}
