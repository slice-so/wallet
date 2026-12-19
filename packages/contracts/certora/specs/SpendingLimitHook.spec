// Two iterations cover two limits, two calls and copies of up to two words.
// Hash inputs fit in 512 bytes. Context binding uses one limit.
// Unused slots start clear and removal clears them before an id can be reused.
methods {
    function installId(bytes) external returns (bytes32) envfree;
    function requested(bytes,uint256) external returns (uint256,address,uint256,uint48) envfree;
}

invariant budget(bytes32 id, address account, uint256 i)
    (i < currentContract.listLength[id][account]
        ? currentContract.spendingLimit[i][id][account].limit.period > 0 &&
          currentContract.spendingLimit[i][id][account].spent <= currentContract.spendingLimit[i][id][account].limit.allowance
        : currentContract.spendingLimit[i][id][account].spent == 0 &&
          currentContract.spendingLimit[i][id][account].window == 0);

// Installation rejects duplicate tokens, so lookup always finds the listed index.
invariant uniqueTokens(bytes32 id, address account, uint256 i, uint256 j)
    i < j && j < currentContract.listLength[id][account] =>
        currentContract.spendingLimit[i][id][account].limit.token !=
        currentContract.spendingLimit[j][id][account].limit.token;

// Configuration writes belong to the sender and the id at the start of the payload.
rule configurationIsolation(env e, bytes data, bytes32 id, address account, uint256 i, bool install) {
    env reader;
    require reader.msg.value == 0 && reader.msg.sender == e.msg.sender && reader.block.timestamp == e.block.timestamp;
    bytes32 changed; bytes32 before; bytes32 after;
    changed, before = configuration(reader, data, id, account, i);
    require account != e.msg.sender || changed != id;
    if (install) onInstall(e, data); else onUninstall(e, data);
    bytes32 ignored;
    ignored, after = configuration(reader, data, id, account, i);
    assert before == after;
}

// Settlement never spends a sibling grant or another account's funds.
rule spendingIsolation(env e, bytes32 changed, bytes context, bytes32 id, address account, uint256 i) {
    require account != e.msg.sender || changed != id;
    uint256 spent = currentContract.spendingLimit[i][id][account].spent;
    uint256 window = currentContract.spendingLimit[i][id][account].window;
    postCheck(e, changed, context);
    assert spent == currentContract.spendingLimit[i][id][account].spent &&
           window == currentContract.spendingLimit[i][id][account].window;
}

// The period is chosen at settlement. Only a matching window carries prior spending forward.
rule currentPeriod(env e, bytes32 id, bytes context, uint256 i) {
    env reader;
    require reader.msg.value == 0 && reader.msg.sender == e.msg.sender && reader.block.timestamp == e.block.timestamp;
    require i < currentContract.listLength[id][e.msg.sender];
    uint256 priorWindow = currentContract.spendingLimit[i][id][e.msg.sender].window;
    uint256 priorSpent = currentContract.spendingLimit[i][id][e.msg.sender].spent;
    postCheck(e, id, context);
    uint256 window; uint256 charge;
    window, charge = settlement(reader, id, context, i);
    mathint spent = charge + (priorWindow == window ? priorSpent : 0);
    assert currentContract.spendingLimit[i][id][e.msg.sender].window == window &&
           currentContract.spendingLimit[i][id][e.msg.sender].spent == spent;
}

// The account has one transient slot, shared by every permission.
rule noOverlap(env e, bytes32 id, address caller, uint256 value, bytes data) {
    env reader;
    require reader.msg.value == 0 && reader.msg.sender == e.msg.sender && reader.block.timestamp == e.block.timestamp;
    require active(reader, e.msg.sender) != to_bytes32(0);
    preCheck@withrevert(e, id, caller, value, data);
    assert lastReverted;
    onInstall@withrevert(e, data);
    assert lastReverted;
    onUninstall@withrevert(e, data);
    assert lastReverted;
}

// Starting a check binds its returned bytes to the permission.
rule bindsContext(env e, bytes32 id, address caller, uint256 value, bytes data) {
    env reader;
    require reader.msg.value == 0 && reader.msg.sender == e.msg.sender && reader.block.timestamp == e.block.timestamp;
    require currentContract.listLength[id][e.msg.sender] == 1;
    bytes context = preCheck(e, id, caller, value, data);
    assert matches(reader, e.msg.sender, id, context);
}

// Settlement requires the saved pair and consumes it exactly once.
rule consumesContext(env e, bytes32 id, bytes context) {
    env reader;
    require reader.msg.value == 0 && reader.msg.sender == e.msg.sender && reader.block.timestamp == e.block.timestamp;
    bool bound = matches(reader, e.msg.sender, id, context);
    postCheck(e, id, context);
    assert bound && active(reader, e.msg.sender) == to_bytes32(0);
}

// Kernel can drop the permission without completing cleanup. Even a replacement
// with fewer entries must not hide a retained limit or reset an active budget.
rule retainedConfigurationBlocksInstall(env e, bytes data) {
    require currentContract.listLength[installId(data)][e.msg.sender] != 0;
    onInstall@withrevert(e,data);
    assert lastReverted;
}

// Check both an arbitrary starting state and the actual cleanup path. Removal
// ignores the payload after the ID. The probe need not have been listed before.
rule freshConfiguration(env e, bytes data, uint256 i, bool cleanup) {
    env reader;
    require reader.msg.value == 0;
    address a = e.msg.sender;
    bytes32 id = installId(data);
    requireInvariant budget(id,a,i);
    if (cleanup) {
        onUninstall(e,data);
        assert currentContract.listLength[id][a] == 0;
    }
    onInstall(e,data);
    uint256 length; address token; uint256 allowance; uint48 period;
    length,token,allowance,period = requested@withrevert(data,i);
    assert !lastReverted && length > 0 && currentContract.listLength[id][a] == length;
    assert i < length => currentContract.spendingLimit[i][id][a].limit.token == token &&
        currentContract.spendingLimit[i][id][a].limit.allowance == allowance &&
        currentContract.spendingLimit[i][id][a].limit.period == period && period > 0;
    assert currentContract.spendingLimit[i][id][a].spent == 0 &&
        currentContract.spendingLimit[i][id][a].window == 0 && active(reader,a) == to_bytes32(0);
}
