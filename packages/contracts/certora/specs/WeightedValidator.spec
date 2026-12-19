// Three iterations cover installs and removals through the tail of a three-owner list.
methods {
    function requested(bytes,address) external returns (uint24,uint24) envfree;
    function payloadHash(bytes) external returns (bytes32) envfree;
    function nextHash(bytes32,bytes32) external returns (bytes32) envfree;
    function changeHash(uint8,address,uint24) external returns (bytes32) envfree;

    // Only the storage effects of validation are in scope.
    function EIP712._hashTypedData(bytes32 h) internal returns (bytes32) => typed(h,true);
    function EIP712._hashTypedDataSansChainId(bytes32 h) internal returns (bytes32) => typed(h,false);
    function WeightedThresholdBase._recoverSigner(bytes32 id,address a,bytes32 digest,bytes calldata proof)
        internal returns (address) => NONDET;
}

ghost typed(bytes32,bool) returns bytes32;

// Only the six configuration methods may write, and only for the caller.
rule ownerIsolation(method f, address a, address probe) filtered { f -> !f.isView } {
    env e;
    calldataarg args;
    bool writer = f.selector == sig:onInstall(bytes).selector || f.selector == sig:onUninstall(bytes).selector ||
        f.selector == sig:addOwner(address,uint24).selector || f.selector == sig:removeOwner(address).selector ||
        f.selector == sig:setWeight(address,uint24).selector || f.selector == sig:setThreshold(uint24).selector;
    require a != e.msg.sender || !writer;
    mathint total = currentContract.weightedStorage[a].totalWeight;
    mathint threshold = currentContract.weightedStorage[a].threshold;
    address first = currentContract.weightedStorage[a].firstOwner;
    mathint count = currentContract.weightedStorage[a].ownerCount;
    bytes32 state = currentContract.configurationHash[a];
    bytes32 approval = currentContract.installHash[a];
    mathint weight = currentContract.owners[probe][a].weight;
    address next = currentContract.owners[probe][a].nextOwner;
    bool removed = currentContract.owners[probe][a].removed;
    f(e,args);
    assert total == currentContract.weightedStorage[a].totalWeight &&
        threshold == currentContract.weightedStorage[a].threshold &&
        first == currentContract.weightedStorage[a].firstOwner &&
        count == currentContract.weightedStorage[a].ownerCount &&
        state == currentContract.configurationHash[a] && approval == currentContract.installHash[a] &&
        weight == currentContract.owners[probe][a].weight &&
        next == currentContract.owners[probe][a].nextOwner &&
        removed == currentContract.owners[probe][a].removed;
}

// Independent of the list bound on addOwner.
invariant thresholdBounds(address a)
    (currentContract.weightedStorage[a].totalWeight == 0
        ? currentContract.weightedStorage[a].threshold == 0
        : currentContract.weightedStorage[a].threshold > 0 &&
          currentContract.weightedStorage[a].threshold <= currentContract.weightedStorage[a].totalWeight);

function live(address a, address owner) returns bool {
    return owner != 0 && owner != a && currentContract.owners[owner][a].weight > 0 &&
        !currentContract.owners[owner][a].removed;
}

function cleared(address a, address probe) returns bool {
    return currentContract.owners[probe][a].weight == 0 && currentContract.owners[probe][a].nextOwner == 0;
}

// A removed id may keep its mark, but no link or weight. The account terminates the list.
function agrees(address a, address probe) returns bool {
    mathint total = currentContract.weightedStorage[a].totalWeight;
    mathint count = currentContract.weightedStorage[a].ownerCount;
    address first = currentContract.weightedStorage[a].firstOwner;
    if (total == 0) {
        return first == 0 && count == 0 && cleared(a,probe) &&
            currentContract.weightedStorage[a].threshold == 0 &&
            currentContract.installHash[a] == to_bytes32(0) && currentContract.configurationHash[a] == to_bytes32(0);
    }
    if (!live(a,first)) { return false; }
    mathint firstWeight = currentContract.owners[first][a].weight;
    address second = currentContract.owners[first][a].nextOwner;
    bool headOrAbsent = probe == first || cleared(a,probe);
    if (second == a) { return count == 1 && firstWeight == total && headOrAbsent; }
    if (second == first || !live(a,second)) { return false; }
    mathint subtotal = firstWeight + currentContract.owners[second][a].weight;
    address third = currentContract.owners[second][a].nextOwner;
    bool accounted = headOrAbsent || probe == second;
    if (third == a) { return count == 2 && subtotal == total && accounted; }
    return count == 3 && third != first && third != second && live(a,third) &&
        currentContract.owners[third][a].nextOwner == a &&
        subtotal + currentContract.owners[third][a].weight == total && (accounted || probe == third);
}

// A targeted record must also agree before a change reads it. Only addition can
// grow an already installed list beyond the three slots checked above.
invariant recordsAgree(address a, address probe)
    agrees(a,probe)
    {
        preserved addOwner(address owner, uint24 weight) with (env e) {
            require a != e.msg.sender || currentContract.weightedStorage[a].ownerCount < 3;
        }
        preserved removeOwner(address owner) with (env e) {
            require a != e.msg.sender || agrees(a,owner);
        }
        preserved setWeight(address owner, uint24 weight) with (env e) {
            require a != e.msg.sender || agrees(a,owner);
        }
    }

