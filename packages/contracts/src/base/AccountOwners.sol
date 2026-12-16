// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IModule, IScopedExecutionHook} from "../interfaces/IERC7579Modules.sol";

struct WeightedValidatorStorage {
    uint24 totalWeight;
    uint24 threshold;
    address firstOwner;
    /// @dev How many owners the list holds, at most `MAX_OWNERS`.
    uint16 ownerCount;
}

struct OwnerStorage {
    uint24 weight;
    address nextOwner;
    /// @dev Set by `removeOwner`, per owner id: a removed id is never added or installed back, so
    ///      approvals signed under it and the same install hash can never count again. A composite
    ///      key's approvals name no key, so the same members under another salt or order are
    ///      another id, which can be added, and their approvals under the same install hash count
    ///      for it.
    bool removed;
}

/// @custom:storage-location erc7201:slice.wallet.owners
struct AccountOwnersStorage {
    WeightedValidatorStorage config;
    /// @dev What every approval signs: WeightedValidator's `installHash`.
    bytes32 installHash;
    /// @dev What every change moves: WeightedValidator's `configurationHash`. Zero until the first
    ///      change, while it still is the install hash.
    bytes32 movedConfigurationHash;
    /// @dev Read through `accountOwner`: the only owner's record isn't kept here.
    mapping(address owner => OwnerStorage) owners;
}

/// @dev What an account answers about its owners.
struct AccountOwnersState {
    WeightedValidatorStorage config;
    bytes32 installHash;
    /// @dev Zero when an owner is asked for: counting an approval doesn't pay to read it.
    bytes32 configurationHash;
    /// @dev The owner asked for, empty when none is.
    OwnerStorage owner;
}

/// @dev Where an account keeps `AccountOwnersStorage`, by ERC-7201:
///      `keccak256(abi.encode(uint256(keccak256("slice.wallet.owners")) - 1)) & ~bytes32(uint256(0xff))`.
bytes32 constant ACCOUNT_OWNERS_SLOT = 0xa6d8071a161bb8fa0b47d33a54bdfbffa244b2b058dfc243c3a00b1dc5482200;

/// @dev The owners of the account this code runs in.
function accountOwnersStorage() pure returns (AccountOwnersStorage storage $) {
    assembly ("memory-safe") {
        $.slot := ACCOUNT_OWNERS_SLOT
    }
}

/// @dev `owner`'s record in the account this code runs in. The only owner's is what the configuration already says, so it
///      takes no slot until another is added; what the mapping may still hold of it from before is out of date.
function accountOwner(AccountOwnersStorage storage $, WeightedValidatorStorage memory config, address owner)
    view
    returns (OwnerStorage memory)
{
    if (config.ownerCount == 1 && owner == config.firstOwner) {
        address account;
        assembly ("memory-safe") {
            account := address()
        }
        return OwnerStorage({weight: config.totalWeight, nextOwner: account, removed: false});
    }
    return $.owners[owner];
}

/// @dev WeightedValidator's calls that change an installed configuration.
interface IOwnerChanges {
    function addOwner(address owner, uint24 weight) external;
    function removeOwner(address owner) external;
    function setWeight(address owner, uint24 weight) external;
    function setThreshold(uint24 threshold) external;
}

