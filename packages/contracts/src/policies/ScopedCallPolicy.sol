// SPDX-License-Identifier: MIT
// Adapted from zerodevapp/kernel-7579-plugins at
// 00746ff559ada1c730d0a860287c3f3b0dec31e4:
// https://github.com/zerodevapp/kernel-7579-plugins/blob/00746ff559ada1c730d0a860287c3f3b0dec31e4/policies/call-policy/src/CallPolicy.sol
// Changes: unwrap Kernel v4's executeUserOp selector before checking execute;
// bound ABI decoding, reject inactive IDs/unsupported modes, and reserve selector zero
// for empty calldata; refuse rules too large for the account's associated storage, rules
// naming the account, delegatecall rules and calls to the account; emit install and
// removal events; store a plain rule, which allows no value and checks no parameter, in one
// slot, and up to two of them in the status's own; keep no count of a wallet's installs (no
// `isInitialized`, as in upstream's later PolicyBase). Other rules' storage, and
// nonzero-selector call rules, stay upstream's.
// The upstream entrypoint is not virtual, so this adaptation cannot inherit it.
pragma solidity ^0.8.0;

import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {PolicyBase} from "../kernel-7579-plugins/src/base/PolicyBase.sol";
import {LibBytes} from "solady/utils/LibBytes.sol";
import {LibERC7579} from "solady/accounts/LibERC7579.sol";
import "../kernel-v3/src/utils/ExecLib.sol";
import {IERC7579Account} from "../kernel-v3/src/interfaces/IERC7579Account.sol";
import {IAccountExecute} from "../interfaces/IAccountExecute.sol";
import {SliceAccount} from "src/utils/SliceAccount.sol";

struct Permission {
    CallType callType; // CALLTYPE_SINGLE: rules never delegatecall
    address target;
    bytes4 selector; // Zero authorizes only empty calldata, never a selector-zero function.
    uint256 valueLimit;
    ParamRule[] rules;
}

struct ParamRule {
    ParamCondition condition;
    uint64 offset;
    bytes32[] params;
}

enum ParamCondition {
    EQUAL,
    GREATER_THAN,
    LESS_THAN,
    GREATER_THAN_OR_EQUAL,
    LESS_THAN_OR_EQUAL,
    NOT_EQUAL,
    ONE_OF
}

enum Status {
    NA,
    Live,
    Deprecated
}

