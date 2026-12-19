// Dynamic hash inputs are bounded at 512 bytes. The account supplies the signed operation.
methods {
    // EntryPoint supplies an arbitrary current operation hash without changing storage.
    function _.getCurrentUserOpHash() external => NONDET;
}

// Only installation advances the epoch. Removing a policy preserves its counter.
rule epochMonotone(method f, bytes32 id, address account) filtered { f -> !f.isView } {
    env e;
    calldataarg args;
    mathint before = currentContract._configs[id][account].epoch;
    bool installed = currentContract._configs[id][account].delay != 0;
    f(e, args);
    mathint after = currentContract._configs[id][account].epoch;
    assert after == before + ((!installed && currentContract._configs[id][account].delay != 0) ? 1 : 0);
}

// A proposal can start once. Neither terminal state can be reopened or overwritten.
rule proposalLifecycle(method f, bytes32 key, bytes32 id, address account) filtered { f -> !f.isView } {
    env e;
    calldataarg args;
    uint8 prior = assert_uint8(currentContract._proposals[key][id][account].status);
    mathint start = currentContract._proposals[key][id][account].validAfter;
    mathint end = currentContract._proposals[key][id][account].validUntil;
    mathint epoch = currentContract._proposals[key][id][account].epoch;
    f(e,args);
    uint8 next = assert_uint8(currentContract._proposals[key][id][account].status);
    assert prior == next || (prior == 0 && next == 1) || (prior == 1 && (next == 2 || next == 3));
    assert prior != 0 => (start == currentContract._proposals[key][id][account].validAfter &&
        end == currentContract._proposals[key][id][account].validUntil &&
        epoch == currentContract._proposals[key][id][account].epoch);
}

// Only the account or its enabled guardian can move a pending proposal to Cancelled.
rule cancellationAuthority(env e, bytes32 id, address account, bytes data, uint256 nonce) {
    bytes32 key = computeUserOpKey(e, account, data, nonce);
    address guardian = currentContract._guardians[id][account];
    uint8 status = assert_uint8(currentContract._proposals[key][id][account].status);
    cancelProposal(e,id,account,data,nonce);
    assert e.msg.sender == account || (guardian != 0 && e.msg.sender == guardian);
    assert status == 1 && assert_uint8(currentContract._proposals[key][id][account].status) == 3;
}

// The delay starts at creation and the resulting window belongs to this installation.
rule creationWindow(env e, bytes32 id, bytes data, uint256 nonce) {
    address a = e.msg.sender;
    bytes32 key = computeUserOpKey(e,a,data,nonce);
    mathint delay = currentContract._configs[id][a].delay;
    mathint duration = currentContract._configs[id][a].expirationPeriod;
    mathint epoch = currentContract._configs[id][a].epoch;
    uint8 status = assert_uint8(currentContract._proposals[key][id][a].status);
    createProposal(e,id,data,nonce);
    assert status == 0 && assert_uint8(currentContract._proposals[key][id][a].status) == 1;
    assert currentContract._proposals[key][id][a].epoch == epoch && delay > 0;
    assert currentContract._proposals[key][id][a].validAfter == e.block.timestamp + delay;
    assert currentContract._proposals[key][id][a].validUntil == e.block.timestamp + delay + duration;
}

// EntryPoint enforces the returned bounds and rolls back an out-of-window operation.
// Execution consumes the current pending proposal and returns both bounds unchanged.
rule executionWindow(env e, bytes32 id, TimelockPolicy.PackedUserOperation op) {
    address a = e.msg.sender;
    bytes32 key = computeUserOpKey(e,op.sender,op.callData,op.nonce);
    uint8 prior = assert_uint8(currentContract._proposals[key][id][a].status);
    mathint start = currentContract._proposals[key][id][a].validAfter;
    mathint end = currentContract._proposals[key][id][a].validUntil;
    mathint epoch = currentContract._proposals[key][id][a].epoch;
    mathint active = currentContract._configs[id][a].epoch;
    uint256 result = checkUserOpPolicy(e,id,op);
    uint8 next = assert_uint8(currentContract._proposals[key][id][a].status);
    bool executed = (result != 0 && result != 1) || prior != next;
    assert executed => prior == 1 && next == 2 && epoch == active && op.sender == a;
    assert executed => result == start * 2^208 + end * 2^160;
}

// The first configuration read checks whether the id decoded by the base is installed.
ghost bool checking;
persistent ghost bool observed;
persistent ghost bytes32 checkedId;
hook Sload uint48 value currentContract._configs[KEY bytes32 id][KEY address a].delay {
    if (checking && !observed) {
        checkedId = id;
        observed = true;
    }
}

// Install and removal leave every pair outside the checked id and caller unchanged.
rule configIsolation(env e, bytes data, bool install, bytes32 id, address a) {
    mathint epoch = currentContract._configs[id][a].epoch;
    mathint delay = currentContract._configs[id][a].delay;
    mathint duration = currentContract._configs[id][a].expirationPeriod;
    address guardian = currentContract._guardians[id][a];
    address point = currentContract._otherEntryPoints[id][a];
    checking = true;
    observed = false;
    if (install) { onInstall(e,data); } else { onUninstall(e,data); }
    checking = false;
    assert observed;
    require id != checkedId || a != e.msg.sender;
    assert epoch == currentContract._configs[id][a].epoch && delay == currentContract._configs[id][a].delay &&
        duration == currentContract._configs[id][a].expirationPeriod &&
        guardian == currentContract._guardians[id][a] && point == currentContract._otherEntryPoints[id][a];
}

// Even a guardian acts only on the named account. Other pairs keep their entire proposal.
rule proposalIsolation(env e, bytes32 id, address a, bytes32 key, bytes32 target, address wallet,
                       bytes data, uint256 nonce, TimelockPolicy.PackedUserOperation op, uint8 action) {
    require id != target || a != wallet;
    uint8 status = assert_uint8(currentContract._proposals[key][id][a].status);
    mathint start = currentContract._proposals[key][id][a].validAfter;
    mathint end = currentContract._proposals[key][id][a].validUntil;
    mathint epoch = currentContract._proposals[key][id][a].epoch;
    if (action == 0) { cancelProposal(e,target,wallet,data,nonce); }
    else {
        require wallet == e.msg.sender;
        if (action == 1) { createProposal(e,target,data,nonce); }
        else { checkUserOpPolicy(e,target,op); }
    }
    assert status == assert_uint8(currentContract._proposals[key][id][a].status) &&
        start == currentContract._proposals[key][id][a].validAfter &&
        end == currentContract._proposals[key][id][a].validUntil &&
        epoch == currentContract._proposals[key][id][a].epoch;
}

// Read the first word as one unit. The base decodes it as an id before checking
// installation, even on a reverting removal. Only the observed word survives.
// Validation runs from the original storage, independent of the decoding call.
rule noAccountCharge(env e, bytes32 id, TimelockPolicy.PackedUserOperation op) {
    require to_mathint(assert_uint256(op.gasFees)) % 2^128 != 0;
    storage initial = lastStorage;
    if (op.paymasterAndData.length >= 52) {
        env decoder;
        require decoder.msg.value == 0;
        checking = true;
        observed = false;
        onUninstall@withrevert(decoder,op.paymasterAndData);
        assert observed;
        require assert_uint256(checkedId) < 2^96;
    }
    uint256 result = checkUserOpPolicy(e,id,op) at initial;
    assert result == 1;
}
