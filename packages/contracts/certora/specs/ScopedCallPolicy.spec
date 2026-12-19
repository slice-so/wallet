// One iteration covers a plain permission, a single call or a batch of at most
// one call. Hash inputs fit in 512 bytes. The isolation probe covers words 0 to 127.
// Authorization starts at the shared check for one decoded execution. Forbidden
// keys use one canonical plain entry. The status and forbidden slots are distinct.
methods {
    function status(bytes32,address) external returns (ScopedCallPolicy.Status) envfree;
}

// A successful signature check requires a live grant, regardless of the signature.
rule signatureRequiresLive(env e, bytes32 id, address sender, bytes32 digest, bytes signature) {
    checkSignaturePolicy(e, id, sender, digest, signature);
    assert status(id, e.msg.sender) == ScopedCallPolicy.Status.Live;
}

// Only the account may advance its grant, once on installation and once on removal.
rule lifecycle(method f, bytes32 id, address account) filtered { f -> !f.isView && f.selector != sig:checkCall(bytes32,address,uint256,bytes).selector } {
    env e;
    calldataarg args;
    ScopedCallPolicy.Status before = status(id, account);
    f(e, args);
    ScopedCallPolicy.Status after = status(id, account);
    assert before == after || (e.msg.sender == account &&
        ((f.selector == sig:onInstall(bytes).selector && before == ScopedCallPolicy.Status.NA && after == ScopedCallPolicy.Status.Live) ||
         (f.selector == sig:onUninstall(bytes).selector && before == ScopedCallPolicy.Status.Live && after == ScopedCallPolicy.Status.Deprecated)));
}

// Even an empty batch needs a live grant for the caller.
rule operationRequiresLive(env e, bytes32 id, ScopedCallPolicy.PackedUserOperation op) {
    checkUserOpPolicy(e, id, op);
    assert status(id, e.msg.sender) == ScopedCallPolicy.Status.Live;
}

// Neither the packed status slot nor a separate rule word may change for another pair.
rule configurationIsolation(env e, bytes data, bytes32 id, address account, bytes32 key, uint8 word, bool install) {
    env reader;
    require reader.msg.value == 0 && reader.msg.sender == e.msg.sender && reader.block.timestamp == e.block.timestamp;
    bytes32 changed; bytes32 before; bytes32 ruleBefore;
    changed, before, ruleBefore = configuration(reader, data, id, account, key, word);
    require account != e.msg.sender || changed != id;
    if (install) onInstall(e, data); else onUninstall(e, data);
    bytes32 ignored; bytes32 after; bytes32 ruleAfter;
    ignored, after, ruleAfter = configuration(reader, data, id, account, key, word);
    assert before == after && ruleBefore == ruleAfter;
}

// A single execution and every batch element must pass the same permission check.
rule callsAuthorized(env e, bytes32 id, address target, uint256 value, bytes input) {
    require checkCall(e, id, target, value, input);
    bool valid = authorized@withrevert(e, id, target, value, input);
    assert !lastReverted && valid;
}

// Installation cannot add a delegatecall key or an explicit rule for the account.
rule forbiddenKeys(env e, bytes32 id, bytes1 kind, address target, bytes4 selector,
                   address probe, bytes4 other, bool delegate) {
    env reader;
    require reader.msg.value == 0 && reader.msg.sender == e.msg.sender;
    bytes data = installation(reader, id, kind, target, selector, 0);
    require !forbidden(reader, id, probe, other, delegate);
    onInstall(e, data);
    assert kind == to_bytes1(0) && target != e.msg.sender;
    assert !forbidden(reader, id, probe, other, delegate);
}