/// @title AccountOwners
/// @author jacopo.eth
/// @notice The half of WeightedValidator that runs in each account. The account keeps its owners in its own storage,
///         the only place they are, and the validator keeps none.
/// @dev Kernel runs `accountOwners` by DELEGATECALL, as the account's fallback for that selector: the storage and
///      `address(this)` are the account's, and `SELF` is the validator. It calls nothing, and writes nothing outside
///      `AccountOwnersStorage`.
///
///      Any other module the account runs by DELEGATECALL reads the same owners through `accountOwnersStorage()` and
///      `accountOwner`. So a check that may read no storage but the account's, as EIP-8141's public mempool requires of a
///      transaction's validation, needs no second copy of them.
///
///      An account takes the validator in four installs. First the validator itself, its root, with no data: the account
///      can't keep owners yet. Then `accountOwners` as its fallback, and this contract again as that fallback's hook,
///      without which Kernel lets EntryPoint alone call it. Last the owners, through any install that calls `onInstall`
///      and fails with it: Slice uses a fallback for a selector Kernel itself answers, which nothing reaches.
abstract contract AccountOwners is IScopedExecutionHook, IOwnerChanges {
    uint256 public constant MAX_OWNERS = 256;
    address private immutable SELF = address(this);

    error AlreadyInitialized(address smartAccount);
    error NotInitialized(address smartAccount);
    error OnlyValidator();
    error LengthMismatch();
    error EmptyOwners();
    error ZeroThreshold();
    error OwnerCannotBeSelf();
    error ZeroAddressOwner();
    error ZeroWeight();
    error OwnerAlreadyEnabled();
    error OwnerWasRemoved();
    error NotOwner();
    error TooManyOwners();
    error ThresholdExceedsTotalWeight();
    error NonCanonicalConfiguration();

    /// @notice The account's owners: anyone reads them, and the validator alone changes them.
    /// @param owner The owner whose record to read with them, or zero for the configuration hash.
    /// @param change Empty to read. Otherwise the call the account made to the validator, whole.
    /// @return state The owners, after the change. An uninstall answers those it removed instead.
    /// @return removed The owners an uninstall removed.
    function accountOwners(address owner, bytes calldata change)
        external
        returns (AccountOwnersState memory state, address[] memory removed)
    {
        AccountOwnersStorage storage $ = accountOwnersStorage();
        if (change.length != 0) {
            // The validator sends a change only to the account that called it with one.
            require(msg.sender == SELF, OnlyValidator());
            bytes4 action = bytes4(change);
            if (action == IModule.onUninstall.selector) return _uninstall($);
            if (action == IModule.onInstall.selector) _install($, abi.decode(change[4:], (bytes)));
            else _change($, action, change);
        }
        state.config = $.config;
        state.installHash = $.installHash;
        if (owner == address(0)) state.configurationHash = _configurationHash($);
        else state.owner = accountOwner($, state.config, owner);
    }

    /// @notice Lets any caller reach `accountOwners`, which decides itself what each may do.
    function preCheck(bytes32, address, uint256, bytes calldata) external payable override returns (bytes memory) {}

    function postCheck(bytes32, bytes calldata) external payable override {}

    // ==================== changes, run in the account ====================

    function _install(AccountOwnersStorage storage $, bytes memory data) private {
        WeightedValidatorStorage memory config = $.config;
        if (config.totalWeight != 0) revert AlreadyInitialized(address(this));

        (address[] memory owners, uint24[] memory weights, uint24 threshold, bytes32 salt) =
            abi.decode(data, (address[], uint24[], uint24, bytes32));
        // Only the canonical encoding installs, so a configuration has one hash and unsalted or
        // padded data is refused rather than installed under a hash nobody chose.
        bytes32 configuration = keccak256(data);
        require(keccak256(abi.encode(owners, weights, threshold, salt)) == configuration, NonCanonicalConfiguration());
        require(owners.length == weights.length, LengthMismatch());
        require(owners.length > 0, EmptyOwners());
        require(threshold > 0, ZeroThreshold());
        require(owners.length <= MAX_OWNERS, TooManyOwners());

        // Sentinel: firstOwner starts as the account itself and terminates the linked list.
        // No install-time sort is required; de-dup is enforced via OwnerAlreadyEnabled.
        config.firstOwner = address(this);
        for (uint256 i = 0; i < owners.length; i++) {
            _link($, config, owners[i], weights[i]);
        }
        require(threshold <= config.totalWeight, ThresholdExceedsTotalWeight());
        config.threshold = threshold;
        $.config = config;
        $.installHash = configuration;
    }

    /// @dev Owners `removeOwner` took out stay marked, so they can't be installed again either.
    function _uninstall(AccountOwnersStorage storage $)
        private
        returns (AccountOwnersState memory state, address[] memory removed)
    {
        state.config = $.config;
        state.installHash = $.installHash;
        state.configurationHash = _configurationHash($);
        removed = new address[](state.config.ownerCount);
        address current = state.config.firstOwner;
        for (uint256 i = 0; i < removed.length; i++) {
            removed[i] = current;
            address next = accountOwner($, state.config, current).nextOwner;
            delete $.owners[current];
            current = next;
        }
        delete $.config;
        delete $.installHash;
        delete $.movedConfigurationHash;
    }

    /// @dev One change of an installed configuration, read once and written back once. Its new state is the previous
    ///      one hashed with the call that made it, the same on every chain that applies the same changes in the same
    ///      order.
    function _change(AccountOwnersStorage storage $, bytes4 action, bytes calldata change) private {
        WeightedValidatorStorage memory config = $.config;
        if (config.totalWeight == 0) revert NotInitialized(address(this));
        bool rekeys;
        if (action == IOwnerChanges.addOwner.selector) {
            (address owner, uint24 weight) = abi.decode(change[4:], (address, uint24));
            _link($, config, owner, weight);
            require(config.ownerCount <= MAX_OWNERS, TooManyOwners());
        } else if (action == IOwnerChanges.removeOwner.selector) {
            _unlink($, config, abi.decode(change[4:], (address)));
        } else if (action == IOwnerChanges.setWeight.selector) {
            (address owner, uint24 weight) = abi.decode(change[4:], (address, uint24));
            rekeys = _reweigh($, config, owner, weight);
        } else {
            // `setThreshold`, the only other change the validator passes on.
            config.threshold = abi.decode(change[4:], (uint24));
            require(config.threshold > 0, ZeroThreshold());
            rekeys = true;
        }
        require(config.threshold <= config.totalWeight, ThresholdExceedsTotalWeight());
        $.config = config;
        bytes32 call = keccak256(change);
        // Before the install hash below changes, which this may still be.
        $.movedConfigurationHash = keccak256(abi.encode(_configurationHash($), call));
        // A new install hash: the previous one hashed with the call that changed the account's security.
        if (rekeys) $.installHash = keccak256(abi.encode($.installHash, call));
    }

    function _configurationHash(AccountOwnersStorage storage $) private view returns (bytes32 hash) {
        hash = $.movedConfigurationHash;
        if (hash == bytes32(0)) hash = $.installHash;
    }

    /// @dev Puts a new owner first in the list.
    function _link(AccountOwnersStorage storage $, WeightedValidatorStorage memory config, address owner, uint24 weight)
        private
    {
        require(owner != address(this), OwnerCannotBeSelf());
        require(owner != address(0), ZeroAddressOwner());
        require(weight != 0, ZeroWeight());
        OwnerStorage memory existing = accountOwner($, config, owner);
        require(existing.weight == 0, OwnerAlreadyEnabled());
        require(!existing.removed, OwnerWasRemoved());
        // The only owner's record is stored once it has another beside it.
        if (config.ownerCount == 1) $.owners[config.firstOwner] = accountOwner($, config, config.firstOwner);
        if (config.ownerCount != 0) {
            $.owners[owner] = OwnerStorage({weight: weight, nextOwner: config.firstOwner, removed: false});
        }
        config.firstOwner = owner;
        config.totalWeight += weight;
        config.ownerCount++;
    }

    function _unlink(AccountOwnersStorage storage $, WeightedValidatorStorage memory config, address owner) private {
        OwnerStorage memory removing = accountOwner($, config, owner);
        require(removing.weight != 0, NotOwner());
        require(config.totalWeight > removing.weight, EmptyOwners());
        config.totalWeight -= removing.weight;
        config.ownerCount--;
        if (config.firstOwner == owner) {
            config.firstOwner = removing.nextOwner;
        } else {
            // The list ends at the account itself and holds `owner`, whose weight isn't zero.
            address previous = config.firstOwner;
            address next = $.owners[previous].nextOwner;
            while (next != owner) {
                previous = next;
                next = $.owners[previous].nextOwner;
            }
            $.owners[previous].nextOwner = removing.nextOwner;
        }
        $.owners[owner] = OwnerStorage({weight: 0, nextOwner: address(0), removed: true});
    }

    /// @return raised Whether the owner now weighs more.
    function _reweigh(
        AccountOwnersStorage storage $,
        WeightedValidatorStorage memory config,
        address owner,
        uint24 weight
    ) private returns (bool raised) {
        require(weight != 0, ZeroWeight());
        OwnerStorage memory owned = accountOwner($, config, owner);
        require(owned.weight != 0, NotOwner());
        config.totalWeight = config.totalWeight - owned.weight + weight;
        raised = weight > owned.weight;
        owned.weight = weight;
        if (config.ownerCount != 1) $.owners[owner] = owned;
    }
}
