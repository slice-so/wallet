// Two iterations per install, add, remove, lookup and execution loop. The counters
// span arbitrarily many transactions. External reads have arbitrary answers and
// no storage effects. SlicerRegistryCalls checks the execution paths separately.
methods {
    function permission(bytes) external returns (bytes32) envfree;
}

// Count actual bit transitions, including a removal and re-add in one update.
ghost mapping(bytes32 => mapping(address => mathint)) selectedCount {
    init_state axiom forall bytes32 id. forall address a. selectedCount[id][a] == 0;
}
ghost mapping(address => mathint) liveCount {
    init_state axiom forall address a. liveCount[a] == 0;
}

hook Sstore currentContract.scopes[KEY bytes32 id][KEY address a].selected[KEY uint256 store] bool next (bool prior) {
    selectedCount[id][a] = selectedCount[id][a] + (next ? 1 : 0) - (prior ? 1 : 0);
}

hook Sstore currentContract.initialized[KEY bytes32 id][KEY address a] bool next (bool prior) {
    liveCount[a] = liveCount[a] + (next ? 1 : 0) - (prior ? 1 : 0);
}

invariant selectionCount(bytes32 id, address a)
    currentContract.scopes[id][a].count == selectedCount[id][a];

invariant installationCount(address a)
    currentContract.installations[a] == liveCount[a];

// Every writer belongs to the account. Even read-like callbacks are included.
rule accountIsolation(method f, address a, bytes32 id, uint256 store) filtered { f -> !f.isView } {
    env e;
    calldataarg args;
    require a != e.msg.sender;
    bool live = currentContract.initialized[id][a];
    mathint total = currentContract.installations[a];
    mathint size = currentContract.scopes[id][a].count;
    bool member = currentContract.scopes[id][a].selected[store];
    f(e,args);
    assert live == currentContract.initialized[id][a] && total == currentContract.installations[a] &&
           size == currentContract.scopes[id][a].count && member == currentContract.scopes[id][a].selected[store];
}

// A scope persists even after removal. A retired permission can never become live again.
rule scopePersists(method f, bytes32 id, address a) filtered { f -> !f.isView } {
    env e;
    calldataarg args;
    requireInvariant selectionCount(id,a);
    require currentContract.scopes[id][a].count > 0;
    bool live = currentContract.initialized[id][a];
    f(e,args);
    assert currentContract.scopes[id][a].count > 0 && selectedCount[id][a] > 0;
    assert !live => !currentContract.initialized[id][a];
}

rule uninstallClears(env e, bytes data) {
    bytes32 id = permission(data);
    address a = e.msg.sender;
    bool live = currentContract.initialized[id][a];
    mathint size = currentContract.scopes[id][a].count;
    onUninstall(e,data);
    assert live && !currentContract.initialized[id][a] && currentContract.scopes[id][a].count == size;
}

// The ID prefix may be followed by any payload, including a replacement selection.
rule retiredIdBlocksInstall(env e, bytes data) {
    bytes32 id = permission(data);
    require !currentContract.initialized[id][e.msg.sender] && currentContract.scopes[id][e.msg.sender].count > 0;
    onInstall@withrevert(e,data);
    assert lastReverted;
}
