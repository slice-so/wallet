// Treat the two concatenations of full words as two 64-byte hashes. The outer
// hash prefixes the account and the inner hash combines the id and key.
methods {
    function ruleSlot(bytes32,bytes32,address) external returns (bytes32) envfree;
    function ScopedCallPolicy._permissionSlot(bytes32 id, bytes32 key, address account)
        internal returns (bytes32) => slotOf(id, key, account);
}

function slotOf(bytes32 id, bytes32 key, address account) returns bytes32 {
    return ruleSlot(id, key, account);
}
