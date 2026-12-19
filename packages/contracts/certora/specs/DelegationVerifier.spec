methods {
    function envelope(bytes32,bytes32) external returns (bytes) envfree;
    function envelopeHash(bytes32,bytes32) external returns (bytes32) envfree;
    // Each rule has one calldata grant. Its independently checked struct hash
    // can take any value, shared between the signing input and the verifier.
    function DelegationVerifierHarness.hashGrantStruct(DelegationVerifier.Delegation calldata g)
        internal returns (bytes32) => structDigest(g.id);
    // Check issuer construction with deterministic library outputs for each input.
    function formatted(bytes32) external returns (string) envfree;
    function LibString.toString(uint256 n) internal returns (string memory) => decimal(n);
    function LibString.toHexString(address a) internal returns (string memory) => hexadecimal(a);
    function Base64.encode(bytes memory data, bool safe, bool bare)
        internal returns (string memory) => encode(data,safe,bare);
    function wrapped(bytes) external returns (bool) envfree;
    function innerHash(bytes) external returns (bytes32) envfree;
    function parts(bytes) external returns (bytes32,bytes32) envfree;
    function eoaFields(bytes) external returns (uint8,uint256) envfree;
    function sha(bytes32,bytes32) external returns (bytes32) envfree;
    function thumbprint(bytes32,bytes32) external returns (bytes32) envfree;
    function SignatureCheckerLib.isValidERC1271SignatureNowCalldata(address a, bytes32 digest, bytes calldata proof)
        internal returns (bool) => wallet(a,digest,keccak256(proof));
    function SignatureCheckerLib.isValidERC1271SignatureNow(address a, bytes32 digest, bytes memory proof)
        internal returns (bool) => checkInner(a,digest,proof);
    function P256.verifySignatureAllowMalleability(bytes32 h, bytes32 r, bytes32 s, bytes32 x, bytes32 y)
        internal returns (bool) => p256(h,r,s,x,y);
}

ghost bool shaSeen;
hook STATICCALL(uint gas, address target, uint offset, uint size, uint dest, uint capacity) uint status {
    if (target == 2 && size == 66 && status == 1) {
        shaSeen = true;
    }
}

ghost decimalText(uint256) returns bytes32;
ghost hexText(address) returns bytes32;
ghost base64Text(bytes32,bool,bool) returns bytes32;
ghost structDigest(bytes32) returns bytes32;
ghost wallet(address,bytes32,bytes32) returns bool;
ghost p256(bytes32,bytes32,bytes32,bytes32,bytes32) returns bool;

ghost mathint formats;
ghost uint256 network;
ghost address accountId;
ghost bytes32 firstInput;
ghost bytes32 secondInput;
ghost bool urlSafe;

function decimal(uint256 n) returns string {
    network = n;
    formats = formats + 1;
    return formatted(decimalText(n));
}

function hexadecimal(address a) returns string {
    accountId = a;
    formats = formats + 1;
    return formatted(hexText(a));
}

function encode(bytes data, bool safe, bool bare) returns string {
    bytes32 input = keccak256(data);
    if (formats == 0) { firstInput = input; }
    if (formats == 1) { secondInput = input; }
    urlSafe = urlSafe && safe && bare;
    formats = formats + 1;
    return formatted(base64Text(input,safe,bare));
}

// A simulated approval rolls back. Preserve just its arguments as evidence of the call.
// A factory may change the account's response even when it already had code.
persistent ghost bool approved;
persistent ghost address approvingAccount;
persistent ghost bytes32 approvedHash;
persistent ghost bytes32 approvedProof;

function checkInner(address a, bytes32 digest, bytes proof) returns bool {
    bool ok;
    if (ok) {
        approved = true;
        approvingAccount = a;
        approvedHash = digest;
        approvedProof = keccak256(proof);
    }
    return ok;
}