/// @title ScopedCallPolicy
/// @author jacopo.eth
/// @notice Restricts a permission's calls by call type, target, selector, value and parameters.
contract ScopedCallPolicy is PolicyBase {
    /// @dev A rule's words sit at its base slot + 1..n, after the length at + 0. Keeping n within
    ///      127 keeps every word in the account's associated storage, so bundlers admit validation.
    uint256 private constant MAX_PERMISSION_BYTES = 127 * 32;
    /// @dev In the base slot, alone, for a plain rule: one that allows no value and checks no
    ///      parameter. No rule is one byte long, so it's never a length.
    uint256 private constant PLAIN_RULE = 1;

    /// @dev One slot, which every check reads first: a permission's status, its first plain rule, and
    ///      the next one for the same target.
    struct Installed {
        Status status;
        uint8 plainRules;
        address target;
        bytes4 selector;
        bytes4 nextSelector;
    }

    error InvalidCallType();
    error InvalidCallData();
    error CallViolatesParamRule();
    error CallViolatesValueRule();
    error PermissionTooLarge();
    error AccountTargetNotAllowed();
    error DelegateCallNotAllowed();

    mapping(bytes32 id => mapping(address => Installed)) private _installed;

    event ConfigurationInstalled(bytes32 indexed id, address indexed account, Permission[] permissions);
    event ConfigurationRemoved(bytes32 indexed id, address indexed account);

    function status(bytes32 id, address wallet) external view returns (Status) {
        return _installed[id][wallet].status;
    }

    function _ruleHash(CallType callType, address target, bytes4 selector) private pure returns (bytes32) {
        return keccak256(abi.encodePacked(callType, target, selector));
    }

    /// @dev Whether `installed` itself holds the rule of hash `ruleHash`.
    function _holds(Installed memory installed, bytes32 ruleHash) private pure returns (bool) {
        return (installed.plainRules > 0
                && ruleHash == _ruleHash(CALLTYPE_SINGLE, installed.target, installed.selector))
            || (installed.plainRules > 1
                && ruleHash == _ruleHash(CALLTYPE_SINGLE, installed.target, installed.nextSelector));
    }

    function _permissionSlot(bytes32 _id, bytes32 _permissionHash, address _owner) private pure returns (bytes32) {
        return keccak256(bytes.concat(bytes32(uint256(uint160(_owner))), keccak256(bytes.concat(_id, _permissionHash))));
    }

    function setPermission(bytes32 _id, bytes32 _permissionHash, address _owner, bytes memory _permission) internal {
        bytes32 slot = _permissionSlot(_id, _permissionHash, _owner);
        uint256 length = _permission.length;
        assembly {
            // The length goes in the base slot, each word in the slots after it.
            sstore(slot, length)
            for { let cursor := 0x20 } lt(cursor, add(length, 0x20)) { cursor := add(cursor, 0x20) } {
                sstore(add(slot, div(cursor, 0x20)), mload(add(_permission, cursor))) // slot + cursor/32
            }
        }
    }

    function encodedPermissions(bytes32 _id, bytes32 _permissionHash, address _owner)
        public
        view
        returns (bytes memory encoded)
    {
        if (_holds(_installed[_id][_owner], _permissionHash)) return abi.encode(uint256(0), new ParamRule[](0));
        bytes32 slot = _permissionSlot(_id, _permissionHash, _owner);
        uint256 length;
        assembly {
            length := sload(slot)
        }
        if (length == PLAIN_RULE) return abi.encode(uint256(0), new ParamRule[](0));
        assembly {
            encoded := mload(0x40)
            mstore(encoded, length)
            for { let cursor := 0x20 } lt(cursor, add(length, 0x20)) { cursor := add(cursor, 0x20) } {
                mstore(add(encoded, cursor), sload(add(slot, div(cursor, 0x20))))
            }
            mstore(0x40, add(encoded, add(length, 0x20)))
        }
    }

    function checkUserOpPolicy(bytes32 id, PackedUserOperation calldata userOp)
        external
        payable
        override
        returns (uint256)
    {
        require(_installed[id][msg.sender].status == Status.Live);
        bytes calldata opCallData = userOp.callData;
        if (bytes4(opCallData[0:4]) == IAccountExecute.executeUserOp.selector) opCallData = opCallData[4:];
        require(bytes4(opCallData[0:4]) == IERC7579Account.execute.selector);
        CallType callType;
        {
            bytes32 mode = bytes32(opCallData[4:36]);
            ExecType execType;
            (callType, execType,,) = ExecLib.decode(ExecMode.wrap(mode));
            if (mode != bytes32(bytes2(mode)) || (!(execType == EXECTYPE_DEFAULT) && !(execType == EXECTYPE_TRY))) {
                revert InvalidCallType();
            }
        }
        bytes calldata executionCallData = LibBytes.bytesInCalldata(opCallData[4:], 32);
        _checkCalls(id, callType, executionCallData);
    }

    function _checkCalls(bytes32 id, CallType callType, bytes calldata executionCallData) private {
        if (callType == CALLTYPE_SINGLE) {
            (address target, uint256 value, bytes calldata callData) = ExecLib.decodeSingle(executionCallData);
            bool permissionPass = _checkPermission(msg.sender, id, CALLTYPE_SINGLE, target, callData, value);
            if (!permissionPass) {
                revert CallViolatesParamRule();
            }
        } else if (callType == CALLTYPE_BATCH) {
            bytes32[] calldata exec = LibERC7579.decodeBatch(executionCallData);
            for (uint256 i = 0; i < exec.length; i++) {
                (address target, uint256 value, bytes calldata callData) = LibERC7579.getExecution(exec, i);
                bool permissionPass = _checkPermission(msg.sender, id, CALLTYPE_SINGLE, target, callData, value);
                if (!permissionPass) {
                    revert CallViolatesParamRule();
                }
            }
        } else if (callType == CALLTYPE_DELEGATECALL) {
            revert DelegateCallNotAllowed();
        } else {
            revert InvalidCallType();
        }
    }

    function _checkPermission(
        address wallet,
        bytes32 id,
        CallType callType,
        address target,
        bytes calldata data,
        uint256 value
    ) internal returns (bool) {
        // Install refuses rules naming the account; this also keeps wildcard rules off it.
        if (target == wallet) revert AccountTargetNotAllowed();
        if (data.length != 0 && (data.length < 4 || bytes4(data[0:4]) == bytes4(0))) {
            revert InvalidCallData();
        }
        bytes4 _data = data.length == 0 ? bytes4(0x0) : bytes4(data[0:4]);
        bytes32 permissionHash = _ruleHash(callType, target, _data);
        bytes memory encodedPermission = encodedPermissions(id, permissionHash, wallet);

        // Fall back to a rule for the zero address, which matches any target
        // (for example `approve` on any ERC-20 token).
        if (encodedPermission.length == 0) {
            encodedPermission = encodedPermissions(id, _ruleHash(callType, address(0), _data), wallet);
        }

        // No rule matches, so the call is not allowed.
        if (encodedPermission.length == 0) {
            revert InvalidCallData();
        }

        (uint256 allowedValue, ParamRule[] memory rules) = abi.decode(encodedPermission, (uint256, ParamRule[]));

        if (value > allowedValue) {
            revert CallViolatesValueRule();
        }
        for (uint256 i = 0; i < rules.length; i++) {
            ParamRule memory rule = rules[i];
            bytes32 param = bytes32(data[4 + rule.offset:4 + rule.offset + 32]);
            // Only ONE_OF has more than one param.
            if (rule.condition == ParamCondition.EQUAL && param != rule.params[0]) {
                return false;
            } else if (rule.condition == ParamCondition.GREATER_THAN && param <= rule.params[0]) {
                return false;
            } else if (rule.condition == ParamCondition.LESS_THAN && param >= rule.params[0]) {
                return false;
            } else if (rule.condition == ParamCondition.GREATER_THAN_OR_EQUAL && param < rule.params[0]) {
                return false;
            } else if (rule.condition == ParamCondition.LESS_THAN_OR_EQUAL && param > rule.params[0]) {
                return false;
            } else if (rule.condition == ParamCondition.NOT_EQUAL && param == rule.params[0]) {
                return false;
            } else if (rule.condition == ParamCondition.ONE_OF) {
                bool oneOfStatus = false;
                for (uint256 j = 0; j < rule.params.length; j++) {
                    if (param == rule.params[j]) {
                        oneOfStatus = true;
                        break;
                    }
                }
                if (!oneOfStatus) {
                    return false;
                }
            }
        }
        return true;
    }

    function checkSignaturePolicy(bytes32 id, address sender, bytes32 hash, bytes calldata sig)
        external
        view
        override
        returns (uint256)
    {
        require(_installed[id][msg.sender].status == Status.Live);
        return 0;
    }

    function _policyOninstall(bytes32 id, bytes calldata _data) internal override {
        require(_installed[id][msg.sender].status == Status.NA);
        Installed memory installed;
        installed.status = Status.Live;
        Permission[] memory permissions = abi.decode(_data, (Permission[]));
        for (uint256 i = 0; i < permissions.length; i++) {
            // A call to the account reaches its own configuration (installModule, setRoot), and a
            // delegatecall runs its target's code as the account: either is root authority.
            if (permissions[i].callType == CALLTYPE_DELEGATECALL) revert DelegateCallNotAllowed();
            if (!(permissions[i].callType == CALLTYPE_SINGLE)) {
                revert InvalidCallType();
            }
            if (permissions[i].selector == bytes4(0) && permissions[i].rules.length != 0) revert InvalidCallData();
            if (permissions[i].target == msg.sender) revert AccountTargetNotAllowed();
            // Each (call type, target, selector) has one rule.
            bytes32 permissionHash = _ruleHash(CALLTYPE_SINGLE, permissions[i].target, permissions[i].selector);
            require(
                !_holds(installed, permissionHash) && encodedPermissions(id, permissionHash, msg.sender).length == 0,
                "duplicate permissionHash"
            );

            // Every condition except ONE_OF takes exactly one param.
            for (uint256 j = 0; j < permissions[i].rules.length; j++) {
                if (permissions[i].rules[j].condition != ParamCondition.ONE_OF) {
                    require(permissions[i].rules[j].params.length == 1, "only OneOf condition can have multiple params");
                }
            }

            bool plain = permissions[i].valueLimit == 0 && permissions[i].rules.length == 0;
            if (plain && installed.plainRules == 0) {
                (installed.target, installed.selector) = (permissions[i].target, permissions[i].selector);
                installed.plainRules = 1;
            } else if (plain && installed.plainRules == 1 && permissions[i].target == installed.target) {
                installed.nextSelector = permissions[i].selector;
                installed.plainRules = 2;
            } else if (plain) {
                bytes32 slot = _permissionSlot(id, permissionHash, msg.sender);
                assembly {
                    sstore(slot, PLAIN_RULE)
                }
            } else {
                bytes memory encoded = abi.encode(permissions[i].valueLimit, permissions[i].rules);
                if (encoded.length > MAX_PERMISSION_BYTES) revert PermissionTooLarge();
                setPermission(id, permissionHash, msg.sender, encoded);
            }
        }
        _installed[id][msg.sender] = installed;
        if (SliceAccount.isProxy(msg.sender)) emit ConfigurationInstalled(id, msg.sender, permissions);
    }

    function _policyOnUninstall(bytes32 id, bytes calldata _data) internal override {
        require(_installed[id][msg.sender].status == Status.Live);
        _installed[id][msg.sender].status = Status.Deprecated;
        if (SliceAccount.isProxy(msg.sender)) emit ConfigurationRemoved(id, msg.sender);
    }
}
