// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {
    AccountOwnersStorage,
    WeightedValidatorStorage,
    accountOwner,
    accountOwnersStorage
} from "../../src/base/AccountOwners.sol";
import {FRAME, FRAME_ENTRY_POINT, LEANSPHINCS_VERIFIER, MODE_VERIFY, SECP256K1_VERIFIER} from "../utils/FrameTest.sol";

/// @dev Stands for the module that will validate EIP-8141's frames. An account that already exists adds it, and runs
///      it by DELEGATECALL. It verifies no signature: the protocol did, in the transaction's proof frames. It counts
///      the account's owners whose proofs the transaction holds, and reads nothing but the account's storage.
contract FrameModule {
    uint256 private constant ADDRESS_LENGTH = 20;
    address private immutable COMPOSITE_KEYS;
    address private immutable PASSKEYS;
    address private immutable PASSKEY_PROOFS;
    address private immutable LEANSPHINCS_KEYS;

    error NotApproved();

    /// @param compositeKeys Our verifier of composite keys, which the owners' ids name.
    /// @param passkeys Our verifier of passkeys.
    /// @param passkeyProofs The verifier proof frames check passkeys with: a pure function of its input.
    /// @param leanSphincsKeys Our verifier of leanSPHINCS keys, whose proofs the protocol checks itself.
    constructor(address compositeKeys, address passkeys, address passkeyProofs, address leanSphincsKeys) {
        COMPOSITE_KEYS = compositeKeys;
        PASSKEYS = passkeys;
        PASSKEY_PROOFS = passkeyProofs;
        LEANSPHINCS_KEYS = leanSphincsKeys;
    }

    /// @notice The account's VERIFY frame. Approves what the frame allows when enough of its owners signed.
    /// @param signers The owners that did, as ERC-7913 signers, in ascending order of their ids, so none counts twice.
    function validate(bytes[] calldata signers) external view returns (uint256) {
        (uint256 mode, uint256 allowedScope) = FRAME.frame();
        require(msg.sender == FRAME_ENTRY_POINT && mode == MODE_VERIFY, NotApproved());
        AccountOwnersStorage storage $ = accountOwnersStorage();
        WeightedValidatorStorage memory config = $.config;
        bytes32 hash = FRAME.sigHash();
        uint256 weight;
        address last;
        for (uint256 i; i < signers.length; i++) {
            address owner = signers[i].length == ADDRESS_LENGTH
                ? address(bytes20(signers[i]))
                : address(uint160(uint256(keccak256(signers[i]))));
            require(owner > last && _signed(signers[i], hash), NotApproved());
            last = owner;
            weight += accountOwner($, config, owner).weight;
        }
        require(config.threshold != 0 && weight >= config.threshold, NotApproved());
        return FRAME.approve(allowedScope);
    }

    /// @dev Whether the transaction proves that `signer` signed `hash`. For a composite key, that enough members did.
    function _signed(bytes calldata signer, bytes32 hash) private view returns (bool) {
        address verifier = address(bytes20(signer[:ADDRESS_LENGTH]));
        if (signer.length == ADDRESS_LENGTH) {
            return FRAME.hasClaim(SECP256K1_VERIFIER, bytes32(uint256(uint160(verifier))), hash);
        }
        bytes calldata key = signer[ADDRESS_LENGTH:];
        if (verifier != COMPOSITE_KEYS) {
            if (verifier == LEANSPHINCS_KEYS) verifier = LEANSPHINCS_VERIFIER;
            else if (verifier == PASSKEYS) verifier = PASSKEY_PROOFS;
            return FRAME.hasClaim(verifier, keccak256(key), hash);
        }
        uint256 missing = uint8(key[0]);
        if (missing == 0) return false;
        uint256 start = 2;
        for (uint256 left = uint8(key[1]); left != 0 && missing != 0; left--) {
            uint256 end = start + 2 + uint16(bytes2(key[start:start + 2]));
            if (_signed(key[start + 2:end], hash)) missing--;
            start = end;
        }
        return missing == 0;
    }

    function onInstall(bytes calldata) external payable {}
    function preCheck(bytes32, address, uint256, bytes calldata) external payable returns (bytes memory) {}
    function postCheck(bytes32, bytes calldata) external payable {}
}
