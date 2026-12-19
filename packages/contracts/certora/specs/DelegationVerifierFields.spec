import "DelegationVerifierArrays.spec";

methods {
    function DelegationVerifier._hashAudienceScopes(DelegationVerifier.AudienceScope[] calldata entries)
        internal returns (bytes32) => recordSites(entries);
}

// Each invocation has exactly one immutable AudienceScope[] in calldata.
// Its fold, verified in audienceFields, is arbitrary here. Check that the
// call receives its full length and that the returned word occupies field 3.
ghost bool checked;
ghost mathint audienceCount;
ghost bytes32 arrayHash;

function recordSites(DelegationVerifier.AudienceScope[] entries) returns bytes32 {
    checked = true;
    audienceCount = entries.length;
    return arrayHash;
}

function contents(DelegationVerifier.Delegation g) returns bytes32 {
    // keccak256("Delegation(string issuer,string delegate,AudienceScope[] audienceScopes,bytes32 id,uint64 epoch,uint64 validAfter,uint64 validUntil,uint32 maxRequestValiditySeconds,uint32 remainingDelegations,string delegateProfile,string[] requiredComponents,bytes32 parentGrantHash)AudienceScope(string audience,string[] scopes)")
    bytes32 kind = to_bytes32(0x3b90bd1fb352c658a84406b20fb4cc9351b4f9e4c0ff41acf80b2837ac88e4b5);
    return keccak256(kind,keccak256(g.issuer),keccak256(g.delegate),arrayHash,g.id,g.epoch,g.validAfter,g.validUntil,
        g.maxRequestValiditySeconds,g.remainingDelegations,keccak256(g.delegateProfile),strings(g.requiredComponents),
        g.parentGrantHash);
}

rule grantFields(env e, DelegationVerifier.Delegation g) {
    require e.msg.value == 0;
    require g.audienceScopes.length <= 2;
    require g.audienceScopes.length > 0 => g.audienceScopes[0].scopes.length <= 2;
    require g.audienceScopes.length > 1 => g.audienceScopes[1].scopes.length <= 2;
    checked = false;
    bytes32 expected = contents(g);
    bytes32 actual = hashGrantStruct(e,g);
    assert checked && audienceCount == g.audienceScopes.length;
    assert actual == expected;
}
