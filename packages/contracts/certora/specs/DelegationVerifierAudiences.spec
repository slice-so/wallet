import "DelegationVerifierArrays.spec";

rule audienceFields(env e, DelegationVerifier.AudienceScope[] entries) {
    require e.msg.value == 0;
    bytes32 expected = sites(entries);
    assert _hashAudienceScopes(e,entries) == expected;
}
