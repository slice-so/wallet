// Nine iterations cover a value-only encoding (96 bytes) and one comparison
// with one operand (288 bytes). Hash inputs fit in 512 bytes. The arbitrary
// nonzero keys identify separate storage paths outside the packed header.
import "ScopedSlots.spec";

// The writer preserves every byte it receives and leaves an unnamed key absent.
rule storedParameters(env e, bytes32 id, bytes32 key, bytes32 probe, bytes ruleBytes, uint256 i) {
    require e.msg.value == 0;
    require key != to_bytes32(0) && probe != to_bytes32(0) && key != probe;
    require ruleBytes.length == 96 || ruleBytes.length == 288;
    require absent(e, id, key) && absent(e, id, probe);
    require i * 32 < ruleBytes.length;
    store(e, id, key, ruleBytes);
    bool valid = sameWord@withrevert(e, id, key, ruleBytes, i);
    assert !lastReverted && valid;
    bool empty = absent@withrevert(e, id, probe);
    assert !lastReverted && empty;
}
