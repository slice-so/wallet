// Two iterations cover a single execution or a nonempty batch of at most two.
// The bytes in each call are symbolic, with no bound on argument or trailing data.
// The unresolved harness answers each STATICCALL independently with arbitrary
// success, length and word. The contract's own _readWord checks the return size.
using CertoraUnresolvedHarness as endpoint;

methods {
    function inspect(bytes,uint256,bool) external returns (uint256,address,bool,uint256) envfree;
    function request(bytes) external returns (bool,bool,uint256) envfree;
    function endpoint.response(address target, uint256 value, bytes input)
        external returns (bool,uint256,bytes32) => read(target,input) ALL;
}

persistent ghost mathint reads;
persistent ghost mapping(mathint => address) destination;
persistent ghost mapping(mathint => bool) identity;
persistent ghost mapping(mathint => bool) registry;
persistent ghost mapping(mathint => uint256) queried;
persistent ghost mapping(mathint => bool) complete;
persistent ghost mapping(mathint => bytes32) reply;

function read(address target, bytes input) returns (bool,uint256,bytes32) {
    bool ok;
    uint256 length;
    bytes32 word;
    bool lookup; bool registration; uint256 store;
    lookup,registration,store = request(input);
    destination[reads] = target;
    identity[reads] = lookup;
    registry[reads] = registration;
    queried[reads] = store;
    complete[reads] = ok && length == 32;
    reply[reads] = word;
    reads = reads + 1;
    return (ok,length,word);
}

// A direct call consumes exactly two answers. SliceCore's address is the low
// 160 bits of its result. The full identity word keys the query and selection.
function permitted(bytes32 id, address a, bytes data, uint256 i, mathint next) returns (uint256,mathint) {
    bool scoped = currentContract.scopes[id][a].count != 0;
    uint256 count; address target; bool direct; uint256 store;
    count,target,direct,store = inspect@withrevert(data,i,scoped);
    assert !lastReverted && count > i && target != a;
    if (direct) {
        assert reads >= next + 2 && complete[next] && complete[next + 1];
        assert identity[next] && destination[next] == target;
        store = assert_uint256(reply[next]);
        assert registry[next + 1] && destination[next + 1] == 0x5Cef0380cE0aD3DAEefef8bDb85dBDeD7965adf9;
        assert queried[next + 1] == store && to_mathint(assert_uint256(reply[next + 1])) % 2^160 == to_mathint(target);
    }
    assert scoped => currentContract.scopes[id][a].selected[store];
    return (count,next + (direct ? 2 : 0));
}

rule executionsAuthorized(env e, bytes32 id, address sender, uint256 value, bytes data) {
    address a = e.msg.sender;
    bool live = currentContract.initialized[id][a];
    reads = 0;
    preCheck(e,id,sender,value,data);
    assert live;
    uint256 count; mathint next;
    count,next = permitted(id,a,data,0,0);
    if (count > 1) {
        uint256 total; mathint end;
        total,end = permitted(id,a,data,1,next);
        assert total == count && reads == end;
    } else {
        assert reads == next;
    }
}