// An arbitrary probe starts without authority. Its new weight must come from
// the matching array element, even if it used to be an owner before uninstall.
rule installedOwners(env e, bytes data, address probe) {
    address a = e.msg.sender;
    require cleared(a,probe);
    bool removed = currentContract.owners[probe][a].removed;
    onInstall(e,data);
    uint24 weight; uint24 threshold;
    weight,threshold = requested(data,probe);
    assert currentContract.owners[probe][a].weight == weight &&
        currentContract.owners[probe][a].removed == removed && (!removed || weight == 0);
    assert currentContract.weightedStorage[a].threshold == threshold;
    assert currentContract.installHash[a] == payloadHash(data) &&
        currentContract.configurationHash[a] == payloadHash(data);
}

function change(env e, uint8 action, address owner, uint24 amount) {
    if (action == 0) { addOwner(e,owner,amount); }
    else if (action == 1) { removeOwner(e,owner); }
    else if (action == 2) { setWeight(e,owner,amount); }
    else { setThreshold(e,amount); }
}

// A change names one address or none. Removing an id permanently bars its return.
rule explicitChanges(env e, uint8 action, address owner, uint24 amount, address probe) {
    address a = e.msg.sender;
    mathint threshold = currentContract.weightedStorage[a].threshold;
    mathint weight = currentContract.owners[probe][a].weight;
    bool removed = currentContract.owners[probe][a].removed;
    require !removed || weight == 0;
    change(e,action,owner,amount);
    bool targeted = probe == owner && action < 3;
    assert targeted => (!removed && (action == 0 ? weight == 0 : weight > 0));
    assert currentContract.owners[probe][a].weight == (targeted ? (action == 1 ? 0 : amount) : weight);
    assert currentContract.owners[probe][a].removed == (removed || (targeted && action == 1));
    assert currentContract.weightedStorage[a].threshold == (action >= 3 ? amount : threshold);
}

// An install starts with a 256/320/384-byte preimage. A subsequent step has
// a 64-byte preimage starting with its distinct parent. This gives induction
// witnesses for freshness without assuming an arbitrary storage word is a hash.
function hasHistory(bytes32 digest, bytes data, bytes32 parent, bytes32 callHash) returns bool {
    return ((data.length == 256 || data.length == 320 || data.length == 384) && digest == payloadHash(data)) ||
        (parent != digest && digest == nextHash(parent,callHash));
}

rule hashTransitions(env e, uint8 action, address owner, uint24 amount, bytes data, bytes32 parent, bytes32 priorCall) {
    address a = e.msg.sender;
    bytes32 state = currentContract.configurationHash[a];
    bytes32 approval = currentContract.installHash[a];
    bool rekey = action >= 3 || (action == 2 && amount > currentContract.owners[owner][a].weight);
    bytes32 callHash = changeHash(action,owner,amount);
    change(e,action,owner,amount);
    bytes32 newState = currentContract.configurationHash[a];
    bytes32 newApproval = currentContract.installHash[a];
    assert newState == nextHash(state,callHash);
    assert newApproval == (rekey ? nextHash(approval,callHash) : approval);
    assert hasHistory(state,data,parent,priorCall) => newState != state;
    assert rekey && hasHistory(approval,data,parent,priorCall) => newApproval != approval;
}

// Recovery calls the same uninstall, including when the account is already empty.
rule uninstallClears(env e, bytes data, address probe) {
    address a = e.msg.sender;
    // Build an executable call. The value transfer precedes the callback and
    // the Solidity ABI decoder limits dynamic lengths to uint64.
    require e.msg.value <= nativeBalances[a];
    require nativeBalances[currentContract] + e.msg.value < 2^256;
    require data.length < 2^64;
    require agrees(a,probe);
    bool removed = currentContract.owners[probe][a].removed;
    onUninstall@withrevert(e,data);
    assert !lastReverted;
    assert currentContract.weightedStorage[a].totalWeight == 0 && agrees(a,probe);
    assert currentContract.owners[probe][a].removed == removed;
}

// Compare the two installs themselves. Reusing the same eligible bytes restores
// the original approval hash, even when the caller intended a fresh start.
rule freshConfiguration(env e, bytes data, bytes replacement, address probe) {
    address a = e.msg.sender;
    require currentContract.weightedStorage[a].totalWeight == 0 && cleared(a,probe);
    onInstall(e,data);
    bytes32 original = currentContract.installHash[a];
    onUninstall(e,data);
    assert currentContract.weightedStorage[a].totalWeight == 0 && cleared(a,probe);
    onInstall(e,replacement);
    assert (currentContract.installHash[a] == original) <=> (data == replacement);
    uint24 weight; uint24 threshold;
    weight,threshold = requested(replacement,probe);
    assert currentContract.owners[probe][a].weight == weight &&
        currentContract.weightedStorage[a].threshold == threshold;
}

// A reverted callback rolls back all writes. Start with that retained live
// state and check the next install, independently of Kernel's own bookkeeping.
rule retainedConfigurationBlocksInstall(env e, bytes data) {
    require currentContract.weightedStorage[e.msg.sender].totalWeight > 0;
    onInstall@withrevert(e,data);
    assert lastReverted;
}
