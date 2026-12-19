// Four iterations copy the four approval arguments. Hash inputs fit in 512 bytes.
// One listed token, a daily period, a 48-bit timestamp and one approval or two
// for the same spender and expiry. Both executions send zero native value.

// The context must contain the entire allowance and it must expire within this day.
function checkApprovals(env e, bytes32 id, address spender, uint160 first, uint160 second, uint48 expiry, bool batch) {
    env reader;
    require reader.msg.value == 0 && reader.msg.sender == e.msg.sender && reader.block.timestamp == e.block.timestamp;
    require currentContract.listLength[id][e.msg.sender] == 1;
    address token = currentContract.spendingLimit[0][id][e.msg.sender].limit.token;
    require token != 0 && currentContract.spendingLimit[0][id][e.msg.sender].limit.period == 86400;
    require e.block.timestamp <= max_uint48;
    bytes data = approvals(reader, token, spender, first, second, expiry, batch);
    bytes context = preCheck(e, id, e.msg.sender, 0, data);
    uint256 window; uint256 charge;
    window, charge = settlement(reader, id, context, 0);
    assert charge == first + second && expiry <= e.block.timestamp + 86399 - e.block.timestamp % 86400 &&
           spender != e.msg.sender && first < max_uint160 && second < max_uint160;
}

rule permitBudget(env e, bytes32 id, address spender, uint160 amount, uint48 expiry) {
    checkApprovals(e, id, spender, amount, 0, expiry, false);
}

// Replacing an allowance in one batch charges both grants, even for the same spender.
rule repeatedApprovals(env e, bytes32 id, address spender, uint160 first, uint160 second, uint48 expiry) {
    checkApprovals(e, id, spender, first, second, expiry, true);
}
