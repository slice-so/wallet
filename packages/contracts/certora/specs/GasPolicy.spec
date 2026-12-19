// Validation names a window in the signed nonce. EntryPoint enforces the returned
// interval and rolls back an operation outside it. No clock assumption is needed.
methods {
    function installId(bytes) external returns (bytes32) envfree;
    function sponsorship(bytes) external returns (address,uint128,uint128) envfree;
}

// New IDs start clear. A lifetime budget never uses the periodic counters.
invariant budget(bytes32 id, address a)
    currentContract.gasPolicyConfig[id][a].spent <= currentContract.gasPolicyConfig[id][a].allowed &&
    ((assert_uint8(currentContract.status[id][a]) != 0 && currentContract.gasPolicyConfig[id][a].period != 0) ||
        (currentContract.gasPolicyConfig[id][a].spent == 0 && currentContract.gasPolicyConfig[id][a].window == 0));

rule refusesMessages(env e, bytes32 id, address requester, bytes32 digest, bytes proof) {
    uint256 result = checkSignaturePolicy(e,id,requester,digest,proof);
    assert result == 1;
}

// Check both endpoints of every successful callback. A deprecated pair cannot
// even accept a second install which leaves the status word unchanged.
rule lifecycle(env e, bytes data, bool install) {
    address a = e.msg.sender;
    bytes32 id = installId(data);
    requireInvariant budget(id,a);
    uint8 prior = assert_uint8(currentContract.status[id][a]);
    mathint window = currentContract.gasPolicyConfig[id][a].window;
    if (install) { onInstall(e,data); } else { onUninstall(e,data); }
    uint8 next = assert_uint8(currentContract.status[id][a]);
    assert install ? (prior == 0 && next == 1) : (prior == 1 && next == 2);
    assert currentContract.gasPolicyConfig[id][a].window >= window;
}

// An arbitrary distinct pair covers both a sibling ID and a different wallet.
rule configurationIsolation(env e, bytes data, uint8 action, bytes32 target, GasPolicyHarness.PackedUserOperation op,
                            bytes32 id, address a) {
    uint8 state = assert_uint8(currentContract.status[id][a]);
    mathint allowed = currentContract.gasPolicyConfig[id][a].allowed;
    bool enforce = currentContract.gasPolicyConfig[id][a].enforcePaymaster;
    address paymaster = currentContract.gasPolicyConfig[id][a].allowedPaymaster;
    mathint period = currentContract.gasPolicyConfig[id][a].period;
    mathint window = currentContract.gasPolicyConfig[id][a].window;
    mathint spent = currentContract.gasPolicyConfig[id][a].spent;
    if (action < 2) {
        require a != e.msg.sender || id != installId(data);
        if (action == 0) { onInstall(e,data); } else { onUninstall(e,data); }
    } else {
        require a != e.msg.sender || id != target;
        checkUserOpPolicy(e,target,op);
    }
    assert assert_uint8(currentContract.status[id][a]) == state &&
        currentContract.gasPolicyConfig[id][a].allowed == allowed &&
        currentContract.gasPolicyConfig[id][a].enforcePaymaster == enforce &&
        currentContract.gasPolicyConfig[id][a].allowedPaymaster == paymaster &&
        currentContract.gasPolicyConfig[id][a].period == period &&
        currentContract.gasPolicyConfig[id][a].window == window &&
        currentContract.gasPolicyConfig[id][a].spent == spent;
}

// Unbounded arithmetic, including both gas limits in a required paymaster's prefix.
function maximum(GasPolicyHarness.PackedUserOperation op) returns mathint {
    address payer; uint128 verification; uint128 postOp;
    payer,verification,postOp = sponsorship(op.paymasterAndData);
    mathint limits = assert_uint256(op.accountGasLimits);
    mathint price = to_mathint(assert_uint256(op.gasFees)) % 2^128;
    return (op.preVerificationGas + limits / 2^128 + limits % 2^128 + verification + postOp) * price;
}

function sponsored(bytes data, bool enforce) returns bool {
    return !enforce && data.length != 0;
}

