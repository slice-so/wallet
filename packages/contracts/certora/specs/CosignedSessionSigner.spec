methods {
    function installId(bytes) external returns (bytes32) envfree;
    function requested(bytes) external returns (address,address) envfree;
    function malformed(CosignedSessionSignerHarness.PackedUserOperation) external returns (bool) envfree;
    function entryGas(CosignedSessionSignerHarness.PackedUserOperation) external returns (bool) envfree;
    function requestHash(bytes) external returns (bytes32) envfree;
    function ERC7913.verifies(address verifier, bytes memory data)
        internal returns (bool) => accepts(verifier,requestHash(data));
}

ghost accepts(address,bytes32) returns bool;

// Kernel passes bytes32(bytes4 permissionId). Installation also excludes a zero co-signer.
invariant installedPermission(bytes32 id, address account)
    currentContract.configuration[id][account].initialized =>
        (to_mathint(assert_uint256(id)) % 2^224 == 0 &&
         currentContract.configuration[id][account].coSigner != 0);

rule successfulValidation(env e, bytes32 id, CosignedSessionSignerHarness.PackedUserOperation op, bytes32 opHash) {
    requireInvariant installedPermission(id,e.msg.sender);
    require e.msg.value == 0 && e.msg.sender == op.sender;
    require op.initCode.length == 0 && op.paymasterAndData.length == 0;
    require op.signature.length == 237 && entryGas(op);
    uint256 result = checkUserOpSignature@withrevert(e,id,op,opHash);
    satisfy !lastReverted && result >= 2^160;
}

// Compare the exact verifier request and the recovered signer against the pre-call configuration.
rule bothApprovals(env e, bytes32 id, CosignedSessionSignerHarness.PackedUserOperation op, bytes32 opHash) {
    address a = e.msg.sender;
    requireInvariant installedPermission(id,a);
    address session = currentContract.configuration[id][a].session;
    address co = currentContract.configuration[id][a].coSigner;
    bool live = currentContract.configuration[id][a].initialized;
    require e.msg.value == 0;
    uint256 result = checkUserOpSignature(e,id,op,opHash);
    require result != 1;
    assert live && !malformed(op);
    address key; address verifier; bytes32 request; uint48 deadline;
    key,verifier,request,deadline = proposal@withrevert(e,id,op);
    assert !lastReverted && session == key && accepts(verifier,request);
    address recovered = coApproval@withrevert(e,opHash,deadline,op);
    assert !lastReverted && recovered == co && result == deadline * 2^160;
}

rule malformedRefused(env e, bytes32 id, CosignedSessionSignerHarness.PackedUserOperation op, bytes32 opHash) {
    requireInvariant installedPermission(id,e.msg.sender);
    // The CALL must be fundable to enter the signer.
    require nativeBalances[e.msg.sender] >= e.msg.value;
    require currentContract.configuration[id][e.msg.sender].initialized;
    require entryGas(op) && malformed(op);
    uint256 result = checkUserOpSignature@withrevert(e,id,op,opHash);
    assert !lastReverted && result == 1;
}

rule refusesMessages(env e, bytes32 id, address requester, bytes32 digest, bytes proof) {
    require e.msg.value == 0;
    bytes4 result = checkSignature@withrevert(e,id,requester,digest,proof);
    assert !lastReverted && result == to_bytes4(0xffffffff);
}

rule signerIsolation(env e, bytes data, bool install, address a, bytes32 id) {
    requireInvariant installedPermission(id,a);
    requireInvariant installedPermission(installId(data),e.msg.sender);
    require a != e.msg.sender || id != installId(data);
    address key = currentContract.configuration[id][a].session;
    address co = currentContract.configuration[id][a].coSigner;
    bool live = currentContract.configuration[id][a].initialized;
    mathint count = currentContract._installations[a];
    if (install) { onInstall(e,data); } else { onUninstall(e,data); }
    assert currentContract.configuration[id][a].session == key &&
        currentContract.configuration[id][a].coSigner == co &&
        currentContract.configuration[id][a].initialized == live;
    assert a != e.msg.sender => currentContract._installations[a] == count;
}

rule freshConfiguration(env e, bytes data, bytes replacement) {
    address a = e.msg.sender;
    bytes32 id = installId(data);
    requireInvariant installedPermission(id,a);
    require installId(replacement) == id;
    require currentContract.configuration[id][a].initialized;
    onUninstall(e,data);
    assert !currentContract.configuration[id][a].initialized &&
        currentContract.configuration[id][a].session == 0 && currentContract.configuration[id][a].coSigner == 0;
    onInstall(e,replacement);
    address key; address co;
    key,co = requested(replacement);
    assert currentContract.configuration[id][a].initialized && currentContract.configuration[id][a].session == key &&
        currentContract.configuration[id][a].coSigner == co && co != 0;
}

// A reverted callback has no storage effects. Start with the retained record,
// including when the account has already removed its own permission.
rule retainedConfigurationBlocksInstall(env e, bytes data) {
    bytes32 id = installId(data);
    requireInvariant installedPermission(id,e.msg.sender);
    require currentContract.configuration[id][e.msg.sender].initialized;
    onInstall@withrevert(e,data);
    assert lastReverted;
}
