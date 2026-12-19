methods {
    function installId(bytes) external returns (bytes32) envfree;
    function stateOf(bytes32,address,bytes32) external returns (bytes32) envfree;
    function entriesHash(bytes32[]) external returns (bytes32) envfree;
    function grantDomain(bytes32,address,uint256) external returns (bool) envfree;
    function GrantSignaturePolicy._audienceScopes(bytes32 id, bytes32[] memory entries)
        internal returns (bool,bytes32) with(env e) => recordScopes(e.msg.sender,id,entries);
    // The calling account supplies its own domain. Keep its nested digest deterministic
    // for the account, type, grant contents and replay mode.
    function DomainSignaturePolicy._nestedHash(bytes32 kind, bytes32 body, bool replay)
        internal returns (bytes32) with(env e) => nested(e.msg.sender,kind,body,replay);
}

ghost nested(address,bytes32,bytes32,bool) returns bytes32;
ghost bool checked;
ghost address scopeAccount;
ghost bytes32 scopeId;
ghost bytes32 scopeInput;
ghost bool permitted;
ghost bytes32 scopeDigest;

invariant installedGrantDomain(bytes32 id, address account)
    currentContract.configuration[id][account].validUntil != 0 =>
        (currentContract.configuration[id][account].domainCount == 1 &&
         !currentContract.configuration[id][account].retired && grantDomain(id,account,0));

// GrantSignaturePolicyScopes checks the real loop separately. Either decision and any
// digest are possible here. An accepted call must use that decision and that exact digest.
function recordScopes(address account, bytes32 id, bytes32[] entries) returns (bool,bytes32) {
    checked = true;
    scopeAccount = account;
    scopeId = id;
    scopeInput = entriesHash(entries);
    bool ok;
    bytes32 digest;
    permitted = ok;
    scopeDigest = digest;
    return (ok,digest);
}

// Six words can express two audiences with one scope each, or one with four scopes.
rule authorizedGrant(env e, bytes32 id, address requester, bytes32 digest, bytes slot) {
    requireInvariant installedGrantDomain(id,e.msg.sender);
    require slot.length <= 672;
    checked = false;
    uint256 result = checkSignaturePolicy(e,id,requester,digest,slot);
    require result != 1;
    address a = e.msg.sender;
    mathint expiry = currentContract.configuration[id][a].validUntil;
    assert expiry > 0 && currentContract.configuration[id][a].domainCount > 0 && result == expiry * 2^160;
    assert checked && permitted && scopeAccount == a && scopeId == id;
    bytes32 kind; bool replay; bytes32 body;
    kind,replay,body = inspect@withrevert(e,id,slot,scopeInput,scopeDigest);
    assert !lastReverted;
    assert digest == message(e,id,nested(e.msg.sender,kind,body,replay),0);
}

rule configurationIsolation(env e, bytes data, bool install, address a, bytes32 id, bytes32 probe) {
    requireInvariant installedGrantDomain(id,a);
    requireInvariant installedGrantDomain(installId(data),e.msg.sender);
    require a != e.msg.sender || id != installId(data);
    bytes32 prior = stateOf(id,a,probe);
    bytes32 name = currentContract.domains[0][id][a].nameHash;
    bytes32 version = currentContract.domains[0][id][a].versionHash;
    address verifier = currentContract.domains[0][id][a].verifyingContract;
    if (install) { onInstall(e,data); } else { onUninstall(e,data); }
    assert stateOf(id,a,probe) == prior && currentContract.domains[0][id][a].nameHash == name &&
        currentContract.domains[0][id][a].versionHash == version &&
        currentContract.domains[0][id][a].verifyingContract == verifier;
}

// A fresh id starts with neither membership bit. Test an arbitrary audience and scope,
// including a value retained by another id.
rule installedLimits(env e, bytes data, bytes32 probe) {
    require e.msg.value == 0;
    address a = e.msg.sender;
    bytes32 id = installId(data);
    requireInvariant installedGrantDomain(id,a);
    require !currentContract.allowedAudience[probe][id][a] && !currentContract.allowedScope[probe][id][a];
    bool occupied = currentContract.configuration[id][a].validUntil != 0 || currentContract.configuration[id][a].retired;
    onInstall(e,data);
    assert !occupied;
    bool matches = installed@withrevert(e,data,probe,0);
    assert !lastReverted && matches;
}

rule retirement(env e, bytes data, bytes32 probe) {
    address a = e.msg.sender;
    require nativeBalances[a] >= e.msg.value;
    bytes32 id = installId(data);
    requireInvariant installedGrantDomain(id,a);
    require currentContract.configuration[id][a].domainCount == 1;
    require currentContract.configuration[id][a].validUntil > 0;
    bool audience = currentContract.allowedAudience[probe][id][a];
    bool scope = currentContract.allowedScope[probe][id][a];
    onUninstall@withrevert(e,data);
    assert !lastReverted && currentContract.configuration[id][a].retired &&
        currentContract.configuration[id][a].validUntil == 0 && currentContract.configuration[id][a].domainCount == 0;
    assert currentContract.limits[id][a].maxSessionSeconds == 0 &&
        currentContract.limits[id][a].maxRequestValiditySeconds == 0 &&
        currentContract.limits[id][a].maxRemainingDelegations == 0 &&
        !currentContract.limits[id][a].anyAudience && !currentContract.limits[id][a].anyScope;
    assert currentContract.allowedAudience[probe][id][a] == audience && currentContract.allowedScope[probe][id][a] == scope;
}

rule retiredIdBlocksInstall(env e, bytes data) {
    bytes32 id = installId(data);
    requireInvariant installedGrantDomain(id,e.msg.sender);
    require currentContract.configuration[id][e.msg.sender].retired;
    require currentContract.configuration[id][e.msg.sender].validUntil == 0;
    onInstall@withrevert(e,data);
    assert lastReverted;
}
