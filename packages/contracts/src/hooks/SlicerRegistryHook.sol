// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Multicall} from "@openzeppelin-4.8.0/utils/Multicall.sol";
import {IFundsModule, ISliceCore, ISlicer} from "slice/interfaces.sol";
import {LibERC7579} from "solady/accounts/LibERC7579.sol";
import {IScopedExecutionHook} from "../interfaces/IERC7579Modules.sol";
import {IERC7579Account} from "../interfaces/IERC7579Account.sol";

/// @title SlicerRegistryHook
/// @author jacopo.eth
/// @notice Holds a store-management permission's executions to canonical Slicer contracts: `_addCurrencies` and
///         `release` run only on a contract SliceCore registers under the slicer id it reports, and no call goes to
///         the account itself, to a Slicer's `multicall` or to a role function.
/// @notice An optional store list limits each call to a selected id. Product management and hook configuration
///         put the id first. Direct Slicer calls use the target's registered id.
/// @dev Kernel v4 runs this scoped hook within `executeUserOp` before the permission's calls. Reads of the target
///      and SliceCore happen during execution. ScopedCallPolicy checks selectors, values and parameters during
///      validation. The permission's signer, CosignedSessionSigner, refuses every ERC-1271 signature.
contract SlicerRegistryHook is IScopedExecutionHook {
    ISliceCore private constant SLICE_CORE = ISliceCore(0x5Cef0380cE0aD3DAEefef8bDb85dBDeD7965adf9);

    struct Scope {
        uint256 count;
        mapping(uint256 slicerId => bool) selected;
    }

    error AlreadyInitialized(address account);
    error NotInitialized(address account);
    error InvalidConfiguration();
    error InvalidExecution();

    mapping(bytes32 id => mapping(address account => bool)) public initialized;
    mapping(address account => uint256) private installations;
    mapping(bytes32 id => mapping(address account => Scope)) private scopes;

    /// @param data The Kernel hook id alone for all stores, or followed by abi.encode(nonempty uint256[]).
    function onInstall(bytes calldata data) external payable override {
        bytes32 id = _id(data);
        Scope storage scope = scopes[id][msg.sender];
        // Uninstall retires a scoped id permanently without iterating over its entries.
        if (initialized[id][msg.sender] || scope.count != 0) revert AlreadyInitialized(msg.sender);
        if (data.length > 32) {
            uint256[] memory ids = abi.decode(data[32:], (uint256[]));
            _add(scope, ids);
            scope.count = ids.length;
        }
        initialized[id][msg.sender] = true;
        installations[msg.sender]++;
    }

    /// @param data The Kernel hook id, optionally followed by the install configuration.
    function onUninstall(bytes calldata data) external payable override {
        bytes32 id = _id(data);
        if (!initialized[id][msg.sender]) revert NotInitialized(msg.sender);
        delete initialized[id][msg.sender];
        installations[msg.sender]--;
    }

    /// @notice The account can change a scoped permission in place, never turn it into an unrestricted one.
    function updateStores(bytes32 id, uint256[] calldata add, uint256[] calldata remove) external {
        if (!initialized[id][msg.sender]) revert NotInitialized(msg.sender);
        Scope storage scope = scopes[id][msg.sender];
        if (scope.count == 0) revert InvalidConfiguration();
        for (uint256 i; i < remove.length; i++) {
            if (!scope.selected[remove[i]]) revert InvalidConfiguration();
            delete scope.selected[remove[i]];
        }
        _add(scope, add);
        scope.count = scope.count - remove.length + add.length;
        if (scope.count == 0) revert InvalidConfiguration();
    }

    function _add(Scope storage scope, uint256[] memory ids) private {
        for (uint256 i; i < ids.length; i++) {
            if (scope.selected[ids[i]]) revert InvalidConfiguration();
            scope.selected[ids[i]] = true;
        }
    }

    /// @notice Canonical Slicers for the selected ids, zero for ids outside a live selection.
    function storesInScope(bytes32 id, address account, uint256[] calldata slicerIds)
        external
        view
        returns (address[] memory stores)
    {
        stores = new address[](slicerIds.length);
        if (!initialized[id][account]) return stores;
        Scope storage scope = scopes[id][account];
        for (uint256 i; i < slicerIds.length; i++) {
            if (scope.selected[slicerIds[i]]) {
                stores[i] = SLICE_CORE.slicers(slicerIds[i]);
                if (stores[i] == address(0)) revert InvalidConfiguration();
            }
        }
    }

    function isModuleType(uint256 moduleTypeId) external pure override returns (bool) {
        return moduleTypeId == 11;
    }

    function isInitialized(address account) external view override returns (bool) {
        return installations[account] != 0;
    }

    /// @param data Kernel's `execute(bytes32 mode, bytes executionData)` calldata, as `executeUserOp` runs it.
    /// @return Empty: `postCheck` has nothing to check.
    function preCheck(bytes32 id, address, uint256, bytes calldata data)
        external
        payable
        override
        returns (bytes memory)
    {
        if (!initialized[id][msg.sender]) revert NotInitialized(msg.sender);
        if (!_allowsExecution(scopes[id][msg.sender], data)) revert InvalidExecution();
        return "";
    }

    function postCheck(bytes32, bytes calldata) external payable override {}

    function _id(bytes calldata data) private pure returns (bytes32) {
        if (data.length != 32) {
            if (
                data.length < 128 || data.length % 32 != 0 || uint256(bytes32(data[32:64])) != 32
                    || uint256(bytes32(data[64:96])) != (data.length - 96) / 32
            ) revert InvalidConfiguration();
        }
        return bytes32(data);
    }

    function _allowsExecution(Scope storage scope, bytes calldata accountCallData) private view returns (bool) {
        if (accountCallData.length < 100 || bytes4(accountCallData[0:4]) != IERC7579Account.execute.selector) {
            return false;
        }

        bytes32 mode = bytes32(accountCallData[4:36]);
        bytes1 execType = LibERC7579.getExecType(mode);
        if (
            mode != bytes32(bytes2(mode))
                || (execType != LibERC7579.EXECTYPE_DEFAULT && execType != LibERC7579.EXECTYPE_TRY)
        ) return false;
        bytes calldata executionData = _executionData(accountCallData);
        if (executionData.length == 0) return false;

        bytes1 callType = LibERC7579.getCallType(mode);
        if (callType == LibERC7579.CALLTYPE_SINGLE) {
            if (executionData.length < 52) return false;
            (address target,, bytes calldata data) = LibERC7579.decodeSingle(executionData);
            return _allowsCall(scope, target, data);
        }
        if (callType == LibERC7579.CALLTYPE_BATCH) {
            bytes32[] calldata executions = LibERC7579.decodeBatch(executionData);
            for (uint256 i = 0; i < executions.length; i++) {
                (address target,, bytes calldata data) = LibERC7579.getExecution(executions, i);
                if (!_allowsCall(scope, target, data)) return false;
            }
            return executions.length != 0;
        }
        return false;
    }

    /// @dev `execute`'s `bytes` argument, or empty when its offset or length points outside the calldata.
    function _executionData(bytes calldata accountCallData) private pure returns (bytes calldata executionData) {
        uint256 offset = uint256(bytes32(accountCallData[36:68]));
        if (offset > accountCallData.length - 36) return accountCallData[0:0];

        uint256 lengthPosition = 4 + offset;
        uint256 dataPosition = lengthPosition + 32;
        if (dataPosition > accountCallData.length) return accountCallData[0:0];

        uint256 dataLength = uint256(bytes32(accountCallData[lengthPosition:dataPosition]));
        if (dataLength > accountCallData.length - dataPosition) return accountCallData[0:0];
        return accountCallData[dataPosition:dataPosition + dataLength];
    }

    function _allowsCall(Scope storage scope, address target, bytes calldata data) private view returns (bool) {
        // A call to the account reaches its own `execute` and configuration, which this check doesn't see into.
        if (target == msg.sender) return false;
        if (data.length < 4) return scope.count == 0;

        bytes4 selector = bytes4(data[0:4]);
        // Slicer.multicall delegate-calls its inner payloads, so allowing the wrapper would bypass
        // the role-selector checks below.
        if (selector == Multicall.multicall.selector || _isRoleMutation(selector)) return false;
        if (selector == ISlicer._addCurrencies.selector || selector == ISlicer.release.selector) {
            return _allowsSlicer(scope, target);
        }
        if (scope.count == 0) return true;
        // Creation starts with a dynamic offset and a batch withdrawal with an account, never a store id.
        if (
            selector == ISliceCore.slice.selector || selector == IFundsModule.batchWithdraw.selector || data.length < 36
        ) return false;
        return scope.selected[uint256(bytes32(data[4:36]))];
    }

    function _isRoleMutation(bytes4 selector) private pure returns (bool) {
        return selector == ISlicer.grantRoles.selector || selector == ISlicer.renounceRoles.selector
            || selector == ISlicer.revokeRoles.selector || selector == ISlicer.setRoles.selector;
    }

    /// @dev Whether `target` reports a slicer id, as one ABI word, under which SliceCore registers `target` itself.
    function _allowsSlicer(Scope storage scope, address target) private view returns (bool) {
        (bool identityRead, bytes32 slicerId) = _readWord(target, abi.encodeCall(ISlicer.slicerId, ()));
        if (!identityRead || (scope.count != 0 && !scope.selected[uint256(slicerId)])) return false;
        (bool registryRead, bytes32 registered) =
            _readWord(address(SLICE_CORE), abi.encodeCall(ISliceCore.slicers, (uint256(slicerId))));
        return registryRead && address(uint160(uint256(registered))) == target;
    }

    /// @dev `target`'s answer to `data` when it is exactly one ABI word. Only that word is copied, whatever the
    ///      answer's length.
    function _readWord(address target, bytes memory data) private view returns (bool read, bytes32 word) {
        assembly ("memory-safe") {
            read := staticcall(gas(), target, add(data, 0x20), mload(data), 0x00, 0x20)
            read := and(read, eq(returndatasize(), 0x20))
            word := mload(0x00)
        }
    }
}
