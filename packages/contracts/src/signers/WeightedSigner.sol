// SPDX-License-Identifier: MIT
// Adapted from zerodevapp/kernel-7579-plugins at
// a868ce8b83ec7022bed7e959453a17a12b2d4c4d (PR #61).
// Changes: mixed-key approvals via the shared WeightedThresholdBase; every approval bound to the
// configuration hash, a salted hash of the install data, in place of upstream's configuration
// epoch, from canonically encoded data only, message approvals also to the permission id;
// Slice module name/domain; soft-fail unknown stateless message signers, matching
// the shared message verifier; uninstalling an empty configuration is a no-op; ids must have
// Kernel's permission-id shape; the permission id in SignerAdded/SignerRemoved, and
// ConfigurationInstalled/ConfigurationRemoved events; an only signer's record is derived from the
// configuration it equals, not stored. The reads answer as upstream's do; weights stay upstream's.
// Upstream's guardian names renamed for the permission's signers: `signers`, `SignerStorage`, events, errors.
// https://github.com/zerodevapp/kernel-7579-plugins/blob/a868ce8b83ec7022bed7e959453a17a12b2d4c4d/src/signers/WeightedECDSASigner.sol
pragma solidity ^0.8.0;

import {EIP712} from "solady/utils/EIP712.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {SignerBase} from "../kernel-7579-plugins/src/base/SignerBase.sol";
import {WeightedThresholdBase} from "../base/WeightedThresholdBase.sol";
import {
    ERC1271_MAGICVALUE,
    ERC1271_INVALID,
    SIG_VALIDATION_FAILED_UINT,
    SIG_VALIDATION_SUCCESS_UINT,
    MODULE_TYPE_SIGNER,
    MODULE_TYPE_STATELESS_VALIDATOR,
    MODULE_TYPE_STATELESS_VALIDATOR_WITH_SENDER
} from "../kernel-7579-plugins/src/types/Constants.sol";
import {
    IModule,
    IStatelessValidator,
    IStatelessValidatorWithSender
} from "../kernel-7579-plugins/src/interfaces/IERC7579Modules.sol";
import {SliceAccount} from "src/utils/SliceAccount.sol";

struct WeightedSignerStorage {
    uint24 totalWeight;
    uint24 threshold;
    address firstSigner;
    /// @dev Whether `firstSigner` is the only one. Its record is then what this one says, and isn't stored.
    bool single;
}

struct SignerStorage {
    uint24 weight;
    address nextSigner;
}

