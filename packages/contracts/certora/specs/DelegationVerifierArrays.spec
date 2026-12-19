methods {
    function textHash(string) external returns (bytes32) envfree;
}

// EIP-712 arrays are the hash of the ordered element hashes, without offsets or lengths.
function strings(string[] values) returns bytes32 {
    require values.length <= 2;
    if (values.length == 0) { return textHash(""); }
    if (values.length == 1) { return keccak256(keccak256(values[0])); }
    return keccak256(keccak256(values[0]),keccak256(values[1]));
}

function site(DelegationVerifier.AudienceScope entry) returns bytes32 {
    // keccak256("AudienceScope(string audience,string[] scopes)")
    bytes32 kind = to_bytes32(0xa1876e2f9ea4059d635412b88462345637350e5a41a7e6bf37a3076941fcdbe7);
    return keccak256(kind,keccak256(entry.audience),strings(entry.scopes));
}

function sites(DelegationVerifier.AudienceScope[] entries) returns bytes32 {
    require entries.length <= 2;
    if (entries.length == 0) { return textHash(""); }
    bytes32 first = site(entries[0]);
    if (entries.length == 1) { return keccak256(first); }
    return keccak256(first,site(entries[1]));
}