// A check cannot change the terms or revive a budget. A failure (including a
// revert) and a payment from an optional paymaster preserve all three counters.
rule checkEffects(env e, bytes32 id, GasPolicyHarness.PackedUserOperation op) {
    address a = e.msg.sender;
    requireInvariant budget(id,a);
    uint8 state = assert_uint8(currentContract.status[id][a]);
    mathint allowed = currentContract.gasPolicyConfig[id][a].allowed;
    bool enforce = currentContract.gasPolicyConfig[id][a].enforcePaymaster;
    address paymaster = currentContract.gasPolicyConfig[id][a].allowedPaymaster;
    mathint period = currentContract.gasPolicyConfig[id][a].period;
    mathint window = currentContract.gasPolicyConfig[id][a].window;
    mathint spent = currentContract.gasPolicyConfig[id][a].spent;
    uint256 result = checkUserOpPolicy@withrevert(e,id,op);
    bool failed = lastReverted || result == 1;
    assert !failed => state == 1;
    assert assert_uint8(currentContract.status[id][a]) == state &&
        currentContract.gasPolicyConfig[id][a].enforcePaymaster == enforce &&
        currentContract.gasPolicyConfig[id][a].allowedPaymaster == paymaster &&
        currentContract.gasPolicyConfig[id][a].period == period;
    assert failed || sponsored(op.paymasterAndData,enforce) =>
        currentContract.gasPolicyConfig[id][a].allowed == allowed &&
        currentContract.gasPolicyConfig[id][a].window == window &&
        currentContract.gasPolicyConfig[id][a].spent == spent;
    assert !failed && sponsored(op.paymasterAndData,enforce) => result == 0;
}

rule paymasterRequired(env e, bytes32 id, GasPolicyHarness.PackedUserOperation op) {
    address a = e.msg.sender;
    bool enforce = currentContract.gasPolicyConfig[id][a].enforcePaymaster;
    address allowed = currentContract.gasPolicyConfig[id][a].allowedPaymaster;
    uint256 result = checkUserOpPolicy(e,id,op);
    require result != 1;
    address payer; uint128 verification; uint128 postOp;
    payer,verification,postOp = sponsorship(op.paymasterAndData);
    assert enforce || op.paymasterAndData.length != 0 => payer != 0;
    assert enforce && allowed != 0 => payer == allowed;
}

rule lifetimeCharge(env e, bytes32 id, GasPolicyHarness.PackedUserOperation op) {
    address a = e.msg.sender;
    requireInvariant budget(id,a);
    require currentContract.gasPolicyConfig[id][a].period == 0;
    require !sponsored(op.paymasterAndData,currentContract.gasPolicyConfig[id][a].enforcePaymaster);
    mathint allowed = currentContract.gasPolicyConfig[id][a].allowed;
    uint256 result = checkUserOpPolicy(e,id,op);
    require result != 1;
    mathint cost = maximum(op);
    assert result == 0 && cost <= allowed && currentContract.gasPolicyConfig[id][a].allowed == allowed - cost;
    assert currentContract.gasPolicyConfig[id][a].window == 0 && currentContract.gasPolicyConfig[id][a].spent == 0;
}

rule periodicCharge(env e, bytes32 id, GasPolicyHarness.PackedUserOperation op) {
    address a = e.msg.sender;
    requireInvariant budget(id,a);
    mathint period = currentContract.gasPolicyConfig[id][a].period;
    require period > 0;
    require !sponsored(op.paymasterAndData,currentContract.gasPolicyConfig[id][a].enforcePaymaster);
    mathint allowed = currentContract.gasPolicyConfig[id][a].allowed;
    mathint prior = currentContract.gasPolicyConfig[id][a].window;
    mathint spent = currentContract.gasPolicyConfig[id][a].spent;
    uint256 result = checkUserOpPolicy(e,id,op);
    require result != 1;
    mathint window = (to_mathint(op.nonce) / 2^160) % 2^48;
    mathint charge = maximum(op) + (window == prior ? spent : 0);
    assert window >= prior && currentContract.gasPolicyConfig[id][a].window == window;
    assert charge <= allowed && currentContract.gasPolicyConfig[id][a].spent == charge &&
        currentContract.gasPolicyConfig[id][a].allowed == allowed;
    mathint start = window * period;
    mathint end = start + period - 1;
    assert end > 0 && end < 2^47 && result == (start == 0 ? 0 : start - 1) * 2^208 + end * 2^160;
}