/// @title WeightedSigner
/// @author jacopo.eth
/// @notice Weighted key signers of one permission for Kernel v4 / EntryPoint v0.9.
/// @dev Install data is `abi.encode(address[] signers, uint24[] weights, uint24 threshold, bytes32 salt)`.
///      Every approval signs the configuration hash, the keccak of that data, as WeightedValidator's
///      do: other data voids earlier approvals, and the same data is accepted on every chain.
///      Reinstalling byte-identical data keeps them, so whoever installs picks a new salt for each
///      change. The stateless paths take the signers, weights and threshold the caller supplies.
contract WeightedSigner is
    EIP712,
    SignerBase,
    WeightedThresholdBase,
    IStatelessValidator,
    IStatelessValidatorWithSender
{
    // EIP712 typehash for the Proposal struct
    bytes32 private constant PROPOSAL_TYPEHASH =
        keccak256("Proposal(address account,bytes32 id,bytes callData,uint256 nonce,bytes32 configurationHash)");
    bytes32 private constant USER_OP_TYPEHASH =
        keccak256("WeightedUserOperation(bytes32 userOpHash,bytes32 configurationHash)");
    bytes32 private constant MESSAGE_TYPEHASH =
        keccak256("WeightedMessage(bytes32 id,bytes32 hash,bytes32 configurationHash)");
    uint256 private constant REPLAYABLE_MODE_MASK = uint256(0x40) << 248;

    error ZeroWeightSigner();
    error SignersNotSorted();
    error LengthMismatch();
    error EmptySigners();
    error ZeroThreshold();
    error SignerCannotBeSelf();
    error ZeroAddressSigner();
    error ZeroWeight();
    error SignerAlreadyEnabled();
    error ThresholdExceedsTotalWeight();
    error NonCanonicalConfiguration();
    error InvalidPermissionId(bytes32 id);

    function _revertZeroWeightSigner() internal pure override {
        revert ZeroWeightSigner();
    }

    function _revertSignersNotSorted() internal pure override {
        revert SignersNotSorted();
    }

    mapping(bytes32 id => mapping(address kernel => WeightedSignerStorage)) private _configurations;
    mapping(address signer => mapping(bytes32 id => mapping(address kernel => SignerStorage))) private _signerRecords;
    /// @notice The installed configuration's hash: the keccak of its install data. Zero when none is.
    mapping(bytes32 id => mapping(address kernel => bytes32)) public configurationHash;

    /// @notice A signer of permission `id`'s configuration on `kernel` installed, with its weight.
    event SignerAdded(bytes32 indexed id, address indexed signer, address indexed kernel, uint24 weight);
    /// @notice A signer of permission `id`'s configuration on `kernel` removed with it.
    event SignerRemoved(bytes32 indexed id, address indexed signer, address indexed kernel);
    /// @notice A permission's configuration installed: after its signers' `SignerAdded`, its
    ///         hash, threshold and total weight.
    event ConfigurationInstalled(
        bytes32 indexed id, address indexed kernel, bytes32 configurationHash, uint24 threshold, uint24 totalWeight
    );
    /// @notice A permission's configuration removed, after its signers' `SignerRemoved`.
    event ConfigurationRemoved(bytes32 indexed id, address indexed kernel, bytes32 configurationHash);

    function _domainNameAndVersion() internal pure override returns (string memory, string memory) {
        return ("WeightedSigner", "0.0.1");
    }

    /// @dev Kernel reaches a permission's modules with `bytes32(bytes4 permissionId)`, so an id with
    ///      any of its low 28 bytes set could never be used and is refused.
    function _signerOninstall(bytes32 id, bytes calldata _data) internal override {
        if (uint256(id) << 32 != 0) revert InvalidPermissionId(id);
        // Prevent reinstall without uninstall (would orphan old signers and corrupt totalWeight)
        if (_isInitialized(id, msg.sender)) revert AlreadyInitialized(msg.sender);

        (address[] memory _signers, uint24[] memory _weights, uint24 _threshold, bytes32 _salt) =
            abi.decode(_data, (address[], uint24[], uint24, bytes32));
        // Only the canonical encoding installs, so a configuration has one hash and unsalted or
        // padded data is refused rather than installed under a hash nobody chose.
        bytes32 configuration = keccak256(_data);
        require(
            keccak256(abi.encode(_signers, _weights, _threshold, _salt)) == configuration, NonCanonicalConfiguration()
        );
        configurationHash[id][msg.sender] = configuration;
        require(_signers.length == _weights.length, LengthMismatch());
        require(_signers.length > 0, EmptySigners());
        require(_threshold > 0, ZeroThreshold());

        WeightedSignerStorage memory config = WeightedSignerStorage({
            totalWeight: 0, threshold: _threshold, firstSigner: msg.sender, single: _signers.length == 1
        });
        bool logged = SliceAccount.isProxy(msg.sender);
        for (uint256 i = 0; i < _signers.length; i++) {
            require(_signers[i] != msg.sender, SignerCannotBeSelf());
            require(_signers[i] != address(0), ZeroAddressSigner());
            require(_weights[i] != 0, ZeroWeight());
            if (!config.single) {
                SignerStorage storage record = _signerRecords[_signers[i]][id][msg.sender];
                require(record.weight == 0, SignerAlreadyEnabled());
                (record.weight, record.nextSigner) = (_weights[i], config.firstSigner);
            }
            config.firstSigner = _signers[i];
            config.totalWeight += _weights[i];
            if (logged) emit SignerAdded(id, _signers[i], msg.sender, _weights[i]);
        }
        require(_threshold <= config.totalWeight, ThresholdExceedsTotalWeight());
        _configurations[id][msg.sender] = config;
        if (logged) emit ConfigurationInstalled(id, msg.sender, configuration, _threshold, config.totalWeight);
    }

    /// @dev An empty configuration uninstalls as a no-op, like the root's.
    function _signerOnUninstall(bytes32 id, bytes calldata) internal override {
        if (!_isInitialized(id, msg.sender)) return;
        bool logged = SliceAccount.isProxy(msg.sender);
        address currentSigner = _configurations[id][msg.sender].firstSigner;
        while (currentSigner != msg.sender) {
            (, address nextSigner) = signers(currentSigner, id, msg.sender);
            if (logged) emit SignerRemoved(id, currentSigner, msg.sender);
            delete _signerRecords[currentSigner][id][msg.sender];
            currentSigner = nextSigner;
        }
        delete _configurations[id][msg.sender];
        if (logged) emit ConfigurationRemoved(id, msg.sender, configurationHash[id][msg.sender]);
        delete configurationHash[id][msg.sender];
    }

    function isModuleType(uint256 moduleTypeId) external pure override(IModule, SignerBase) returns (bool) {
        return moduleTypeId == MODULE_TYPE_SIGNER || moduleTypeId == MODULE_TYPE_STATELESS_VALIDATOR
            || moduleTypeId == MODULE_TYPE_STATELESS_VALIDATOR_WITH_SENDER;
    }

    function _isInitialized(bytes32 id, address smartAccount) internal view returns (bool) {
        return _configurations[id][smartAccount].totalWeight != 0;
    }

    function weightedStorage(bytes32 id, address kernel)
        external
        view
        returns (uint24 totalWeight, uint24 threshold, address firstSigner)
    {
        WeightedSignerStorage storage config = _configurations[id][kernel];
        return (config.totalWeight, config.threshold, config.firstSigner);
    }

    function signers(address signer, bytes32 id, address kernel)
        public
        view
        returns (uint24 weight, address nextSigner)
    {
        WeightedSignerStorage storage config = _configurations[id][kernel];
        if (config.single) return signer == config.firstSigner ? (config.totalWeight, kernel) : (0, address(0));
        SignerStorage storage record = _signerRecords[signer][id][kernel];
        return (record.weight, record.nextSigner);
    }

    /// @notice Weight lookup for the base aggregation logic (cfg == permission id).
    function _weightOf(bytes32 cfg, address account, address signer) internal view override returns (uint256 weight) {
        (weight,) = signers(signer, cfg, account);
    }

    function checkUserOpSignature(bytes32 id, PackedUserOperation calldata userOp, bytes32 userOpHash)
        external
        payable
        override
        returns (uint256)
    {
        // Split signature scheme: first N-1 sigs cover the proposal and the last covers the
        // UserOperation hash. Both are EIP-712-bound to this configuration hash.
        bytes32 configuration = configurationHash[id][msg.sender];
        bool replayable = userOp.nonce & REPLAYABLE_MODE_MASK != 0;
        bytes32 proposalStructHash = keccak256(
            abi.encode(PROPOSAL_TYPEHASH, userOp.sender, id, keccak256(userOp.callData), userOp.nonce, configuration)
        );
        bytes32 proposalHash = _hashForMode(proposalStructHash, replayable);
        bytes32 finalHash = _hashForMode(keccak256(abi.encode(USER_OP_TYPEHASH, userOpHash, configuration)), replayable);
        uint256 threshold = _configurations[id][msg.sender].threshold;
        return _verifyUserOp(id, msg.sender, proposalHash, finalHash, userOp.signature, threshold)
            ? SIG_VALIDATION_SUCCESS_UINT
            : SIG_VALIDATION_FAILED_UINT;
    }

    function _hashForMode(bytes32 structHash, bool replayable) internal view returns (bytes32) {
        return replayable ? _hashTypedDataSansChainId(structHash) : _hashTypedData(structHash);
    }

    /// @notice Validates an ERC-1271 signature.
    /// @dev Signers sign Kernel's hash wrapped with the permission id and its configuration hash,
    ///      so installing other data voids earlier message approvals as it voids operation approvals.
    ///      The wrapper leaves out the chain: Kernel's hash already binds it unless replayable.
    ///      The requester (`sender`) is not checked: the signature authenticates the signers, not
    ///      who asks. A permission that must answer only some requesters needs a policy for it.
    function checkSignature(bytes32 id, address, bytes32 hash, bytes calldata sig)
        external
        view
        override
        returns (bytes4)
    {
        uint256 threshold = _configurations[id][msg.sender].threshold;
        bytes32 bound = _hashTypedDataSansChainId(
            keccak256(abi.encode(MESSAGE_TYPEHASH, id, hash, configurationHash[id][msg.sender]))
        );
        return _verifySorted(id, msg.sender, bound, sig, threshold) ? ERC1271_MAGICVALUE : ERC1271_INVALID;
    }

    function validateSignatureWithData(bytes32 hash, bytes calldata signature, bytes calldata data)
        external
        view
        override(IStatelessValidator)
        returns (bool)
    {
        (address[] memory signerList, uint24[] memory weights, uint24 threshold) =
            abi.decode(data, (address[], uint24[], uint24));
        return _validateStatelessSignature(hash, signature, signerList, weights, threshold);
    }

    function validateSignatureWithDataWithSender(address, bytes32 hash, bytes calldata signature, bytes calldata data)
        external
        view
        override(IStatelessValidatorWithSender)
        returns (bool)
    {
        (address[] memory signerList, uint24[] memory weights, uint24 threshold) =
            abi.decode(data, (address[], uint24[], uint24));
        return _validateStatelessSignature(hash, signature, signerList, weights, threshold);
    }

    // ==================== Stateless (memory-config) validation ====================
    // The installed/storage-backed paths (checkUserOpSignature / checkSignature) delegate to
    // WeightedThresholdBase. The stateless paths below use caller-provided memory signers, which
    // the base's storage-keyed _weightOf cannot serve, so they keep their own implementation.

    function _validateStatelessSignature(
        bytes32 hash,
        bytes calldata sig,
        address[] memory signerList,
        uint24[] memory weights,
        uint24 threshold
    ) internal view returns (bool) {
        if (threshold == 0 || signerList.length != weights.length) {
            return false;
        }

        uint256[] memory ends = _approvalEnds(sig);
        uint256 sigCount = ends.length;
        if (sigCount == 0) {
            return false;
        }

        uint256 totalWeight;
        address signer;
        address lastSigner = address(0);

        // Process all signatures except the last one
        for (uint256 i = 0; i < sigCount - 1; i++) {
            signer = _recoverMemorySigner(hash, _approval(sig, ends, i), signerList, weights);

            if (signer <= lastSigner) {
                return false;
            }
            lastSigner = signer;

            uint24 weight = _memoryWeightOf(signer, signerList, weights);
            if (weight == 0) {
                return false;
            }
            totalWeight += weight;
            // Reached before the last approval: the rest would be bytes no check reads.
            if (totalWeight >= threshold) {
                return false;
            }
        }

        // Process last signature
        signer = _recoverMemorySigner(hash, _approval(sig, ends, sigCount - 1), signerList, weights);
        if (signer <= lastSigner) {
            return false;
        }
        uint24 lastWeight = _memoryWeightOf(signer, signerList, weights);
        // If last signer has zero weight, return false (don't revert)
        if (lastWeight == 0) {
            return false;
        }
        totalWeight += lastWeight;
        if (totalWeight >= threshold) {
            return true;
        }

        return false;
    }

    /// @dev `_recoverSigner` for caller-provided signers: a key's verifier is called only for a listed signer.
    function _recoverMemorySigner(
        bytes32 hash,
        bytes calldata approval,
        address[] memory signerList,
        uint24[] memory weights
    ) internal view returns (address signer) {
        bool checked;
        (signer, checked) = _approvalSigner(hash, approval);
        if (!checked && (_memoryWeightOf(signer, signerList, weights) == 0 || !_verifiesKey(hash, approval))) {
            return address(0);
        }
    }

    function _memoryWeightOf(address signer, address[] memory signerList, uint24[] memory weights)
        internal
        pure
        returns (uint24)
    {
        for (uint256 i = 0; i < signerList.length; i++) {
            if (signerList[i] == signer) {
                return weights[i];
            }
        }
        return 0;
    }
}
