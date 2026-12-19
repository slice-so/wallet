// Certora exposes the private function through an instrumented external entry point.
// Check the production parser without the summary used for the enclosing grant.
rule audienceScopesBound(env e, bytes32 id, bytes32[] entries) {
    require entries.length <= 6;
    bool permitted; bytes32 digest;
    permitted,digest = _audienceScopes(e,id,entries);
    require permitted;
    bytes32 expected = sitesHash@withrevert(e,id,entries);
    assert !lastReverted && digest == expected;
}
