// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {GrantSignaturePolicy, GrantLimits} from "../../src/policies/GrantSignaturePolicy.sol";
import {SignatureDomain} from "../../src/policies/DomainSignaturePolicy.sol";

contract GrantSignaturePolicyHarness is GrantSignaturePolicy {
    bytes32 private constant GRANT = keccak256(
        "Delegation(string issuer,string delegate,AudienceScope[] audienceScopes,bytes32 id,uint64 epoch,uint64 validAfter,uint64 validUntil,uint32 maxRequestValiditySeconds,uint32 remainingDelegations,string delegateProfile,string[] requiredComponents,bytes32 parentGrantHash)AudienceScope(string audience,string[] scopes)"
    );

    function installId(bytes calldata data) external pure returns (bytes32) {
        return bytes32(data[:32]);
    }

    function stateOf(bytes32 id, address account, bytes32 probe) external view returns (bytes32) {
        return keccak256(
            abi.encode(
                configuration[id][account],
                limits[id][account],
                allowedAudience[probe][id][account],
                allowedScope[probe][id][account]
            )
        );
    }

    function _contains(bytes32[] memory list, bytes32 probe) private pure returns (bool) {
        for (uint256 i; i < list.length; ++i) {
            if (list[i] == probe) return true;
        }
        return false;
    }

    function grantDomain(bytes32 id, address account, uint256 index) public view returns (bool) {
        SignatureDomain memory domain = domains[index][id][account];
        return domain.nameHash == keccak256("ERC-8128 Delegation") && domain.versionHash == keccak256("1")
            && domain.verifyingContract == 0xb834E10D8CD7B7dC0b1CA71fe8522262591eEFB0;
    }

    function installed(bytes calldata data, bytes32 probe, uint256 index) external view returns (bool) {
        bytes32 id = bytes32(data[:32]);
        (uint48 expiry, GrantLimits memory supplied) = abi.decode(data[32:], (uint48, GrantLimits));
        Configuration memory config = configuration[id][msg.sender];
        Limits memory l = limits[id][msg.sender];
        return expiry != 0 && config.validUntil == expiry && config.domainCount == 1 && !config.retired
            && grantDomain(id, msg.sender, index) && l.anyAudience == supplied.anyAudience
            && l.anyScope == supplied.anyScope && l.anyAudience == (supplied.audiences.length == 0)
            && (!l.anyScope || supplied.scopes.length == 0) && l.maxSessionSeconds == supplied.maxSessionSeconds
            && l.maxRequestValiditySeconds != 0 && l.maxRequestValiditySeconds == supplied.maxRequestValiditySeconds
            && l.maxRemainingDelegations == supplied.maxRemainingDelegations
            && allowedAudience[probe][id][msg.sender] == _contains(supplied.audiences, probe)
            && allowedScope[probe][id][msg.sender] == _contains(supplied.scopes, probe);
    }

    // Read the flat wire format in bytes. Out-of-bounds slices or overflow invalidate the model check.
    function inspect(bytes32 id, bytes calldata slot, bytes32 entries, bytes32 sites)
        external
        view
        returns (bytes32 kind, bool replay, bytes32 body)
    {
        require(slot.length >= 480 && slot.length % 32 == 0);
        require(uint256(bytes32(slot[416:448])) == 448 && uint256(bytes32(slot[448:480])) == slot.length / 32 - 15);
        require(keccak256(slot[480:]) == entries);
        require(uint256(bytes32(slot[32:64])) < 2);
        Limits memory l = limits[id][msg.sender];
        uint256 start = uint256(bytes32(slot[192:224]));
        uint256 end = uint256(bytes32(slot[224:256]));
        require(uint256(bytes32(slot[160:192])) <= type(uint64).max);
        require(start < end && end <= configuration[id][msg.sender].validUntil);
        require(l.maxSessionSeconds == 0 || end <= start + l.maxSessionSeconds);
        require(uint256(bytes32(slot[256:288])) <= l.maxRequestValiditySeconds);
        require(uint256(bytes32(slot[288:320])) <= l.maxRemainingDelegations);
        kind = bytes32(slot[:32]);
        replay = uint256(bytes32(slot[32:64])) == 1;
        body = keccak256(bytes.concat(GRANT, slot[64:128], sites, slot[128:416]));
    }

    function entriesHash(bytes32[] calldata entries) external pure returns (bytes32) {
        return keccak256(abi.encodePacked(entries));
    }

    function sitesHash(bytes32 id, bytes32[] calldata entries) external view returns (bytes32) {
        bytes calldata items;
        assembly ("memory-safe") {
            items.offset := entries.offset
            items.length := mul(32, entries.length)
        }
        Limits memory l = limits[id][msg.sender];
        bytes32 first;
        bytes32 second;
        bytes32 third;
        (first, items) = _entry(id, items, l);
        if (items.length == 0) return keccak256(abi.encode(first));
        (second, items) = _entry(id, items, l);
        if (items.length == 0) return keccak256(abi.encode(first, second));
        (third, items) = _entry(id, items, l);
        require(items.length == 0);
        return keccak256(abi.encode(first, second, third));
    }

    function _entry(bytes32 id, bytes calldata items, Limits memory l) private view returns (bytes32, bytes calldata) {
        bytes32 kind = keccak256("AudienceScope(string audience,string[] scopes)");
        bytes32 site = bytes32(items[:32]);
        require(l.anyAudience || allowedAudience[site][id][msg.sender]);
        uint256 end = 64 + uint256(bytes32(items[32:64])) * 32;
        bytes calldata scopes = items[64:end];
        for (uint256 p; p < scopes.length; p += 32) {
            require(l.anyScope || allowedScope[bytes32(scopes[p:p + 32])][id][msg.sender]);
        }
        return (keccak256(abi.encode(kind, site, keccak256(scopes))), items[end:]);
    }

    function message(bytes32 id, bytes32 nested, uint256 index) external view returns (bytes32) {
        SignatureDomain memory d = domains[index][id][msg.sender];
        bytes32 kind = keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
        bytes32 domain = keccak256(abi.encode(kind, d.nameHash, d.versionHash, block.chainid, d.verifyingContract));
        return keccak256(abi.encodePacked(hex"1901", domain, nested));
    }
}
