// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {LibBytes} from "solady/utils/LibBytes.sol";
import {LibERC7579} from "solady/accounts/LibERC7579.sol";
import {PolicyBase, PackedUserOperation} from "../kernel-v3/src/sdk/moduleBase/PolicyBase.sol";
import {IERC7579Account} from "../interfaces/IERC7579Account.sol";
import {IAccountExecute} from "../interfaces/IAccountExecute.sol";

struct StoreScope {
    uint256 slicerId;
    address store;
}

/// @title StoreScopePolicy
/// @author jacopo.eth
/// @notice Restricts a management permission to the stores its account selects.
/// @dev ScopedCallPolicy admits the target, selector, value and arguments. Of those calls, release and
///      _addCurrencies target a Slicer, and product management and hook configuration name its id first.
///      Neither slice (its first word is an offset) nor batchWithdraw (an account) can be store scoped.
contract StoreScopePolicy is PolicyBase {
    enum Status {
        NA,
        Live,
        Deprecated
    }

    bytes4 private constant RELEASE = bytes4(keccak256("release(address,address,bool)"));
    bytes4 private constant ADD_CURRENCIES = bytes4(keccak256("_addCurrencies(address[])"));
    bytes4 private constant SLICE =
        bytes4(keccak256("slice(((address,uint32,bool)[],uint256,address[],uint256,uint40,address,uint8,uint8))"));
    bytes4 private constant BATCH_WITHDRAW = bytes4(keccak256("batchWithdraw(address,address[])"));

    error InvalidStatus();
    error InvalidScope();
    error InvalidExecution();
    error StoreOutOfScope();

    mapping(address account => uint256) public usedIds;
    mapping(bytes32 id => mapping(address account => Status)) public status;
    // Keeping the address here lets a removal check that its id and address belong together.
    mapping(bytes32 id => mapping(uint256 slicerId => mapping(address account => address))) private slicerInScope;
    mapping(bytes32 id => mapping(address store => mapping(address account => bool))) private storeInScope;
    mapping(bytes32 id => mapping(address account => uint256)) private storeCount;

    function isInitialized(address account) external view override returns (bool) {
        return usedIds[account] != 0;
    }

    function _policyOninstall(bytes32 id, bytes calldata data) internal override {
        require(status[id][msg.sender] == Status.NA, InvalidStatus());
        StoreScope[] memory stores = abi.decode(data, (StoreScope[]));
        require(stores.length != 0, InvalidScope());
        for (uint256 i; i < stores.length; i++) {
            _add(id, stores[i]);
        }
        storeCount[id][msg.sender] = stores.length;
        status[id][msg.sender] = Status.Live;
        usedIds[msg.sender]++;
    }

    function _policyOnUninstall(bytes32 id, bytes calldata) internal override {
        require(status[id][msg.sender] == Status.Live, InvalidStatus());
        status[id][msg.sender] = Status.Deprecated;
        usedIds[msg.sender]--;
    }

    function updateStores(bytes32 id, StoreScope[] calldata add, StoreScope[] calldata remove) external {
        require(status[id][msg.sender] == Status.Live, InvalidStatus());
        for (uint256 i; i < remove.length; i++) {
            StoreScope calldata item = remove[i];
            require(
                item.store != address(0) && slicerInScope[id][item.slicerId][msg.sender] == item.store, InvalidScope()
            );
            delete slicerInScope[id][item.slicerId][msg.sender];
            delete storeInScope[id][item.store][msg.sender];
        }
        for (uint256 i; i < add.length; i++) {
            _add(id, add[i]);
        }
        uint256 count = storeCount[id][msg.sender] - remove.length + add.length;
        require(count != 0, InvalidScope());
        storeCount[id][msg.sender] = count;
    }

    function _add(bytes32 id, StoreScope memory item) private {
        require(
            item.store != address(0) && slicerInScope[id][item.slicerId][msg.sender] == address(0)
                && !storeInScope[id][item.store][msg.sender],
            InvalidScope()
        );
        slicerInScope[id][item.slicerId][msg.sender] = item.store;
        storeInScope[id][item.store][msg.sender] = true;
    }

    function storesInScope(bytes32 id, address account, uint256[] calldata slicerIds, address[] calldata stores)
        external
        view
        returns (bool[] memory idsInScope, bool[] memory addressesInScope)
    {
        idsInScope = new bool[](slicerIds.length);
        addressesInScope = new bool[](stores.length);
        if (status[id][account] != Status.Live) return (idsInScope, addressesInScope);
        for (uint256 i; i < slicerIds.length; i++) {
            idsInScope[i] = slicerInScope[id][slicerIds[i]][account] != address(0);
        }
        for (uint256 i; i < stores.length; i++) {
            addressesInScope[i] = storeInScope[id][stores[i]][account];
        }
    }

    function checkUserOpPolicy(bytes32 id, PackedUserOperation calldata userOp)
        external
        payable
        override
        returns (uint256)
    {
        require(status[id][msg.sender] == Status.Live, InvalidStatus());
        bytes calldata data = userOp.callData;
        if (bytes4(data[:4]) == IAccountExecute.executeUserOp.selector) data = data[4:];
        require(bytes4(data[:4]) == IERC7579Account.execute.selector, InvalidExecution());
        bytes32 mode = bytes32(data[4:36]);
        bytes1 execType = LibERC7579.getExecType(mode);
        require(
            mode == bytes32(bytes2(mode))
                && (execType == LibERC7579.EXECTYPE_DEFAULT || execType == LibERC7579.EXECTYPE_TRY),
            InvalidExecution()
        );
        _checkExecution(id, LibERC7579.getCallType(mode), LibBytes.bytesInCalldata(data[4:], 32));
        return 0;
    }

    function _checkExecution(bytes32 id, bytes1 callType, bytes calldata execution) private view {
        if (callType == LibERC7579.CALLTYPE_SINGLE) {
            (address target,, bytes calldata callData) = LibERC7579.decodeSingle(execution);
            _checkCall(id, target, callData);
        } else if (callType == LibERC7579.CALLTYPE_BATCH) {
            bytes32[] calldata calls = LibERC7579.decodeBatch(execution);
            for (uint256 i; i < calls.length; i++) {
                (address target,, bytes calldata callData) = LibERC7579.getExecution(calls, i);
                _checkCall(id, target, callData);
            }
        } else {
            revert InvalidExecution();
        }
    }

    function _checkCall(bytes32 id, address target, bytes calldata data) private view {
        require(data.length >= 4, InvalidExecution());
        bytes4 selector = bytes4(data[:4]);
        if (selector == RELEASE || selector == ADD_CURRENCIES) {
            require(storeInScope[id][target][msg.sender], StoreOutOfScope());
        } else {
            require(selector != SLICE && selector != BATCH_WITHDRAW && data.length >= 36, InvalidExecution());
            require(slicerInScope[id][uint256(bytes32(data[4:36]))][msg.sender] != address(0), StoreOutOfScope());
        }
    }

    function checkSignaturePolicy(bytes32 id, address, bytes32, bytes calldata)
        external
        view
        override
        returns (uint256)
    {
        require(status[id][msg.sender] == Status.Live, InvalidStatus());
        return 0;
    }
}
