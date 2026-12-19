// One iteration covers a plain CALL permission with no value or comparisons.
// Hash inputs fit in 512 bytes. The status and rule slots are distinct.

import "ScopedSlots.spec";

// Both the query and stored selectors use the same 25-byte packed hash.
methods {
    function keyOf(bytes1,address,bytes4) external returns (bytes32) envfree;
    function ScopedCallPolicy._ruleHash(ScopedCallPolicy.CallType kind, address target, bytes4 selector)
        internal returns (bytes32) => packedKey(kind, target, selector);
}

function packedKey(bytes1 kind, address target, bytes4 selector) returns bytes32 {
    return keyOf(kind, target, selector);
}

// A named key reads back exactly its cap and parameters, including the zero cap
// and empty array of a plain permission. An unnamed key stays absent.
rule installedPermissions(env e, bytes32 id, address target, bytes4 selector,
                          bytes1 kind, address other, bytes4 probe) {
    env reader;
    require reader.msg.value == 0 && reader.msg.sender == e.msg.sender;
    bytes1 callType;
    require callType == to_bytes1(0);
    bytes data = installation(reader, id, callType, target, selector, 0);
    bytes32 key = keyOf(kind, other, probe);
    bytes32 named = keyOf(to_bytes1(0), target, selector);
    require key != named && absent(reader, id, key);
    onInstall(e, data);
    bool valid = readsPlain@withrevert(reader, id, named);
    assert !lastReverted && valid;
    bool empty = absent@withrevert(reader, id, key);
    assert !lastReverted && empty;
}
