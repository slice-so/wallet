// Keep the production proposal lifecycle, execution and EntryPoint model.
import "TimelockPolicy.spec";

methods {
    function installId(bytes) external returns (bytes32) envfree;
    function requested(bytes) external returns (uint48,uint48,address,address) envfree;
    function configuredEntryPoint(bytes32,address) external returns (address) envfree;
    function proposalCommitments(bytes32,bytes32,bytes32,address) external returns (uint256) envfree;
}

// A disabled policy has no optional settings. Neither persistent proposals nor
// transient creation commitments can already belong to a future installation.
invariant retainedState(bytes32 id, address a, bytes32 key, bytes32 creation)
    (currentContract._configs[id][a].delay != 0 ||
        (currentContract._guardians[id][a] == 0 && currentContract._otherEntryPoints[id][a] == 0)) &&
    currentContract._proposals[key][id][a].epoch <= currentContract._configs[id][a].epoch &&
    proposalCommitments(creation,key,id,a) <= currentContract._configs[id][a].epoch;

rule retainedConfigurationBlocksInstall(env e, bytes data) {
    require currentContract._configs[installId(data)][e.msg.sender].delay != 0;
    onInstall@withrevert(e,data);
    assert lastReverted;
}

// Old keys stay occupied and cancellable. The execution check requires equality
// with the new epoch, as does consumption of a transaction-local commitment.
rule freshConfiguration(env e, bytes data, bytes32 key, bytes32 creation, bool cleanup) {
    bytes32 id = installId(data);
    address a = e.msg.sender;
    requireInvariant retainedState(id,a,key,creation);
    mathint epoch = currentContract._configs[id][a].epoch;
    mathint prior = currentContract._proposals[key][id][a].epoch;
    uint8 status = assert_uint8(currentContract._proposals[key][id][a].status);
    if (cleanup) {
        onUninstall(e,data);
        assert currentContract._configs[id][a].delay == 0 && currentContract._configs[id][a].epoch == epoch &&
            currentContract._guardians[id][a] == 0 && currentContract._otherEntryPoints[id][a] == 0;
    }
    onInstall(e,data);
    uint48 delay; uint48 duration; address guardian; address point;
    delay,duration,guardian,point = requested@withrevert(data);
    assert !lastReverted;
    assert currentContract._configs[id][a].delay == delay && delay > 0 &&
        currentContract._configs[id][a].expirationPeriod == duration && duration > 0 &&
        currentContract._guardians[id][a] == guardian && configuredEntryPoint(id,a) == point;
    mathint next = currentContract._configs[id][a].epoch;
    assert next == epoch + 1;
    assert assert_uint8(currentContract._proposals[key][id][a].status) == status &&
        currentContract._proposals[key][id][a].epoch == prior && prior < next;
    assert proposalCommitments(creation,key,id,a) < next;
}
