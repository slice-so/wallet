// Assume the reader returns one canonical installed rule for its account, ID
// and key, and nothing elsewhere. Two iterations cover one condition with
// one comparison operand or up to two ONE_OF operands. Hashes fit in 512 bytes.
methods {
    function lookup(bytes32,bytes32,address) external returns (bytes) envfree;
    function ScopedCallPolicyHarness.encodedPermissions(bytes32 id, bytes32 key, address owner)
        internal returns (bytes memory) => installed(id, key, owner);
}

function installed(bytes32 id, bytes32 key, address owner) returns bytes {
    return lookup(id, key, owner);
}

// An accepted execution must satisfy the cap and the independent comparison
// at the installed offset, whether the target matched directly or by wildcard.
rule conditionedCallsAuthorized(env e, bytes32 id, address target, uint256 value, bytes input) {
    require checkCall(e, id, target, value, input);
    bool valid = authorized@withrevert(e, id, target, value, input);
    assert !lastReverted && valid;
}
