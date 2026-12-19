// One non-plain CALL permission with at most one comparison and one operand.
// One iteration covers each list and hashes fit in 512 bytes. Record
// the writer arguments here. The storage rule checks that writer and reader.
import "ScopedSlots.spec";
methods {
    function ScopedCallPolicy.setPermission(bytes32 id, bytes32 key, address account, bytes memory data)
        internal => record(id, key, account, data);
}

ghost bool written;
ghost bytes32 writtenId;
ghost bytes32 writtenKey;
ghost address writtenAccount;
ghost uint256 index;
ghost mathint size;
ghost bytes1 observedByte;

function record(bytes32 id, bytes32 key, address account, bytes data) {
    assert !written;
    written = true;
    writtenId = id;
    writtenKey = key;
    writtenAccount = account;
    size = data.length;
    if (index < size) {
        observedByte = data[index];
    }
}

// Installation sends exactly the named key, cap and comparison to the rule writer.
rule installedParameters(env e, bytes data, uint256 i) {
    env reader;
    require reader.msg.value == 0;
    bytes32 id; bytes32 key; bytes expected;
    id, key, expected = requested(reader, data);
    require i < expected.length;
    index = i;
    written = false;
    onInstall(e, data);
    assert written && writtenId == id && writtenAccount == e.msg.sender && writtenKey == key &&
           size == expected.length && observedByte == expected[i];
}
