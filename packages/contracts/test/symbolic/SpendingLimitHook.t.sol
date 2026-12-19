// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ENTRY_POINT_V09} from "../utils/EntryPointV09.sol";
import {Test} from "forge-std/Test.sol";
import {ERC20} from "solady/tokens/ERC20.sol";
import {SpendingLimitHook, SpendingLimit} from "src/hooks/SpendingLimitHook.sol";
import {IERC7579Account} from "src/interfaces/IERC7579Account.sol";
import {Execution} from "src/kernel-v3/src/types/Structs.sol";

contract SpendingLimitHookSymbolic is Test {
    address private constant ACCOUNT = address(0xABCD);
    address private constant OTHER = address(0xDCBA);
    address private constant TOKEN = address(0xCAFE);
    address private constant PERMIT2 = 0x000000000022D473030F116dDEE9F6B43aC78BA3;
    bytes32 private constant ID = bytes32(hex"010211223344");
    bytes32 private constant SECOND = bytes32(hex"010211223355");
    uint48 private constant PERIOD = 1024;
    SpendingLimitHook private hook;

    function setUp() public {
        hook = new SpendingLimitHook();
    }

    function _install(address account, bytes32 id, address token, uint256 cap) private {
        SpendingLimit[] memory limits = new SpendingLimit[](1);
        limits[0] = SpendingLimit(token, cap, PERIOD);
        _configure(account, id, limits);
        (SpendingLimit memory installed,,) = _state(0, id, account);
        assert(installed.period == PERIOD && installed.allowance == cap && installed.token == token);
    }

    function _configure(address account, bytes32 id, SpendingLimit[] memory limits) private {
        vm.prank(account);
        (bool ok,) = address(hook).call(abi.encodeCall(hook.onInstall, (bytes.concat(id, abi.encode(limits)))));
        assert(ok);
    }

    function _single(address target, bytes memory data) private pure returns (bytes memory) {
        return abi.encodeCall(IERC7579Account.execute, (bytes32(0), abi.encodePacked(target, uint256(0), data)));
    }

    function _transfer(uint256 amount) private pure returns (bytes memory) {
        return abi.encodeCall(ERC20.transfer, (OTHER, amount));
    }

    function _permit(address spender, uint160 amount, uint48 expiry) private pure returns (bytes memory) {
        return abi.encodeWithSignature("approve(address,address,uint160,uint48)", TOKEN, spender, amount, expiry);
    }

    function _state(uint256 index, bytes32 id, address account)
        private
        view
        returns (SpendingLimit memory, uint256, uint256)
    {
        (bool ok, bytes memory result) =
            address(hook).staticcall(abi.encodeCall(hook.spendingLimit, (index, id, account)));
        assert(ok && result.length == 160);
        return abi.decode(result, (SpendingLimit, uint256, uint256));
    }

    function _pre(address account, bytes32 id, bytes memory data) private returns (bytes memory) {
        vm.prank(account);
        (bool ok, bytes memory result) =
            address(hook).call(abi.encodeCall(hook.preCheck, (id, ENTRY_POINT_V09, 0, data)));
        if (!ok) {
            assembly { revert(add(result, 32), mload(result)) }
        }
        assert(result.length == 160 || result.length == 192);
        (uint256 offset, uint256 size) = abi.decode(result, (uint256, uint256));
        assert(offset == 32 && size == result.length - 64);
        return abi.decode(result, (bytes));
    }

    // One external frame rolls back the pre-check as well when the post-check refuses a charge.
    function execute(address account, bytes32 id, bytes calldata data, uint96 afterBalance) external {
        bytes memory context = _pre(account, id, data);
        vm.deal(account, afterBalance);
        vm.prank(account);
        (bool ok, bytes memory result) = address(hook).call(abi.encodeCall(hook.postCheck, (id, context)));
        if (!ok) {
            assembly { revert(add(result, 32), mload(result)) }
        }
    }

    function _check(bytes memory data, uint96 afterBalance, bytes4 expectedError, uint256 total) private {
        _check(data, afterBalance, expectedError, total, PERIOD);
    }

    function _check(bytes memory data, uint96 afterBalance, bytes4 expectedError, uint256 total, uint48 period)
        private
    {
        (, uint256 oldWindow, uint256 oldSpent) = _state(0, ID, ACCOUNT);
        (bool ok, bytes memory result) =
            address(this).call(abi.encodeCall(this.execute, (ACCOUNT, ID, data, afterBalance)));
        assert(ok == (expectedError == 0));
        (SpendingLimit memory limit, uint256 window, uint256 spent) = _state(0, ID, ACCOUNT);
        assert(spent == total);
        if (ok) {
            assert(limit.period == period && window == block.timestamp / period);
        } else {
            assert(result.length == 4 && bytes4(result) == expectedError);
            assert(window == oldWindow && spent == oldSpent);
        }
    }

    function _charge(bytes memory data, uint96 afterBalance, uint256 cap, uint256 charge) private {
        bool over = charge > cap;
        _check(data, afterBalance, over ? SpendingLimitHook.ExceedsAllowance.selector : bytes4(0), over ? 0 : charge);
    }

    /// The native charge is the positive balance loss after refunds, bounded by the allowance.
    function check_native(uint96 beforeBalance, uint96 afterBalance, uint256 cap) public {
        _install(ACCOUNT, ID, address(0), cap);
        vm.deal(ACCOUNT, beforeBalance);
        bytes memory data =
            abi.encodeCall(IERC7579Account.execute, (bytes32(0), abi.encodePacked(OTHER, uint256(beforeBalance))));
        _charge(data, afterBalance, cap, beforeBalance > afterBalance ? beforeBalance - afterBalance : 0);
    }

    /// Transfers charge exactly the amount the account sends to another address.
    function check_transfer(address from, address to, uint256 amount, uint256 cap, bool delegated) public {
        _install(ACCOUNT, ID, TOKEN, cap);
        bytes memory data = delegated
            ? abi.encodeCall(ERC20.transferFrom, (from, to, amount))
            : abi.encodeCall(ERC20.transfer, (to, amount));
        _charge(_single(TOKEN, data), 0, cap, to != ACCOUNT && (!delegated || from == ACCOUNT) ? amount : 0);
    }

    /// Listed tokens allow only direct approval of Permit2 and refuse both allowance adjustments.
    function check_approval(address spender, uint256 amount) public {
        _install(ACCOUNT, ID, TOKEN, 0);
        bytes4 invalid = SpendingLimitHook.InvalidExecution.selector;
        _check(
            _single(TOKEN, abi.encodeWithSignature("increaseAllowance(address,uint256)", spender, amount)),
            0,
            invalid,
            0
        );
        _check(
            _single(TOKEN, abi.encodeWithSignature("decreaseAllowance(address,uint256)", spender, amount)),
            0,
            invalid,
            0
        );
        _check(
            _single(TOKEN, abi.encodeCall(ERC20.approve, (spender, amount))),
            0,
            spender == PERMIT2 ? bytes4(0) : invalid,
            0
        );
    }

    /// Permit2 charges the whole finite allowance, refusing self and expirations beyond this window.
    function check_permit(uint40 timestamp, address spender, uint160 amount, uint48 expiry, uint256 cap) public {
        vm.warp(timestamp);
        _install(ACCOUNT, ID, TOKEN, cap);
        bytes memory data = _single(PERMIT2, _permit(spender, amount, expiry));
        if (spender == ACCOUNT || amount == type(uint160).max || expiry > (uint48(timestamp) | 1023)) {
            _check(data, 0, SpendingLimitHook.InvalidExecution.selector, 0);
        } else {
            _charge(data, 0, cap, amount);
        }
    }

    /// A batch sums transfers and both grants to the same spender, even when replacing an allowance.
    function check_batch(uint64 send, uint64 pull, uint64 first, uint64 second, uint256 cap) public {
        _install(ACCOUNT, ID, TOKEN, cap);
        Execution[] memory calls = new Execution[](4);
        calls[0] = Execution(TOKEN, 0, _transfer(send));
        calls[1] = Execution(PERMIT2, 0, _permit(OTHER, first, 0));
        calls[2] = Execution(TOKEN, 0, abi.encodeCall(ERC20.transferFrom, (ACCOUNT, OTHER, pull)));
        calls[3] = Execution(PERMIT2, 0, _permit(OTHER, second, 0));
        bytes memory data = abi.encodeCall(IERC7579Account.execute, (bytes32(hex"01"), abi.encode(calls)));
        _charge(data, 0, cap, uint256(send) + pull + first + second);
    }

    /// Three uint64 transfers share one cap, rejected operations leave it intact and the next window starts fresh.
    /// @custom:halmos --loop 4
    function check_sequence(uint32 timestamp, uint256 cap, uint64[3] calldata amounts, uint64 next) public {
        vm.warp(timestamp);
        _install(ACCOUNT, ID, TOKEN, cap);
        uint256 total;
        for (uint256 i; i < amounts.length; i++) {
            bool over = total + amounts[i] > cap;
            if (!over) total += amounts[i];
            _check(
                _single(TOKEN, _transfer(amounts[i])),
                0,
                over ? SpendingLimitHook.ExceedsAllowance.selector : bytes4(0),
                total
            );
        }
        vm.warp(uint256(timestamp) + PERIOD);
        // A rejected first operation also rolls back the window change.
        _check(
            _single(TOKEN, _transfer(next)),
            0,
            next > cap ? SpendingLimitHook.ExceedsAllowance.selector : bytes4(0),
            next > cap ? total : next
        );
        if (next > cap) _check(_single(TOKEN, _transfer(cap)), 0, 0, cap);
    }

    function _mixedBatch(uint256 nativeCap, uint256 tokenCap, uint64 value, uint64 amount)
        private
        returns (bytes memory)
    {
        SpendingLimit[] memory limits = new SpendingLimit[](2);
        limits[0] = SpendingLimit(address(0), nativeCap, 1);
        limits[1] = SpendingLimit(TOKEN, tokenCap, 37);
        _configure(ACCOUNT, ID, limits);
        (SpendingLimit memory nativeLimit,,) = _state(0, ID, ACCOUNT);
        (SpendingLimit memory tokenLimit,,) = _state(1, ID, ACCOUNT);
        assert(nativeLimit.token == address(0) && nativeLimit.period == 1 && nativeLimit.allowance == nativeCap);
        assert(tokenLimit.token == TOKEN && tokenLimit.period == 37 && tokenLimit.allowance == tokenCap);
        Execution[] memory calls = new Execution[](2);
        calls[0] = Execution(OTHER, value, "");
        calls[1] = Execution(TOKEN, 0, _transfer(amount));
        return abi.encodeCall(IERC7579Account.execute, (bytes32(hex"01"), abi.encode(calls)));
    }

    /// Native outflow and a token transfer must each fit their own budget or the whole batch rolls back.
    function check_mixed(uint256 nativeCap, uint256 tokenCap, uint64 value, uint64 amount) public {
        bytes memory data = _mixedBatch(nativeCap, tokenCap, value, amount);
        vm.warp(73);
        (, uint256 oldWindow, uint256 oldSpent) = _state(1, ID, ACCOUNT);
        vm.deal(ACCOUNT, value);
        bool over = value > nativeCap || amount > tokenCap;
        _check(data, 0, over ? SpendingLimitHook.ExceedsAllowance.selector : bytes4(0), over ? 0 : value, 1);
        (, uint256 window, uint256 spent) = _state(1, ID, ACCOUNT);
        assert(spent == (over ? oldSpent : amount) && window == (over ? oldWindow : 1));
        vm.warp(74);
        vm.deal(ACCOUNT, 1); // The next two token-only operations keep the same native balance.
        _check(_single(TOKEN, _transfer(tokenCap)), 1, 0, 0, 1);
        vm.warp(75);
        _check(_single(TOKEN, _transfer(0)), 1, 0, 0, 1);
        (, window, spent) = _state(1, ID, ACCOUNT);
        assert(window == 2 && spent == tokenCap);
    }

    function check_boundary(bool oneSecond, uint256 cap) public {
        uint48 period = oneSecond ? 1 : 37;
        uint48 boundary = period * 3;
        vm.warp(boundary - 1);
        SpendingLimit[] memory limits = new SpendingLimit[](1);
        limits[0] = SpendingLimit(TOKEN, cap, period);
        _configure(ACCOUNT, ID, limits);
        _check(_single(PERMIT2, _permit(OTHER, 0, boundary)), 0, SpendingLimitHook.InvalidExecution.selector, 0, period);
        _check(_single(PERMIT2, _permit(OTHER, 0, boundary - 1)), 0, 0, 0, period);
        _check(_single(TOKEN, _transfer(cap)), 0, 0, cap, period);
        _check(_single(TOKEN, _transfer(1)), 0, SpendingLimitHook.ExceedsAllowance.selector, cap, period);
        vm.warp(boundary);
        if (cap < type(uint256).max) {
            _check(_single(TOKEN, _transfer(cap + 1)), 0, SpendingLimitHook.ExceedsAllowance.selector, cap, period);
        }
        _check(_single(TOKEN, _transfer(cap)), 0, 0, cap, period);
        (, uint256 window,) = _state(0, ID, ACCOUNT);
        assert(window == 3);
    }

    function check_forbidden(bool first, uint160 amount) public {
        _install(ACCOUNT, ID, TOKEN, type(uint256).max);
        bytes memory pull =
            abi.encodeWithSignature("transferFrom(address,address,uint160,address)", ACCOUNT, OTHER, amount, TOKEN);
        bytes4 invalid = SpendingLimitHook.InvalidExecution.selector;
        _check(_single(PERMIT2, pull), 0, invalid, 0);
        _check(_single(ACCOUNT, ""), 0, invalid, 0);
        Execution[] memory calls = new Execution[](2);
        calls[first ? 1 : 0] = Execution(TOKEN, 0, _transfer(1));
        calls[first ? 0 : 1] = Execution(PERMIT2, 0, pull);
        _check(abi.encodeCall(IERC7579Account.execute, (bytes32(hex"01"), abi.encode(calls))), 0, invalid, 0);
        calls[first ? 0 : 1] = Execution(ACCOUNT, 0, "");
        _check(abi.encodeCall(IERC7579Account.execute, (bytes32(hex"01"), abi.encode(calls))), 0, invalid, 0);
        calls[first ? 0 : 1] = Execution(address(hook), 0, "");
        _check(abi.encodeCall(IERC7579Account.execute, (bytes32(hex"01"), abi.encode(calls))), 0, invalid, 0);
    }

    function check_mode(bytes32 mode) public {
        vm.assume(mode != 0 && mode != bytes32(hex"01")); // Default single and batch are supported.
        _install(ACCOUNT, ID, TOKEN, 1);
        bytes memory payload = abi.encodePacked(TOKEN, uint256(0), _transfer(1));
        if (mode[0] == 0x01) {
            Execution[] memory calls = new Execution[](1);
            calls[0] = Execution(TOKEN, 0, _transfer(1));
            payload = abi.encode(calls);
        }
        _check(
            abi.encodeCall(IERC7579Account.execute, (mode, payload)), 0, SpendingLimitHook.InvalidExecution.selector, 0
        );
    }

    function _active(bytes memory request) private {
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) = address(hook).call(request);
        assert(!ok && result.length == 4 && bytes4(result) == SpendingLimitHook.ActiveExecution.selector);
    }

    function check_active(uint256 cap) public {
        vm.warp(PERIOD);
        _install(ACCOUNT, ID, TOKEN, cap);
        bytes memory data = _single(TOKEN, _transfer(cap));
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) =
            address(hook).call(abi.encodeCall(hook.preCheck, (ID, ENTRY_POINT_V09, 0, data)));
        uint256[] memory charges = new uint256[](1);
        charges[0] = cap;
        bytes memory context = abi.encode(charges);
        assert(ok && result.length == 160 && keccak256(result) == keccak256(abi.encode(context)));
        SpendingLimit[] memory limits = new SpendingLimit[](1);
        limits[0] = SpendingLimit(TOKEN, cap, PERIOD);
        _active(abi.encodeCall(hook.onInstall, (bytes.concat(SECOND, abi.encode(limits)))));
        _active(abi.encodeCall(hook.onUninstall, (bytes.concat(ID))));
        vm.prank(ACCOUNT);
        (ok,) = address(hook).call(abi.encodeCall(hook.postCheck, (ID, context)));
        assert(ok);
        (,, uint256 spent) = _state(0, ID, ACCOUNT);
        assert(spent == cap);
        _installation(true);
        vm.prank(ACCOUNT);
        (ok,) = address(hook).call(abi.encodeCall(hook.onUninstall, (bytes.concat(ID))));
        assert(ok);
        _installation(false);
        (SpendingLimit memory cleared, uint256 window, uint256 used) = _state(0, ID, ACCOUNT);
        assert(cleared.token == address(0) && cleared.allowance == 0 && cleared.period == 0);
        assert(window == 0 && used == 0);
        _install(ACCOUNT, ID, TOKEN, cap);
        _installation(true);
        _untouched(ACCOUNT, ID, cap);
        _spend(ACCOUNT, ID, cap);
        _configure(ACCOUNT, SECOND, limits);
    }

    function _installation(bool installed) private view {
        (bool ok, bytes memory result) = address(hook).staticcall(abi.encodeCall(hook.isInitialized, (ACCOUNT)));
        assert(ok && result.length == 32 && uint256(bytes32(result)) == (installed ? 1 : 0));
        (ok, result) = address(hook).staticcall(abi.encodeCall(hook.listLength, (ID, ACCOUNT)));
        assert(ok && result.length == 32 && uint256(bytes32(result)) == (installed ? 1 : 0));
    }

    /// Spending changes neither another account's budget nor a sibling permission on this account.
    /// Exact branch pruning: with the default 1 ms limit, a loaded machine keeps infeasible paths that reach a
    /// copy of symbolic size, which Halmos can't run.
    /// @custom:halmos --solver-timeout-branching 0
    function check_isolation(uint256 amount, uint256 otherCap, address account, address sibling, bytes4 a, bytes4 b)
        public
    {
        vm.assume(a != b); // Two distinct Kernel permission IDs.
        vm.assume(account != sibling); // Separate wallet installations.
        vm.assume(account != TOKEN && account != OTHER); // Transfer target and recipient are external.
        vm.assume(sibling != TOKEN && sibling != OTHER); // Neither endpoint is the sibling wallet.
        bytes32 id = bytes32(abi.encodePacked(hex"0102", a));
        bytes32 second = bytes32(abi.encodePacked(hex"0102", b));
        _install(account, id, TOKEN, type(uint256).max);
        _install(account, second, TOKEN, otherCap);
        _install(sibling, id, TOKEN, otherCap);
        _spend(account, id, amount);
        _untouched(account, second, otherCap);
        _untouched(sibling, id, otherCap);
    }

    function _spend(address account, bytes32 id, uint256 amount) private {
        bytes memory data = _single(TOKEN, _transfer(amount));
        (bool ok,) = address(this).call(abi.encodeCall(this.execute, (account, id, data, 0)));
        assert(ok);
        (, uint256 window, uint256 spent) = _state(0, id, account);
        assert(window == block.timestamp / PERIOD && spent == amount);
    }

    function _untouched(address account, bytes32 id, uint256 cap) private view {
        (SpendingLimit memory limit, uint256 window, uint256 spent) = _state(0, id, account);
        assert(limit.allowance == cap && limit.token == TOKEN && limit.period == PERIOD);
        assert(window == 0 && spent == 0);
    }

    /// Two full native charges fit in adjacent windows while token spending accumulates.
    function check_adjacentWindows(uint64 value, uint64 amount) public {
        vm.assume(value != 0); // Both windows must consume native funds.
        bytes memory data = _mixedBatch(value, uint256(amount) * 2, value, amount);
        vm.warp(74);
        vm.deal(ACCOUNT, uint96(value) * 2);
        _check(data, value, 0, value, 1);
        (, uint256 window, uint256 spent) = _state(1, ID, ACCOUNT);
        assert(window == 2 && spent == amount);
        vm.warp(75);
        _check(data, 0, 0, value, 1);
        (, window, spent) = _state(1, ID, ACCOUNT);
        assert(window == 2 && spent == uint256(amount) * 2);
    }
}
