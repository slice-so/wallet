// SPDX-License-Identifier: MIT
// Adapted from zerodevapp/kernel-7579-plugins at
// a868ce8b83ec7022bed7e959453a17a12b2d4c4d (PR #61).
// Changes: mixed-key approvals via the shared WeightedThresholdBase; every approval (operation,
// message and install) bound to the install hash, a salted hash of the install data, in place of
// upstream's configuration epoch, from canonically encoded data only; owners added, removed and
// reweighted one at a time, adding, removing and lowering a weight keeping the install hash and
// setting the threshold or raising a weight rekeying it, a removed owner never returning; at most
// 256 owners; one approval for several operations through Merkle roots of their hashes, upstream's
// split kept (the last approval binds the full operations, the others their calls); Slice module
// name/domain; uninstalling an empty configuration is a no-op; ConfigurationInstalled and
// ConfigurationRemoved events, with a configuration hash that follows every change. Weights and
// the linked list of owners stay upstream's, but are kept in each account's own storage, where this
// contract runs by delegatecall to read and change them (AccountOwners.sol), in place of this
// contract's; they add an owner count, a removed mark and the install and configuration hashes in
// place of upstream's epoch.
// Upstream's guardian names renamed for the root's owners: `owners`, `OwnerStorage`, events, errors.
// https://github.com/zerodevapp/kernel-7579-plugins/blob/a868ce8b83ec7022bed7e959453a17a12b2d4c4d/src/validators/WeightedECDSAValidator.sol
// EntryPoint v0.9 only: the final approval uses the raw userOpHash.
pragma solidity ^0.8.0;

import {EIP712} from "solady/utils/EIP712.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {IValidator} from "../interfaces/IERC7579Modules.sol";
import {AccountOwners, AccountOwnersState} from "../base/AccountOwners.sol";
import {WeightedThresholdBase} from "../base/WeightedThresholdBase.sol";
import {
    ERC1271_MAGICVALUE,
    ERC1271_INVALID,
    SIG_VALIDATION_FAILED_UINT,
    SIG_VALIDATION_SUCCESS_UINT,
    MODULE_TYPE_VALIDATOR,
    MODULE_TYPE_FALLBACK
} from "../kernel-7579-plugins/src/types/Constants.sol";
import {MODULE_TYPE_SCOPED_EXECUTION_HOOK} from "../types/Constants.sol";
import {SliceAccount} from "src/utils/SliceAccount.sol";

