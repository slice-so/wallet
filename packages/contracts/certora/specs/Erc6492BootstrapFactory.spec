// Halmos check_compressed and check_vectors cover LibZip. Only the fallback can
// delegate, and only to itself. No decompression result is assumed here.
// Certora estimates 68 bytes for the head of deploy instead of the full 100-byte
// minimum. Disable its static buffer estimate and compare actual lengths below.
// Two iterations bound package encoding. Each recorder has an arbitrary status,
// uint64 return length and first word. Calls that reach other addresses use
// HAVOC_ECF. CALL records their targets, sizes, values and status across rollback.
// The account recorder's address is symbolic. Its Sstore captures the action for
// any such account, including on failure. The byte probe has no hash length bound.
// The raw calldataarg buffer is shared verbatim, including its symbolic prefix.
// Certora chooses the entry point separately. A real deploy has prefix 0x0609747b.
using BootstrapAccount as accountEndpoint;
using KernelFactoryEndpoint as factoryEndpoint;

methods {
    function chunk(bytes,uint256,bool) external returns (bytes32) envfree;
    unresolved external in Erc6492BootstrapFactoryHarness._ =>
        DISPATCH(optimistic=false, use_fallback=true) [KernelFactoryEndpoint._, BootstrapAccount._] default HAVOC_ECF;
}

persistent ghost mathint calls;
persistent ghost uint256 probe;
persistent ghost mapping(mathint => address) destination;
persistent ghost mapping(mathint => uint256) amount;
persistent ghost mapping(mathint => mathint) size;
persistent ghost mapping(mathint => bytes32) observed;
persistent ghost bool deployed;
persistent ghost bytes32 answer;
persistent ghost bool completed;
persistent ghost bool unauthorized;
persistent ghost mathint attempts;
persistent ghost bool delegated;

hook Sstore factoryEndpoint.received bytes32 word {
    if (attempts == 0) {
        observed[0] = word;
        calls = 1;
    }
}

hook Sstore accountEndpoint.received bytes32 word {
    observed[1] = word;
    calls = calls + 1;
}

hook CALL(uint gas, address target, uint value, uint offset, uint length, uint dest, uint capacity) uint status {
    if (executingContract == currentContract) {
        destination[attempts] = target;
        amount[attempts] = value;
        size[attempts] = length;
        completed = status != 0;
        attempts = attempts + 1;
    }
}
hook DELEGATECALL(uint gas, address target, uint offset, uint length, uint dest, uint capacity) uint status {
    if (executingContract == currentContract) {
        delegated = true;
        unauthorized = unauthorized || target != currentContract;
    }
}
hook STATICCALL(uint gas, address target, uint offset, uint length, uint dest, uint capacity) uint status {
    if (executingContract == currentContract) { unauthorized = true; }
}
hook CALLCODE(uint gas, address target, uint value, uint offset, uint length, uint dest, uint capacity) uint status {
    if (executingContract == currentContract) { unauthorized = true; }
}

function start(uint256 i) {
    probe = i;
    answer = factoryEndpoint.answer;
    deployed = factoryEndpoint.success && factoryEndpoint.length >= 32 && assert_uint256(answer) < 2^160;
    calls = 0;
    attempts = 0;
    unauthorized = false;
    delegated = false;
}

function kernel(address target) returns bool {
    return target == 0x0b114d517D58D47085D74F78B7F47c862a06D53b;
}

function returnedAccount(address account) returns bool {
    return assert_uint256(answer) == to_mathint(account);
}

function forwarded(mathint n, bytes expected) returns bool {
    return size[n] == expected.length && observed[n] == chunk(expected,probe,n == 0);
}

// Count every direct call even on failure. Only the two deployment methods can make calls.
rule noAuthority(method f) filtered { f -> f.contract == currentContract } {
    env e;
    calldataarg args;
    start(0);
    storage before = lastStorage;
    f@withrevert(e,args);
    if (!delegated) { assert lastStorage[currentContract] == before[currentContract]; }
    assert !unauthorized && (delegated => f.isFallback);
    assert attempts > 0 => kernel(destination[0]) &&
        (f.selector == 0x0609747b || f.selector == 0xfaf4c9a7);
    assert attempts > 1 => attempts == 2 && f.selector == 0xfaf4c9a7 &&
        calls >= 1 && deployed && returnedAccount(destination[1]);
}

// The reader accepts the same ABI as deploy, with no transfer of the caller's funds.
rule forwardsDeployment(env e, uint256 i) {
    calldataarg args;
    env reader;
    require reader.msg.value == 0;
    require nativeBalances[e.msg.sender] >= e.msg.value;
    require nativeBalances[currentContract] + e.msg.value < 2^256;
    require nativeBalances[factoryEndpoint] + e.msg.value < 2^256;
    bytes expected = deployment(reader,args);
    require expected.length < 2^64;
    require factoryEndpoint.probe == i;
    start(i);
    address result = deploy@withrevert(e,args);
    bool failed = lastReverted;
    assert attempts == 1 && calls == 1 && kernel(destination[0]) && amount[0] == e.msg.value && forwarded(0,expected);
    assert failed == !deployed && (failed || returnedAccount(result));
}

// A successful ABI decode of the input supplies both expected requests.
rule preparesAccount(env e, uint256 i) {
    calldataarg args;
    bytes expected; bytes action;
    expected,action = preparation(e,args);
    require factoryEndpoint.probe == i && accountEndpoint.probe == i;
    start(i);
    address result = deployAndCall@withrevert(e,args);
    bool failed = lastReverted;
    assert calls >= 1 && attempts == (deployed ? 2 : 1) && kernel(destination[0]) && amount[0] == 0 && forwarded(0,expected);
    assert deployed => returnedAccount(destination[1]) && amount[1] == 0 && size[1] == action.length;
    assert deployed && destination[1] == accountEndpoint => calls == 2 && forwarded(1,action);
    assert failed == (!deployed || !completed) && (failed || returnedAccount(result));
}
