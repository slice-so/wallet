// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {DelegationVerifier} from "../../src/verification/DelegationVerifier.sol";
import {WeightedOwnersFixture} from "../WeightedOwners/WeightedOwnersFixture.sol";
import {GrantWords} from "./GrantWords.sol";

/// @dev A Kernel account's ERC-8395 grant as `@slicekit/wallet` signs it: the grant's EIP-712 hash, the explicit-mode
///      `TypedDataSign` digest its signer approves, GrantSignaturePolicy's slot and the ERC-7739 tail.
abstract contract GrantSigningFixture is WeightedOwnersFixture, GrantWords {
    /// @dev The grant type, its referenced types sorted, as viem and the wallet give it.
    bytes internal constant SORTED_GRANT_TYPE =
        "AudienceScope(string audience,string[] scopes)Delegation(string issuer,string delegate,AudienceScope[] audienceScopes,bytes32 id,uint64 epoch,uint64 validAfter,uint64 validUntil,uint32 maxRequestValiditySeconds,uint32 remainingDelegations,string delegateProfile,string[] requiredComponents,bytes32 parentGrantHash)";

    struct Grant {
        bytes32 hash;
        bytes32 digest;
        bytes slot;
        bytes trailer;
    }

    /// @dev `delegation` as `account` signs it.
    function _accountGrant(address account, DelegationVerifier.Delegation memory delegation)
        internal
        view
        returns (Grant memory grant)
    {
        bytes32 contents = DelegationVerifier(DELEGATION_VERIFIER).hashGrantStruct(delegation);
        bytes32 domain = keccak256(
            abi.encode(
                DOMAIN_TYPEHASH, keccak256("ERC-8128 Delegation"), keccak256("1"), block.chainid, DELEGATION_VERIFIER
            )
        );
        bytes32 nestedType = keccak256(
            abi.encodePacked(
                "TypedDataSign(Delegation contents,string name,string version,uint256 chainId,address verifyingContract,bytes32 salt)",
                SORTED_GRANT_TYPE
            )
        );
        bytes32 nested = keccak256(
            abi.encode(
                nestedType, contents, keccak256("Kernel"), keccak256("0.4.0"), block.chainid, account, bytes32(0)
            )
        );
        grant.hash = _typedDataHash(domain, contents);
        grant.digest = _typedDataHash(domain, nested);
        // Explicit mode: the description ends with the contents' name.
        bytes memory description = bytes.concat(SORTED_GRANT_TYPE, "Delegation");
        grant.trailer = abi.encodePacked(domain, contents, description, uint16(description.length));
        (bytes32[11] memory fields, bytes32[] memory entries) = _grantWords(delegation);
        grant.slot = abi.encode(nestedType, false, fields, entries);
    }
}
