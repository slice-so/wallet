// Observe the outgoing CALL even if the account or the return decoder reverts.
// The account may return arbitrary data. Reentrant callbacks are separate module
// calls, covered by the same link rules, outside the direct effects of execute.
methods {
    function parent(address) external returns (address) envfree;
    function generation(address) external returns (uint256) envfree;
    function requested(bytes) external returns (address,uint256) envfree;
    function _.executeFromExecutor(bytes32,bytes) external => HAVOC_ECF;
}

persistent ghost bool reached;
persistent ghost address destination;
persistent ghost bool multiple;

hook CALL(uint gas, address target, uint value, uint offset, uint size, uint outOffset, uint outSize) uint rc {
    multiple = reached;
    reached = true;
    destination = target;
}

rule parentAuthority(env e, address account, bytes32 mode, bytes data) {
    require e.msg.sender != 0;
    address parentBefore = parent(account);
    reached = false;
    multiple = false;
    execute@withrevert(e,account,mode,data);
    require reached;
    assert !multiple && destination == account && parentBefore != 0 && e.msg.sender == parentBefore;
}

// No call to execute can write even the link of its caller or target.
rule linkIsolation(method f, address account) filtered { f -> !f.isView } {
    env e;
    calldataarg args;
    bool writer = f.selector == sig:onInstall(bytes).selector || f.selector == sig:onUninstall(bytes).selector;
    require account != e.msg.sender || !writer;
    address p = parent(account);
    mathint g = generation(account);
    f(e,args);
    assert parent(account) == p && generation(account) == g;
}

rule installedLink(env e, bytes data) {
    address a = e.msg.sender;
    address prior = parent(a);
    mathint g = generation(a);
    onInstall(e,data);
    address p; uint256 supplied;
    p,supplied = requested@withrevert(data);
    assert !lastReverted && prior == 0 && p != 0 && p != a && supplied == g;
    assert parent(a) == p && generation(a) == g;
}

// The low 96 bits can coincide with the old generation. Check the exact value.
rule removedLink(env e, bytes data) {
    env reader;
    require reader.msg.value == 0;
    address a = e.msg.sender;
    address prior = parent(a);
    uint256 g = generation(a);
    bytes32 digest = keccak256(chain(reader),a,g);
    onUninstall(e,data);
    assert prior != 0 && parent(a) == 0;
    assert generation(a) == to_mathint(assert_uint256(digest)) % 2^96;
}