/// @title WeightedValidator
/// @author jacopo.eth
/// @notice Weighted key owners for Kernel v4 / EntryPoint v0.9.
/// @dev Install data is `abi.encode(address[] owners, uint24[] weights, uint24 threshold, bytes32 salt)`.
///      Every approval signs the install hash, the keccak of that data. Installing other data, even
///      the same owners under a new salt, voids every earlier approval, and every chain that
///      installed the same data accepts the same approvals, however it got there. Reinstalling
///      byte-identical data keeps them, so whoever installs picks a new salt for each install.
///
///      The owners are in the account's own storage, and this contract keeps none: it reads and
///      changes them by calling the account back, which runs `accountOwners` (AccountOwners.sol, with
///      the installs an account takes it in). The answers and changes below are for that account.
///
///      The account changes its owners one at a time (`addOwner`, `removeOwner`, `setWeight`,
///      `setThreshold`), calling this module itself. Adding and removing an owner and lowering a
///      weight keep the install hash, so the other owners' approvals stand; a removed owner's stop
///      counting with its weight. Setting the threshold or raising a weight rekeys it, so an
///      approval collected before can't count toward a threshold it didn't reach when signed.
///      `configurationHash` follows every change, as the root's state. A root holds at most
///      `MAX_OWNERS` owners, so its uninstall and every removal walk a bounded list.
///
///      An operation's signature is its owners' approvals or, prefixed with `OPERATIONS_PREFIX`,
///      approvals of two Merkle roots over several operations, each with this operation's proof:
///      `0xff, root(32), count(1), count × node(32), proposalRoot(32), count(1), count × node(32),
///      approvals`. Pairs hash in sorted order. As for one operation, the last approval signs the
///      root of the operations' final hashes, which bind their fees, and the others the root of
///      their proposal hashes, which bind their calls and nonces: the last approver chooses the
///      fees. One approval then covers the same change on several chains, each operation with its
///      fees. A signature with one approval may name its operation's proposal hash as the
///      proposal root, with no proof.
contract WeightedValidator is EIP712, WeightedThresholdBase, AccountOwners, IValidator {
    /// @dev EIP712 typehash for the Proposal struct (id fixed to bytes32(0): one config per account).
    bytes32 private constant PROPOSAL_TYPEHASH =
        keccak256("Proposal(address account,bytes32 id,bytes callData,uint256 nonce,bytes32 installHash)");
    bytes32 private constant USER_OP_TYPEHASH =
        keccak256("WeightedUserOperation(bytes32 userOpHash,bytes32 installHash)");
    bytes32 private constant USER_OPS_TYPEHASH = keccak256("WeightedUserOperations(bytes32 root)");
    bytes32 private constant PROPOSALS_TYPEHASH = keccak256("WeightedProposals(bytes32 root)");
    bytes32 private constant MESSAGE_TYPEHASH = keccak256("WeightedMessage(bytes32 hash,bytes32 installHash)");
    uint256 private constant REPLAYABLE_MODE_MASK = uint256(0x40) << 248;
    bytes1 private constant OPERATIONS_PREFIX = 0xff;
    /// @dev An `AccountOwnersState`'s length in ABI encoding: nine words.
    uint256 private constant STATE_LENGTH = 9 * 32;

    error ZeroWeightSigner();
    error SignersNotSorted();

    /// @dev The last owner whose weight an approval's check read from the account, which `_weightOf` keeps at the
    ///      memory its `cfg` points to: the base asks for each signer's weight more than once.
    struct LastWeight {
        address owner;
        uint256 weight;
    }

    /// @notice An owner of `kernel`'s configuration installed, added or reweighted, with its weight.
    event OwnerAdded(address indexed owner, address indexed kernel, uint24 weight);
    /// @notice An owner of `kernel`'s configuration removed, alone or with it.
    event OwnerRemoved(address indexed owner, address indexed kernel);
    /// @notice A configuration installed or changed: after its owners' events, its configuration
    ///         hash, threshold and total weight.
    event ConfigurationInstalled(
        address indexed kernel, bytes32 indexed configurationHash, uint24 threshold, uint24 totalWeight
    );
    /// @notice A configuration removed, after its owners' `OwnerRemoved`.
    event ConfigurationRemoved(address indexed kernel, bytes32 indexed configurationHash);

    function _domainNameAndVersion() internal pure override returns (string memory, string memory) {
        return ("WeightedValidator", "0.0.1");
    }

    function _revertZeroWeightSigner() internal pure override {
        revert ZeroWeightSigner();
    }

    function _revertSignersNotSorted() internal pure override {
        revert SignersNotSorted();
    }

    // ==================== install / uninstall ====================

    /// @dev Empty data installs nothing: Kernel calls this for each package that gives the account its owners'
    ///      storage, before the one that carries the owners. Until then the root's threshold is zero, and it refuses
    ///      every approval.
    ///
    ///      An account that already answers for its owners refuses it. Kernel ignores an uninstall that fails, so the
    ///      account may still hold owners it meant to remove, and an install that names none would give them the root.
    function onInstall(bytes calldata _data) external payable override {
        if (_data.length == 0) {
            (bool answered,) = _read(msg.sender, address(0));
            require(!answered, EmptyOwners());
            return;
        }
        (AccountOwnersState memory state,) = _changeOwners();
        if (!SliceAccount.isProxy(msg.sender)) return;
        (address[] memory _owners, uint24[] memory _weights,,) =
            abi.decode(_data, (address[], uint24[], uint24, bytes32));
        for (uint256 i = 0; i < _owners.length; i++) {
            emit OwnerAdded(_owners[i], msg.sender, _weights[i]);
        }
        _logInstalled(state);
    }

    /// @dev An empty configuration uninstalls as a no-op, so recovery's fixed
    ///      `[onUninstall, onInstall]` batch also restores an account whose root was left empty.
    ///      An empty root refuses every approval (its threshold is zero). Owners `removeOwner`
    ///      took out stay marked, so they can't be installed again either.
    function onUninstall(bytes calldata) external payable override {
        (AccountOwnersState memory state, address[] memory removed) = _changeOwners();
        if (removed.length == 0 || !SliceAccount.isProxy(msg.sender)) return;
        for (uint256 i = 0; i < removed.length; i++) {
            emit OwnerRemoved(removed[i], msg.sender);
        }
        emit ConfigurationRemoved(msg.sender, state.configurationHash);
    }

    function isModuleType(uint256 moduleTypeId) external pure override returns (bool) {
        return moduleTypeId == MODULE_TYPE_VALIDATOR || moduleTypeId == MODULE_TYPE_FALLBACK
            || moduleTypeId == MODULE_TYPE_SCOPED_EXECUTION_HOOK;
    }

    // ==================== owner changes ====================

    /// @notice Adds `owner` to the caller's configuration with `weight`, first in its list. The
    ///         install hash, and so every approval the other owners signed, stays as it is.
    function addOwner(address owner, uint24 weight) external override {
        _logWeight(owner, weight);
    }

    /// @notice Removes `owner` from the caller's configuration for good: its approvals stop counting
    ///         and it can't be added again. The owners left must still reach the threshold.
    function removeOwner(address owner) external override {
        (AccountOwnersState memory state,) = _changeOwners();
        if (!SliceAccount.isProxy(msg.sender)) return;
        emit OwnerRemoved(owner, msg.sender);
        _logInstalled(state);
    }

    /// @notice Sets an owner's weight. The owners must still reach the threshold. A raised weight
    ///         rekeys the install hash, voiding every earlier approval.
    function setWeight(address owner, uint24 weight) external override {
        _logWeight(owner, weight);
    }

    /// @notice Sets the weight the owners' approvals must reach, at most their total weight. It
    ///         rekeys the install hash, voiding every earlier approval.
    function setThreshold(uint24 threshold) external override {
        (AccountOwnersState memory state,) = _changeOwners();
        if (!SliceAccount.isProxy(msg.sender)) return;
        emit ConfigurationInstalled(msg.sender, state.configurationHash, threshold, state.config.totalWeight);
    }

    /// @dev Passes the caller's own call back to it, where `accountOwners` runs the change. An account without its
    ///      owners' storage reverts here.
    function _changeOwners() private returns (AccountOwnersState memory state, address[] memory removed) {
        return AccountOwners(msg.sender).accountOwners(address(0), msg.data);
    }

    function _logWeight(address owner, uint24 weight) private {
        (AccountOwnersState memory state,) = _changeOwners();
        if (!SliceAccount.isProxy(msg.sender)) return;
        emit OwnerAdded(owner, msg.sender, weight);
        _logInstalled(state);
    }

    function _logInstalled(AccountOwnersState memory state) private {
        emit ConfigurationInstalled(
            msg.sender, state.configurationHash, state.config.threshold, state.config.totalWeight
        );
    }

    // ==================== reading an account's owners ====================

    function weightedStorage(address kernel)
        external
        view
        returns (uint24 totalWeight, uint24 threshold, address firstOwner, uint16 ownerCount)
    {
        (, AccountOwnersState memory state) = _read(kernel, address(0));
        return (state.config.totalWeight, state.config.threshold, state.config.firstOwner, state.config.ownerCount);
    }

    function owners(address owner, address kernel)
        external
        view
        returns (uint24 weight, address nextOwner, bool removed)
    {
        (, AccountOwnersState memory state) = _read(kernel, owner);
        return (state.owner.weight, state.owner.nextOwner, state.owner.removed);
    }

    /// @notice The configuration's state: its install hash at install, then the hash of the
    ///         previous state and each owner change's call. Zero when none is installed.
    function configurationHash(address kernel) external view returns (bytes32) {
        (, AccountOwnersState memory state) = _read(kernel, address(0));
        return state.configurationHash;
    }

    /// @notice The installed configuration's install hash, which every approval signs: the keccak
    ///         of its install data, then that hashed with each call that set the threshold or
    ///         raised a weight. Zero when none is installed.
    function installHash(address kernel) external view returns (bytes32) {
        (, AccountOwnersState memory state) = _read(kernel, address(0));
        return state.installHash;
    }

    function isInitialized(address smartAccount) external view override returns (bool) {
        (, AccountOwnersState memory state) = _read(smartAccount, address(0));
        return state.config.totalWeight != 0;
    }

    /// @dev What `account` answers of its owners, or nothing (`answered` false) where it keeps none: it isn't
    ///      deployed, or isn't an account with this root. Given too little gas to answer it seems to keep none too: no
    ///      approval counts then, but a contract that acts on an account having no owners must leave this enough.
    function _read(address account, address owner)
        private
        view
        returns (bool answered, AccountOwnersState memory state)
    {
        bytes memory answer;
        (answered, answer) = account.staticcall(abi.encodeCall(AccountOwners.accountOwners, (owner, "")));
        answered = answered && answer.length >= STATE_LENGTH;
        // The state comes first in the answer, and the uninstalled owners after it are none.
        if (answered) state = abi.decode(answer, (AccountOwnersState));
    }

    /// @dev Reads what counting `approvals` for the caller takes. The first of them, when it is a key's, names its
    ///      owner, so for one approval, as most signatures hold, this is the only read. The name is a guess about what
    ///      to read, and vouches for nothing: the base still checks every approval.
    function _readFor(bytes calldata approvals) private view returns (AccountOwnersState memory state, bytes32 cfg) {
        LastWeight memory last;
        last.owner = _firstKey(approvals);
        bool answered;
        (answered, state) = _read(msg.sender, last.owner);
        require(answered, NotInitialized(msg.sender));
        last.weight = state.owner.weight;
        assembly ("memory-safe") {
            cfg := last
        }
    }

    /// @dev The id of the key the first approval names (`WeightedThresholdBase`'s kind 1), or zero.
    function _firstKey(bytes calldata approvals) private pure returns (address) {
        if (approvals.length < 3 || approvals[0] != 0x01) return address(0);
        uint256 end = 3 + uint256(uint16(bytes2(approvals[1:3])));
        return approvals.length < end ? address(0) : address(uint160(uint256(keccak256(approvals[3:end]))));
    }

    /// @notice An owner's weight in `account`, for the base's counting. `cfg` points to the `LastWeight` read.
    function _weightOf(bytes32 cfg, address account, address signer) internal view override returns (uint256) {
        LastWeight memory last;
        assembly ("memory-safe") {
            last := cfg
        }
        if (signer != last.owner) {
            (, AccountOwnersState memory state) = _read(account, signer);
            (last.owner, last.weight) = (signer, state.owner.weight);
        }
        return last.weight;
    }

    // ==================== validation ====================

    function validateUserOp(PackedUserOperation calldata userOp, bytes32 userOpHash)
        external
        payable
        override
        returns (uint256)
    {
        bytes calldata approvals = userOp.signature;
        bool several = approvals.length != 0 && approvals[0] == OPERATIONS_PREFIX;
        if (several) approvals = approvals[_proofsEnd(approvals):];
        (AccountOwnersState memory state, bytes32 cfg) = _readFor(approvals);
        // Split signature scheme: first N-1 sigs over the EIP712 proposalHash (id = 0), last sig
        // over the full userOp hash and install hash. See WeightedThresholdBase._verifyUserOp.
        bool replayable = userOp.nonce & REPLAYABLE_MODE_MASK != 0;
        bytes32 finalHash =
            _hashForMode(keccak256(abi.encode(USER_OP_TYPEHASH, userOpHash, state.installHash)), replayable);
        bytes32 proposalHash = _hashForMode(
            keccak256(
                abi.encode(
                    PROPOSAL_TYPEHASH,
                    userOp.sender,
                    bytes32(0),
                    keccak256(userOp.callData),
                    userOp.nonce,
                    state.installHash
                )
            ),
            replayable
        );
        if (several) {
            bool reached;
            (reached, proposalHash, finalHash) = _operationsHashes(userOp.signature, proposalHash, finalHash);
            if (!reached) return SIG_VALIDATION_FAILED_UINT;
        }
        return _verifyUserOp(cfg, msg.sender, proposalHash, finalHash, approvals, state.config.threshold)
            ? SIG_VALIDATION_SUCCESS_UINT
            : SIG_VALIDATION_FAILED_UINT;
    }

    /// @dev What the approvals of a prefixed signature sign: the root of final hashes and the root of proposal hashes
    ///      it names, each reached from this operation's own hash by its proof (`reached`): the last approval
    ///      `WeightedUserOperations(root)`, the others `WeightedProposals(proposalRoot)`.
    function _operationsHashes(bytes calldata signature, bytes32 proposalLeaf, bytes32 finalLeaf)
        private
        view
        returns (bool reached, bytes32 proposalHash, bytes32 finalHash)
    {
        (bool finalReached, bytes32 root, uint256 next) = _merkleRoot(signature, 1, finalLeaf);
        if (!finalReached) return (false, 0, 0);
        bytes32 proposalRoot;
        (reached, proposalRoot,) = _merkleRoot(signature, next, proposalLeaf);
        proposalHash = _hashTypedDataSansChainId(keccak256(abi.encode(PROPOSALS_TYPEHASH, proposalRoot)));
        finalHash = _hashTypedDataSansChainId(keccak256(abi.encode(USER_OPS_TYPEHASH, root)));
    }

    /// @dev Where a prefixed signature's approvals start, after its two proofs: its end when a proof doesn't fit in it,
    ///      so a malformed one holds no approval and soft-fails like a wrong one.
    function _proofsEnd(bytes calldata signature) private pure returns (uint256 end) {
        end = _proofEnd(signature, _proofEnd(signature, 1));
        if (end > signature.length) end = signature.length;
    }

    /// @dev Where the proof at `offset` (`root(32), count(1), count × node(32)`) ends, past the signature's own end
    ///      when it doesn't fit.
    function _proofEnd(bytes calldata signature, uint256 offset) private pure returns (uint256 end) {
        end = offset + 33;
        if (end <= signature.length) end += uint256(uint8(signature[end - 1])) * 32;
    }

    /// @dev The root of the proof at `offset`, whether `leaf`'s nodes lead to it, and where what follows starts.
    function _merkleRoot(bytes calldata signature, uint256 offset, bytes32 leaf)
        private
        pure
        returns (bool reached, bytes32 root, uint256 next)
    {
        next = _proofEnd(signature, offset);
        if (signature.length < next) return (false, bytes32(0), 0);
        root = bytes32(signature[offset:offset + 32]);
        bytes32 node = leaf;
        for (uint256 position = offset + 33; position < next; position += 32) {
            bytes32 sibling = bytes32(signature[position:position + 32]);
            node = node < sibling ? keccak256(abi.encode(node, sibling)) : keccak256(abi.encode(sibling, node));
        }
        reached = node == root;
    }

    function _hashForMode(bytes32 structHash, bool replayable) internal view returns (bytes32) {
        return replayable ? _hashTypedDataSansChainId(structHash) : _hashTypedData(structHash);
    }

    /// @notice ERC-1271 validation, also used for Kernel's install approvals. Owners sign Kernel's
    ///         hash wrapped with the install hash, so a new install, a threshold set or a weight
    ///         raised voids message and install approvals as it voids operation approvals, and
    ///         adding or removing an owner or lowering a weight keeps them. The wrapper
    ///         leaves out the chain: Kernel's hash already binds the account and, unless replayable,
    ///         the chain. Strictly ascending signers, ordering checked before weight is counted.
    function isValidSignatureWithSender(address, bytes32 hash, bytes calldata data)
        external
        view
        override
        returns (bytes4)
    {
        (AccountOwnersState memory state, bytes32 cfg) = _readFor(data);
        bytes32 bound = _hashTypedDataSansChainId(keccak256(abi.encode(MESSAGE_TYPEHASH, hash, state.installHash)));
        return
            _verifySorted(cfg, msg.sender, bound, data, state.config.threshold) ? ERC1271_MAGICVALUE : ERC1271_INVALID;
    }
}
