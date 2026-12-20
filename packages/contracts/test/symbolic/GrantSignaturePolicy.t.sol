// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {GrantSignaturePolicy, GrantLimits} from "src/policies/GrantSignaturePolicy.sol";
import {DelegationVerifier} from "src/verification/DelegationVerifier.sol";
import {GrantWords} from "../GrantSignaturePolicy/GrantWords.sol";
import {DomainSignatureModel, DomainSignatureAccount} from "./DomainSignaturePolicy.t.sol";
import {DomainSignaturePolicy, SignatureDomain} from "src/policies/DomainSignaturePolicy.sol";

/// @custom:halmos --loop 16
contract GrantSignaturePolicySymbolic is DomainSignatureModel, GrantWords {
    GrantSignaturePolicy policy;
    DelegationVerifier constant verifier = DelegationVerifier(DELEGATION_VERIFIER);

    function setUp() public {
        policy = new GrantSignaturePolicy();
        vm.etch(ACCOUNT, type(DomainSignatureAccount).runtimeCode);
        vm.etch(DELEGATION_VERIFIER, type(DelegationVerifier).runtimeCode);
    }

    function install(uint48 expiry, GrantLimits memory limits) internal returns (bool ok) {
        vm.prank(ACCOUNT);
        (ok,) = address(policy).call(abi.encodeCall(policy.onInstall, (bytes.concat(ID, abi.encode(expiry, limits)))));
    }

    function defaults() internal pure returns (GrantLimits memory) {
        return GrantLimits(true, new bytes32[](0), true, new bytes32[](0), 0, type(uint32).max, type(uint32).max);
    }

    function grant(bytes32 audience) internal pure returns (DelegationVerifier.Delegation memory g) {
        g.audienceScopes = new DelegationVerifier.AudienceScope[](1);
        g.audienceScopes[0].audience = string(abi.encode(audience));
        g.validUntil = 100;
        g.maxRequestValiditySeconds = 1;
    }

    function evaluate(DelegationVerifier.Delegation memory g, bool replayable, bytes32 contents, address verifying)
        internal
        returns (uint256)
    {
        bytes32 kind = grantKind(replayable);
        (bytes32[11] memory fields, bytes32[] memory entries) = _grantWords(g);
        return decide(kind, replayable, contents, verifying, abi.encode(kind, replayable, fields, entries));
    }

    function grantKind(bool replayable) internal pure returns (bytes32) {
        return keccak256(
            abi.encodePacked(
                "TypedDataSign(Delegation contents,string name,string version,",
                replayable ? "" : "uint256 chainId,",
                "address verifyingContract,bytes32 salt)",
                "AudienceScope(string audience,string[] scopes)Delegation(string issuer,string delegate,AudienceScope[] audienceScopes,bytes32 id,uint64 epoch,uint64 validAfter,uint64 validUntil,uint32 maxRequestValiditySeconds,uint32 remainingDelegations,string delegateProfile,string[] requiredComponents,bytes32 parentGrantHash)"
            )
        );
    }

    function decide(bytes32 kind, bool replayable, bytes32 contents, address verifying, bytes memory slot)
        internal
        returns (uint256)
    {
        SignatureDomain memory domain = SignatureDomain(keccak256("ERC-8128 Delegation"), keccak256("1"), verifying);
        bytes32 hash = digest(domain, block.chainid, kind, contents, replayable);
        return decision(policy, ACCOUNT, ID, hash, slot);
    }

    function stringsHash(string[] memory values) internal pure returns (bytes32) {
        bytes memory hashes;
        for (uint256 i; i < values.length; i++) {
            hashes = bytes.concat(hashes, keccak256(bytes(values[i])));
        }
        return keccak256(hashes);
    }

    // Encode the typed grant independently of the policy slot.
    function grantHash(DelegationVerifier.Delegation memory g) internal pure returns (bytes32) {
        bytes memory entries;
        for (uint256 i; i < g.audienceScopes.length; i++) {
            DelegationVerifier.AudienceScope memory entry = g.audienceScopes[i];
            bytes32 entryHash = keccak256(
                abi.encode(
                    keccak256("AudienceScope(string audience,string[] scopes)"),
                    keccak256(bytes(entry.audience)),
                    stringsHash(entry.scopes)
                )
            );
            entries = bytes.concat(entries, entryHash);
        }
        bytes memory head = abi.encode(
            keccak256(GRANT_TYPE), keccak256(bytes(g.issuer)), keccak256(bytes(g.delegate)), keccak256(entries), g.id
        );
        bytes memory tail = abi.encode(
            g.epoch,
            g.validAfter,
            g.validUntil,
            g.maxRequestValiditySeconds,
            g.remainingDelegations,
            keccak256(bytes(g.delegateProfile)),
            stringsHash(g.requiredComponents),
            g.parentGrantHash
        );
        return keccak256(bytes.concat(head, tail));
    }

    function accepted(DelegationVerifier.Delegation memory g, uint48 expiry) internal returns (bool) {
        uint256 result = evaluate(g, false, grantHash(g), DELEGATION_VERIFIER);
        assert(result == 1 || result == uint256(expiry) << 160);
        return result != 1;
    }

    function check_moduleType(uint8 kind) public view {
        moduleType(policy, kind);
    }

    function restricted(bytes32 site, bytes32 action, uint32 cap) internal pure returns (GrantLimits memory limits) {
        limits = GrantLimits(false, new bytes32[](1), false, new bytes32[](1), 100 + uint64(cap), cap, cap);
        limits.audiences[0] = keccak256(abi.encode(site));
        limits.scopes[0] = keccak256(abi.encode(action));
    }

    function scopedGrant(bytes32 site, bytes32 action) internal pure returns (DelegationVerifier.Delegation memory g) {
        g = grant(site);
        g.audienceScopes[0].scopes = new string[](1);
        g.audienceScopes[0].scopes[0] = string(abi.encode(action));
    }

    function membership(address account, bytes32 id, GrantLimits memory list, bool allowed) internal view {
        bytes memory audience = abi.encodeCall(policy.allowedAudience, (list.audiences[0], id, account));
        bytes memory scope = abi.encodeCall(policy.allowedScope, (list.scopes[0], id, account));
        assert(uint256(bytes32(checkedRead(address(policy), audience, 32))) == (allowed ? 1 : 0));
        assert(uint256(bytes32(checkedRead(address(policy), scope, 32))) == (allowed ? 1 : 0));
    }

    function check_restrictedRetirement(bytes32 site, bytes32 action) public {
        GrantLimits memory limits = restricted(site, action, 1);
        inactiveUninstall(policy, ID);
        assert(install(100, limits));
        DelegationVerifier.Delegation memory g = scopedGrant(site, action);
        assert(accepted(g, 100));
        vm.prank(ACCOUNT);
        checkedWrite(address(policy), abi.encodeCall(policy.onUninstall, (abi.encode(ID))));
        membership(ACCOUNT, ID, limits, true);
        assert(!accepted(g, 100));
        inactiveUninstall(policy, ID);
        vm.prank(ACCOUNT);
        (bool ok, bytes memory reason) =
            address(policy).call(abi.encodeCall(policy.onInstall, (bytes.concat(ID, abi.encode(uint48(100), limits)))));
        assert(
            !ok
                && keccak256(reason)
                    == keccak256(abi.encodeWithSelector(DomainSignaturePolicy.RetiredId.selector, ID, ACCOUNT))
        );
        assert(!accepted(g, 100));
    }

    function check_isolation(bytes32 site, bytes32 action) public {
        address other = address(0xbbbb);
        bytes32 second = bytes4(0x05060708);
        vm.etch(other, type(DomainSignatureAccount).runtimeCode);
        GrantLimits memory first = restricted(site, action, 1);
        assert(install(200, first));
        assert(accepted(scopedGrant(site, action), 200));
        for (uint32 i = 1; i <= 3; i++) {
            address account = i == 1 ? ACCOUNT : other;
            bytes32 id = i == 2 ? ID : second;
            bytes32 newSite = site ^ bytes32(uint256(i));
            bytes32 newAction = action ^ bytes32(uint256(i));
            GrantLimits memory next = restricted(newSite, newAction, i + 1);
            vm.prank(account);
            checkedWrite(
                address(policy), abi.encodeCall(policy.onInstall, (bytes.concat(id, abi.encode(uint48(200), next))))
            );
            membership(account, id, next, true);
            membership(account, id, first, false);
            membership(ACCOUNT, ID, next, false);
            membership(ACCOUNT, ID, first, true);
            bytes memory data = checkedRead(address(policy), abi.encodeCall(policy.limits, (ID, ACCOUNT)), 160);
            assert(keccak256(data) == keccak256(abi.encode(101, 1, 1, false, false)));
            assert(accepted(scopedGrant(site, action), 200));
            assert(!accepted(scopedGrant(newSite, action), 200));
            assert(!accepted(scopedGrant(site, newAction), 200));
        }
        DelegationVerifier.Delegation memory g = scopedGrant(site, action);
        g.maxRequestValiditySeconds = 2;
        assert(!accepted(g, 200));
        g.maxRequestValiditySeconds = 1;
        g.remainingDelegations = 2;
        assert(!accepted(g, 200));
        g.remainingDelegations = 0;
        g.validUntil = 102;
        assert(!accepted(g, 200));
    }

    function check_removal(bytes32 audience) public {
        GrantLimits memory limits = defaults();
        limits.maxSessionSeconds = 100;
        assert(install(100, limits));
        DelegationVerifier.Delegation memory g = grant(audience);
        assert(accepted(g, 100));
        vm.prank(ACCOUNT);
        checkedWrite(address(policy), abi.encodeCall(policy.onUninstall, (abi.encode(ID))));
        bytes memory cleared = checkedRead(address(policy), abi.encodeCall(policy.limits, (ID, ACCOUNT)), 160);
        assert(keccak256(cleared) == keccak256(abi.encode(0, 0, 0, false, false)));
        bytes memory config = checkedRead(address(policy), abi.encodeCall(policy.configuration, (ID, ACCOUNT)), 96);
        assert(keccak256(config) == keccak256(abi.encode(0, 0, true)));
        assert(!accepted(g, 100));

        bytes memory data = abi.encode(uint48(100), limits);
        vm.prank(ACCOUNT);
        (bool ok, bytes memory reason) =
            address(policy).call(abi.encodeCall(policy.onInstall, (bytes.concat(ID, data))));
        assert(
            !ok
                && keccak256(reason)
                    == keccak256(abi.encodeWithSelector(DomainSignaturePolicy.RetiredId.selector, ID, ACCOUNT))
        );
        vm.prank(ACCOUNT);
        checkedWrite(
            address(policy), abi.encodeCall(policy.onInstall, (bytes.concat(bytes32(bytes4(0x05060708)), data)))
        );
    }

    // Empty and single-item lists must agree with the flags, with positive request and expiry limits.
    function check_install(bool anyAudience, bool anyScope, bool audience, bool scope, uint32 request, uint48 expiry)
        public
    {
        GrantLimits memory limits = GrantLimits(
            anyAudience, new bytes32[](audience ? 1 : 0), anyScope, new bytes32[](scope ? 1 : 0), 0, request, 0
        );
        assert(
            install(expiry, limits) == (anyAudience != audience && !(anyScope && scope) && request > 0 && expiry > 0)
        );
    }

    // A session must end after it starts, by expiry, and respect any nonzero duration cap.
    function check_session(uint64 start, uint64 end, uint64 cap, uint48 expiry) public {
        GrantLimits memory limits = defaults();
        limits.maxSessionSeconds = cap;
        bool ok = install(expiry, limits);
        assert(ok == (expiry != 0));
        DelegationVerifier.Delegation memory g = grant(0);
        g.validAfter = start;
        g.validUntil = end;
        assert(accepted(g, expiry) == (start < end && end <= expiry && (cap == 0 || uint256(start) + cap >= end)));
    }

    // Request duration and delegation depth have independent inclusive limits.
    function check_requestAndDepth(uint32 request, uint32 depth, uint32 maxRequest, uint32 maxDepth) public {
        GrantLimits memory limits = defaults();
        limits.maxRequestValiditySeconds = maxRequest;
        limits.maxRemainingDelegations = maxDepth;
        assert(install(100, limits) == (maxRequest != 0));
        DelegationVerifier.Delegation memory g = grant(0);
        g.maxRequestValiditySeconds = request;
        g.remainingDelegations = depth;
        assert(accepted(g, 100) == (maxRequest != 0 && request <= maxRequest && depth <= maxDepth));
    }

    // One audience and up to one scope, with wildcard, listed and sign-in-only permissions.
    function check_lists(
        bool anyAudience,
        bool anyScope,
        bool listed,
        bool scoped,
        bytes32 audience,
        bytes32 scope,
        bytes32 site,
        bytes32 action
    ) public {
        GrantLimits memory limits = defaults();
        bytes32 allowed = keccak256(abi.encode(site));
        bytes32 read = keccak256(abi.encode(action));
        if (!anyAudience) {
            limits.anyAudience = false;
            limits.audiences = new bytes32[](1);
            limits.audiences[0] = allowed;
        }
        limits.anyScope = anyScope;
        if (!anyScope && listed) {
            limits.scopes = new bytes32[](1);
            limits.scopes[0] = read;
        }
        assert(install(100, limits));
        DelegationVerifier.Delegation memory g = grant(audience);
        if (scoped) {
            g.audienceScopes[0].scopes = new string[](1);
            g.audienceScopes[0].scopes[0] = string(abi.encode(scope));
        }
        bool permitted = (anyAudience || audience == site) && (!scoped || anyScope || (listed && scope == action));
        assert(accepted(g, 100) == permitted);
    }

    // Reject zero audiences and check the second of two against the allowlist.
    function check_audiences(bytes32 first, bytes32 second, bytes32 other) public {
        GrantLimits memory limits = defaults();
        limits.anyAudience = false;
        limits.audiences = new bytes32[](2);
        limits.audiences[0] = keccak256(abi.encode(first));
        limits.audiences[1] = keccak256(abi.encode(second));
        assert(install(100, limits));
        DelegationVerifier.Delegation memory g = grant(first);
        g.audienceScopes = new DelegationVerifier.AudienceScope[](0);
        assert(!accepted(g, 100));
        g.audienceScopes = new DelegationVerifier.AudienceScope[](2);
        g.audienceScopes[0].audience = string(abi.encode(first));
        g.audienceScopes[1].audience = string(abi.encode(other));
        assert(accepted(g, 100) == (other == first || other == second));
    }

    function check_scopes(bool emptyFirst, bool emptySecond, bool secondAudience, bool secondScope, bool denied)
        public
    {
        GrantLimits memory limits = defaults();
        limits.anyAudience = false;
        limits.audiences = new bytes32[](2);
        limits.audiences[0] = keccak256("shop");
        limits.audiences[1] = keccak256("api");
        limits.anyScope = false;
        limits.scopes = new bytes32[](2);
        limits.scopes[0] = keccak256("read");
        limits.scopes[1] = keccak256("write");
        assert(install(100, limits));
        DelegationVerifier.Delegation memory g = grant(0);
        g.audienceScopes = new DelegationVerifier.AudienceScope[](2);
        g.audienceScopes[0].audience = "shop";
        g.audienceScopes[1].audience = "api";
        for (uint256 i; i < 2; i++) {
            if (i == 0 ? emptyFirst : emptySecond) continue;
            string[] memory scopes = new string[](2);
            scopes[0] = "read";
            scopes[1] = "write";
            if (denied && secondAudience == (i == 1)) scopes[secondScope ? 1 : 0] = "admin";
            g.audienceScopes[i].scopes = scopes;
        }
        assert(accepted(g, 100) == (!denied || (secondAudience ? emptySecond : emptyFirst)));
    }

    // One audience, its count and seven scopes occupy nine entry words.
    function check_longGrant(bytes32 audience) public {
        GrantLimits memory limits = defaults();
        limits.anyScope = false;
        limits.scopes = new bytes32[](7);
        DelegationVerifier.Delegation memory g = grant(audience);
        string[] memory scopes = new string[](7);
        for (uint256 i; i < scopes.length; i++) {
            scopes[i] = string(abi.encodePacked(bytes1(uint8(97 + i))));
            limits.scopes[i] = keccak256(bytes(scopes[i]));
        }
        g.audienceScopes[0].scopes = scopes;
        assert(install(100, limits));
        assert(accepted(g, 100));
        scopes[6] = "admin";
        assert(!accepted(g, 100));
    }

    // Two audiences, one scope and one required component, in both replay modes.
    function check_structHash(bytes32[9] memory data, uint64 epoch, uint32 depth, bool replayable) public {
        assert(install(100, defaults()));
        DelegationVerifier.Delegation memory g = grant(data[0]);
        g.issuer = string(abi.encode(data[1]));
        g.delegate = string(abi.encode(data[2]));
        g.id = data[3];
        g.epoch = epoch;
        g.remainingDelegations = depth;
        g.delegateProfile = string(abi.encode(data[4]));
        g.requiredComponents = new string[](1);
        g.requiredComponents[0] = string(abi.encode(data[5]));
        g.parentGrantHash = data[6];
        g.audienceScopes = new DelegationVerifier.AudienceScope[](2);
        g.audienceScopes[0].audience = string(abi.encode(data[0]));
        g.audienceScopes[1].audience = string(abi.encode(data[7]));
        g.audienceScopes[1].scopes = new string[](1);
        g.audienceScopes[1].scopes[0] = string(abi.encode(data[8]));
        bytes32 expected = grantHash(g);
        assert(expected == bytes32(checkedRead(address(verifier), abi.encodeCall(verifier.hashGrantStruct, (g)), 32)));
        assert(evaluate(g, replayable, expected, DELEGATION_VERIFIER) == uint256(100) << 160);
    }

    // A different message's struct hash or verifying contract cannot authorize the grant.
    function check_message(bytes32 body, address verifying, bool replayable, bytes32 id, uint64 chain) public {
        vm.chainId(chain);
        assert(install(100, defaults()));
        DelegationVerifier.Delegation memory g = grant(0);
        g.id = id;
        bool matches = body == grantHash(g) && verifying == DELEGATION_VERIFIER;
        assert(evaluate(g, replayable, body, verifying) == (matches ? uint256(100) << 160 : 1));
        refuseNote(g, replayable);
    }

    function refuseNote(DelegationVerifier.Delegation memory g, bool replayable) internal {
        bytes32 kind = keccak256(
            abi.encodePacked(
                "TypedDataSign(Note contents,string name,string version,",
                replayable ? "" : "uint256 chainId,",
                "address verifyingContract,bytes32 salt)Note(bytes32 id)"
            )
        );
        bytes32 note = keccak256(abi.encode(keccak256("Note(bytes32 id)"), g.id));
        (bytes32[11] memory fields, bytes32[] memory entries) = _grantWords(g);
        assert(decide(kind, replayable, note, DELEGATION_VERIFIER, abi.encode(kind, replayable, fields, entries)) == 1);
    }

    // Sign the raw words so a width violation alone must invalidate the grant.
    function check_widths(bytes32 id) public {
        assert(install(100, defaults()));
        DelegationVerifier.Delegation memory g = grant(0);
        g.id = id;
        (bytes32[11] memory f, bytes32[] memory entries) = _grantWords(g);
        bytes32 entry = keccak256(
            abi.encode(keccak256("AudienceScope(string audience,string[] scopes)"), entries[0], keccak256(""))
        );
        bytes memory head = abi.encode(keccak256(GRANT_TYPE), f[0], f[1], keccak256(abi.encode(entry)), id);
        bytes32 kind = grantKind(false);
        assert(
            decide(kind, false, grantHash(g), DELEGATION_VERIFIER, abi.encode(kind, false, f, entries))
                == uint256(100) << 160
        );
        for (uint256 i = 3; i <= 7; i++) {
            bytes32 original = f[i];
            f[i] |= bytes32(uint256(1) << (i < 6 ? 64 : 32));
            bytes32 body = keccak256(bytes.concat(head, abi.encode(f[3], f[4], f[5], f[6], f[7], f[8], f[9], f[10])));
            assert(decide(kind, false, body, DELEGATION_VERIFIER, abi.encode(kind, false, f, entries)) == 1);
            f[i] = original;
        }
    }

    // A slot with no entry words returns failure for every declared length, including full-width counts.
    function check_entryCount(uint256 count) public {
        assert(install(100, defaults()));
        bytes32[11] memory fields;
        bytes memory slot = abi.encode(grantKind(false), false, fields, uint256(448), count);
        assert(decision(policy, ACCOUNT, ID, bytes32(0), slot) == 1);
    }

    function check_malformed() public {
        assert(install(100, defaults()));
        DelegationVerifier.Delegation memory g = grant(0);
        (bytes32[11] memory f, bytes32[] memory entries) = _grantWords(g);
        bytes32 kind = grantKind(false);
        bytes32 body = grantHash(g);
        bytes memory good = abi.encode(kind, false, f, entries);
        assert(decide(kind, false, body, DELEGATION_VERIFIER, good) == uint256(100) << 160);
        assert(decide(kind, false, body, DELEGATION_VERIFIER, "") == 1);
        assert(decide(kind, false, body, DELEGATION_VERIFIER, bytes.concat(good, hex"00")) == 1);
        assert(decide(kind, false, body, DELEGATION_VERIFIER, abi.encode(kind, 2, f, entries)) == 1);
        bytes memory head = abi.encode(kind, false, f);
        assert(
            decide(kind, false, body, DELEGATION_VERIFIER, bytes.concat(head, abi.encode(480, 0, 2, entries[0], 0)))
                == 1
        );
        assert(
            decide(kind, false, body, DELEGATION_VERIFIER, bytes.concat(head, abi.encode(448, 3, entries[0], 0))) == 1
        );
        entries[1] = bytes32(type(uint256).max);
        assert(decide(kind, false, body, DELEGATION_VERIFIER, abi.encode(kind, false, f, entries)) == 1);
        entries = new bytes32[](3);
        entries[0] = keccak256(abi.encode(bytes32(0)));
        assert(decide(kind, false, body, DELEGATION_VERIFIER, abi.encode(kind, false, f, entries)) == 1);
    }

    // A sign-in permission refuses the sampled user operations.
    /// @custom:halmos --default-bytes-lengths 1
    function check_noOperations(PackedUserOperation calldata op) public {
        assert(install(100, defaults()));
        refuseOperations(policy, op);
    }

    function reach_moduleType(uint8 kind) public view {
        check_moduleType(kind);
        assert(false);
    }
}