// Reuse the same calldata for all calls. Both verifier signatures start with
// a single dynamic grant, so the digest methods read the same first argument.
rule grantDigest(env e) {
    calldataarg args;
    require e.msg.value == 0;
    // Precomputed Keccak hashes of "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)",
    // "ERC-8128 Delegation" and "1", matching the order in abi.encode.
    bytes32 kind = to_bytes32(0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f);
    bytes32 name = to_bytes32(0xfb541f17504be4932c1ff6a880246595d2b9bcce2b0a9bfa4d4017adb2e0a660);
    bytes32 version = to_bytes32(0xc89efdaa54c0f20c7adf612882df0950f5a951637e0307cdcb4c672f298b8bc6);
    bytes32 domain = keccak256(kind,name,version,chain(e),currentContract);
    bytes32 body = structDigest(grantId(e,args));
    bytes expected = envelope(domain,body);
    assert domainSeparator(e) == domain;
    assert proofMessage(e,args) == expected && hashGrant(e,args) == envelopeHash(domain,body);
}

rule ethereumGrant(env e) {
    calldataarg args;
    address issuer; bytes32 account; bytes proof;
    issuer,account,proof = ethereumArguments(e,args);
    require !wrapped(proof);
    bool code = hasCode(e,issuer);
    bytes32 digest = hashGrant(e,args);
    formats = 0;
    require verifyEthereumGrant(e,args);
    assert formats == 2 && network == chain(e) && accountId == issuer;
    assert issuer != 0 && account == accountHash(e,issuer);
    if (code) {
        assert wallet(issuer,digest,keccak256(proof));
    } else {
        assert proof.length == 65;
        bytes32 r; bytes32 s;
        r,s = parts(proof);
        uint8 v; uint256 scalar;
        v,scalar = eoaFields(proof);
        assert (v == 27 || v == 28) &&
            scalar <= 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0 &&
            ecrecover(digest,v,r,s) == issuer;
    }
}

rule p256Grant(env e) {
    calldataarg args;
    bytes32 x; bytes32 y; bytes32 account; bytes proof;
    x,y,account,proof = p256Arguments(e,args);
    formats = 0;
    urlSafe = true;
    shaSeen = false;
    require verifyP256Grant(e,args);
    assert shaSeen;
    assert formats == 3 && urlSafe && firstInput == keccak256(x) && secondInput == keccak256(y);
    assert proof.length == 64 && account == thumbprint(x,y);
    bytes32 r; bytes32 s;
    r,s = parts(proof);
    assert p256(sha(domainSeparator(e),structDigest(grantId(e,args))),r,s,x,y);
}

// The simulation rolls back even its successful wallet check. Retain the
// approval as a witness independent of the outer catch-data hash.
rule wrappedRequest(env e) {
    calldataarg args;
    address issuer; bytes32 account; bytes proof;
    issuer,account,proof = ethereumArguments(e,args);
    require wrapped(proof) && proof.length <= 512;
    bytes32 digest = hashGrant(e,args);
    approved = false;
    formats = 0;
    bool valid = verifyEthereumGrant(e,args);
    require approved || valid;
    assert formats == 2 && network == chain(e) && accountId == issuer;
    assert issuer != 0 && account == accountHash(e,issuer);
    bytes32 inner = innerHash@withrevert(proof);
    assert !lastReverted && approved && approvingAccount == issuer && approvedHash == digest && approvedProof == inner;
}

rule wrappedGrant(env e, address issuer, bytes32 digest, bytes proof) {
    require e.msg.sender == currentContract && wrapped(proof) && proof.length <= 512;
    approved = false;
    require checkCounterfactual(e,issuer,digest,proof);
    bytes32 inner = innerHash@withrevert(proof);
    assert !lastReverted && approved && approvingAccount == issuer && approvedHash == digest && approvedProof == inner;
}

rule simulationReverts(env e, address issuer, bytes32 digest, bytes proof) {
    require e.msg.value == 0 && e.msg.sender == currentContract;
    simulateCounterfactual@withrevert(e,issuer,digest,proof);
    assert lastReverted;
}

rule selfOnly(env e, address issuer, bytes32 digest, bytes proof) {
    require e.msg.value == 0 && e.msg.sender != currentContract;
    checkCounterfactual@withrevert(e,issuer,digest,proof);
    assert lastReverted;
    approved = false;
    simulateCounterfactual@withrevert(e,issuer,digest,proof);
    assert lastReverted && !approved;
}
