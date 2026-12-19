// Recompute the separator in CVL and pass both 32-byte inputs to the harness.
// Matching Solidity's (2,32,32) writes avoids comparing two representations of
// the unaligned 66-byte hash. The account supplies its own ERC-7739 domain, so
// its nested digest is arbitrary for the caller, type, contents and replay mode.
methods {
    function installId(bytes) external returns (bytes32) envfree;
    function fields(bytes) external returns (uint256,bytes32,bytes32,bool) envfree;
    function envelopeHash(bytes32,bytes32) external returns (bytes32) envfree;
    function DomainSignaturePolicy._nestedHash(bytes32 kind, bytes32 body, bool replay)
        internal returns (bytes32) with(env e) => nested(e.msg.sender,kind,body,replay);
}

ghost nested(address,bytes32,bytes32,bool) returns bytes32;

// Nine iterations include a first over-limit list as a negative control.
invariant domainBounds(bytes32 id, address a)
    (currentContract.configuration[id][a].validUntil == 0
        ? currentContract.configuration[id][a].domainCount == 0
        : !currentContract.configuration[id][a].retired &&
          currentContract.configuration[id][a].domainCount >= 1 &&
          currentContract.configuration[id][a].domainCount <= 8);

rule refusesOperations(env e, bytes32 id, DomainSignaturePolicyHarness.PackedUserOperation op) {
    uint256 result = checkUserOpPolicy(e,id,op);
    assert result == 1;
}

// A slot outside the list must fail even if a matching domain is present there.
rule authorizedMessage(env e, bytes32 id, address requester, bytes32 digest, bytes slot) {
    address a = e.msg.sender;
    requireInvariant domainBounds(id,a);
    uint256 result = checkSignaturePolicy(e,id,requester,digest,slot);
    require result != 1;
    mathint expiry = currentContract.configuration[id][a].validUntil;
    uint256 i; bytes32 kind; bytes32 body; bool replay;
    i,kind,body,replay = fields@withrevert(slot);
    assert !lastReverted && expiry > 0 && !currentContract.configuration[id][a].retired &&
        i < currentContract.configuration[id][a].domainCount && result == expiry * 2^160;
    // keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)")
    bytes32 domainType = to_bytes32(0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f);
    bytes32 separator = keccak256(domainType,currentContract.domains[i][id][a].nameHash,
        currentContract.domains[i][id][a].versionHash,chain(e),currentContract.domains[i][id][a].verifyingContract);
    assert digest == envelopeHash(separator,nested(a,kind,body,replay));
}

rule configurationIsolation(env e, bytes data, uint8 action, address a, bytes32 id, uint256 i,
                            bytes32 target, DomainSignaturePolicyHarness.PackedUserOperation op) {
    requireInvariant domainBounds(id,a);
    mathint expiry = currentContract.configuration[id][a].validUntil;
    mathint count = currentContract.configuration[id][a].domainCount;
    bool retired = currentContract.configuration[id][a].retired;
    bytes32 name = currentContract.domains[i][id][a].nameHash;
    bytes32 version = currentContract.domains[i][id][a].versionHash;
    address verifier = currentContract.domains[i][id][a].verifyingContract;
    if (action < 2) {
        bytes32 changed = installId(data);
        requireInvariant domainBounds(changed,e.msg.sender);
        require a != e.msg.sender || id != changed;
        if (action == 0) { onInstall(e,data); } else { onUninstall(e,data); }
    } else {
        checkUserOpPolicy(e,target,op);
    }
    assert currentContract.configuration[id][a].validUntil == expiry &&
        currentContract.configuration[id][a].domainCount == count &&
        currentContract.configuration[id][a].retired == retired;
    assert currentContract.domains[i][id][a].nameHash == name &&
        currentContract.domains[i][id][a].versionHash == version &&
        currentContract.domains[i][id][a].verifyingContract == verifier;
}

rule retirement(env e, bytes data, uint256 i) {
    address a = e.msg.sender;
    bytes32 id = installId(data);
    requireInvariant domainBounds(id,a);
    mathint count = currentContract.configuration[id][a].domainCount;
    onUninstall(e,data);
    assert count > 0 && currentContract.configuration[id][a].retired &&
        currentContract.configuration[id][a].validUntil == 0 && currentContract.configuration[id][a].domainCount == 0;
    assert i < count => currentContract.domains[i][id][a].nameHash == to_bytes32(0) &&
        currentContract.domains[i][id][a].versionHash == to_bytes32(0) &&
        currentContract.domains[i][id][a].verifyingContract == 0;
}

// Start from an arbitrary retired record, however long ago it was removed.
// domainBounds and the two validation rules also exclude both kinds of approval.
rule retiredIdBlocksInstall(env e, bytes data) {
    bytes32 id = installId(data);
    requireInvariant domainBounds(id,e.msg.sender);
    require currentContract.configuration[id][e.msg.sender].retired;
    onInstall@withrevert(e,data);
    assert lastReverted;
}
