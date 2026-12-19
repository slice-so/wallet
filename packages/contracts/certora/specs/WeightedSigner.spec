// The loop bound covers up to three members or approvals. Hash inputs are bounded at 512 bytes.
methods {
    function signers(address,bytes32,address) external returns (uint24,address) envfree;
    // Domain hashing supplies arbitrary digests. Only quorum accounting uses them here.
    function EIP712._hashTypedData(bytes32 h) internal returns (bytes32) => typed(h,true);
    function EIP712._hashTypedDataSansChainId(bytes32 h) internal returns (bytes32) => typed(h,false);
    // Treat recovery and external key verification together as an uninterpreted
    // signer for each digest and approval position. Zero represents a failed verification.
    function WeightedThresholdBase._recoverSigner(bytes32 id,address a,bytes32 digest,bytes calldata proof)
        internal returns (address) => recordApproval(id,a,digest);
}

ghost typed(bytes32,bool) returns bytes32;
ghost mathint position;
ghost recovery(bytes32,mathint) returns address;
ghost address firstApproval;
ghost address secondApproval;
ghost mathint approved;
ghost bool unlisted;
ghost bool ordered;
ghost bool prefixOrdered;
ghost address previous;

function recordApproval(bytes32 id,address a,bytes32 digest) returns address {
    address signer = recovery(digest,position);
    prefixOrdered = ordered;
    ordered = ordered && previous < signer;
    previous = signer;
    position = position + 1;
    uint24 weight; address next;
    weight,next = signers(signer,id,a);
    if (signer == 0 || weight == 0) { unlisted = true; }
    if (signer != firstApproval && signer != secondApproval) { approved = approved + weight; }
    if (position == 1) { firstApproval = signer; }
    if (position == 2) { secondApproval = signer; }
    return signer;
}

function beginApprovals() {
    ordered = true;
    previous = 0;
    position = 0;
    approved = 0;
    unlisted = false;
    firstApproval = 0;
    secondApproval = 0;
}

// Proposal approvals increase. The final signer can repeat but contributes only once.
rule operationQuorum(env e, bytes32 id, WeightedSigner.PackedUserOperation op, bytes32 digest) {
    beginApprovals();
    uint24 threshold = currentContract._configurations[id][e.msg.sender].threshold;
    uint256 result = checkUserOpSignature(e,id,op,digest);
    require result == 0;
    assert threshold > 0 && !unlisted && approved >= threshold && prefixOrdered;
}

// Message approvals increase and reach the threshold using only listed members.
rule messageQuorum(env e, bytes32 id, address sender, bytes32 digest, bytes proof) {
    beginApprovals();
    uint24 threshold = currentContract._configurations[id][e.msg.sender].threshold;
    bytes4 result = checkSignature(e,id,sender,digest,proof);
    require result == to_bytes4(0x1626ba7e);
    assert threshold > 0 && !unlisted && approved >= threshold && ordered;
}

// Walk every link within the loop bound. The account terminates the list.
// A single member lives in the configuration, leaving all raw records empty.
function agrees(bytes32 id, address a, address probe) returns bool {
    mathint total = currentContract._configurations[id][a].totalWeight;
    mathint threshold = currentContract._configurations[id][a].threshold;
    address first = currentContract._configurations[id][a].firstSigner;
    bool single = currentContract._configurations[id][a].single;
    bool empty = currentContract._signerRecords[probe][id][a].weight == 0 &&
        currentContract._signerRecords[probe][id][a].nextSigner == 0;
    if (total == 0) {
        return empty && threshold == 0 && first == 0 && !single &&
            currentContract.configurationHash[id][a] == to_bytes32(0);
    }
    if (threshold == 0 || threshold > total || first == 0 || first == a) { return false; }
    if (single) { return empty; }
    mathint w1 = currentContract._signerRecords[first][id][a].weight;
    address second = currentContract._signerRecords[first][id][a].nextSigner;
    mathint w2 = currentContract._signerRecords[second][id][a].weight;
    address third = currentContract._signerRecords[second][id][a].nextSigner;
    if (w1 == 0 || w2 == 0 || second == first || second == 0 || second == a) { return false; }
    bool listed = probe == first || probe == second;
    if (third == a) { return total == w1 + w2 && (listed || empty); }
    mathint w3 = currentContract._signerRecords[third][id][a].weight;
    return third != 0 && third != first && third != second && w3 > 0 &&
        currentContract._signerRecords[third][id][a].nextSigner == a &&
        total == w1 + w2 + w3 && (listed || probe == third || empty);
}

// Installation builds the whole list and uninstall clears every reachable record.
invariant recordsAgree(bytes32 id, address a, address probe)
    agrees(id,a,probe);

// The first configuration read checks whether the id decoded by the base is installed.
ghost bool checking;
ghost bool observed;
ghost bytes32 checkedId;
hook Sload uint24 value currentContract._configurations[KEY bytes32 id][KEY address a].totalWeight {
    if (checking && !observed) {
        checkedId = id;
        observed = true;
    }
}

// Install and removal leave every pair outside the checked id and caller unchanged.
rule signerIsolation(env e, bytes data, uint8 action, bytes32 id, address a, address s,
                     WeightedSigner.PackedUserOperation op, bytes32 target, bytes32 hash) {
    mathint total = currentContract._configurations[id][a].totalWeight;
    mathint threshold = currentContract._configurations[id][a].threshold;
    address first = currentContract._configurations[id][a].firstSigner;
    bool single = currentContract._configurations[id][a].single;
    bytes32 digest = currentContract.configurationHash[id][a];
    mathint weight = currentContract._signerRecords[s][id][a].weight;
    address next = currentContract._signerRecords[s][id][a].nextSigner;
    if (action == 0) {
        checkUserOpSignature(e,target,op,hash);
    } else {
        checking = true;
        observed = false;
        if (action == 1) { onInstall(e,data); } else { onUninstall(e,data); }
        checking = false;
        assert observed;
        require id != checkedId || a != e.msg.sender;
    }
    assert total == currentContract._configurations[id][a].totalWeight &&
        threshold == currentContract._configurations[id][a].threshold &&
        first == currentContract._configurations[id][a].firstSigner &&
        single == currentContract._configurations[id][a].single &&
        digest == currentContract.configurationHash[id][a] &&
        weight == currentContract._signerRecords[s][id][a].weight &&
        next == currentContract._signerRecords[s][id][a].nextSigner;
}

// Observe an install, removal and fresh install at the same pair. A differing
// payload byte (including salt) must give a new hash under collision-free hashing.
rule freshConfiguration(env e, bytes data, bytes replacement, bytes32 id, address probe) {
    address a = e.msg.sender;
    require currentContract._configurations[id][a].totalWeight == 0;
    require agrees(id,a,probe);
    require data != replacement;
    onInstall(e,data);
    require currentContract._configurations[id][a].totalWeight != 0;
    bytes32 digest = currentContract.configurationHash[id][a];
    onUninstall(e,data);
    assert currentContract._configurations[id][a].totalWeight == 0 &&
        currentContract.configurationHash[id][a] == to_bytes32(0) &&
        currentContract._signerRecords[probe][id][a].weight == 0 &&
        currentContract._signerRecords[probe][id][a].nextSigner == 0;
    onInstall(e,replacement);
    require currentContract._configurations[id][a].totalWeight != 0;
    assert digest != currentContract.configurationHash[id][a];
}
