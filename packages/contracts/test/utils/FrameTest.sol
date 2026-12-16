// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";

/// @dev Where EIP-8141 calls every frame but the sender's from.
address constant FRAME_ENTRY_POINT = address(0xaa);
/// @dev EIP-8141's verifiers that are part of the protocol.
address constant SECP256K1_VERIFIER = address(0x81a1);
address constant LEANSPHINCS_VERIFIER = address(0x81a3);

/// @dev EIP-8141's approval scopes, frame modes and the bits of a frame's flags that hold its scope.
uint256 constant SCOPE_NONE = 0;
uint256 constant SCOPE_PAYMENT = 1;
uint256 constant SCOPE_EXECUTION = 2;
uint256 constant SCOPE_BOTH = 3;
uint256 constant MODE_DEFAULT = 0;
uint256 constant MODE_VERIFY = 1;
uint256 constant MODE_SENDER = 2;
uint256 constant MODE_PROOF = 3;

/// @dev What a transaction's proof frames proved: `verifier` accepted `key`'s signature of `message`.
struct FrameClaim {
    address verifier;
    bytes32 key;
    bytes32 message;
}

/// @dev A frame transaction, as the frame that is running sees it.
struct FrameTx {
    address sender;
    bytes32 sigHash;
    FrameClaim[] claims;
    /// @dev The running frame.
    address target;
    uint256 mode;
    uint256 flags;
    bytes data;
}

/// @dev EIP-8141's opcodes, as functions: no released compiler or forge has them. Each applies the checks its opcode
///      does on the call's own context. Where the opcode's answer depends on the transaction, `setFrameTx` gives it.
contract FrameOpcodes {
    FrameTx private _tx;

    function setFrameTx(FrameTx calldata frameTx) external {
        _tx = frameTx;
    }

    /// @dev `TXPARAM(0x08)`: the hash every signature of the transaction signs.
    function sigHash() external view returns (bytes32) {
        return _tx.sigHash;
    }

    /// @dev `FRAMEPARAM(0x02)` and `FRAMEPARAM(0x06)` of the running frame.
    function frame() external view returns (uint256 mode, uint256 allowedScope) {
        return (_tx.mode, _tx.flags & SCOPE_BOTH);
    }

    /// @dev `HASCLAIM`.
    function hasClaim(address verifier, bytes32 key, bytes32 message) external view returns (bool) {
        for (uint256 i; i < _tx.claims.length; i++) {
            FrameClaim storage claim = _tx.claims[i];
            if (claim.verifier == verifier && claim.key == key && claim.message == message) return true;
        }
        return false;
    }

    /// @dev `APPROVE`, without the payment itself. The caller is the opcode's `ADDRESS`: the account, when its
    ///      fallback runs a module by DELEGATECALL. The opcode ends the frame as RETURN does; here the module returns
    ///      the scope, which is how a static call shows what was approved.
    function approve(uint256 scope) external view returns (uint256) {
        require(msg.sender == _tx.target, "not the frame's target");
        require(scope != SCOPE_NONE && scope & ~(_tx.flags & SCOPE_BOTH) == 0, "not an allowed scope");
        require(scope & SCOPE_EXECUTION == 0 || _tx.target == _tx.sender, "not the sender");
        return scope;
    }
}

/// @dev Where `FrameTest` puts the opcodes, for the modules it tests.
FrameOpcodes constant FRAME = FrameOpcodes(address(uint160(uint256(keccak256("EIP-8141's opcodes")))));

/// @dev Tests an account's validation of EIP-8141's frame transactions, with the names and checks of ZeroDev's
///      FrameTx toolkit (https://github.com/leekt/FrameTx-toolkit, contracts/test/FrameTest.sol), and the opcodes
///      simulated. The toolkit runs real ones on a patched forge, as an earlier draft of the EIP defined them:
///      before proof frames and `HASCLAIM`.
abstract contract FrameTest is Test {
    constructor() {
        vm.etch(address(FRAME), type(FrameOpcodes).runtimeCode);
    }

    /// @dev `account`'s own transaction, at its VERIFY frame.
    function verifyContext(address account, uint256 approvableScopes, bytes32 sigHash)
        internal
        pure
        returns (FrameTx memory ctx)
    {
        ctx.sender = account;
        ctx.sigHash = sigHash;
        ctx.target = account;
        ctx.mode = MODE_VERIFY;
        ctx.flags = approvableScopes;
    }

    /// @dev Calls the account with the frame's data, as ENTRY_POINT does: a VERIFY frame writes nothing.
    function callAccountFrame(address account, FrameTx memory ctx) internal returns (bool ok, bytes memory answer) {
        return callAccountFrame(account, ctx, FRAME_ENTRY_POINT);
    }

    function callAccountFrame(address account, FrameTx memory ctx, address caller)
        internal
        returns (bool ok, bytes memory answer)
    {
        require(ctx.data.length >= 4, "frame data must carry a selector");
        FRAME.setFrameTx(ctx);
        vm.prank(caller, caller);
        return account.staticcall(ctx.data);
    }

    /// @dev The account approves exactly the scope the frame allows.
    function assertApprovesFrame(address account, FrameTx memory ctx, string memory reason) internal {
        (bool ok, bytes memory answer) = callAccountFrame(account, ctx);
        assertTrue(ok, reason);
        assertEq(abi.decode(answer, (uint256)), ctx.flags & SCOPE_BOTH, reason);
    }

    /// @dev A refusal and a scope the frame doesn't allow are both a failed call, so every refusal here differs in
    ///      one thing from a transaction that is approved.
    function assertRefusesFrame(address account, FrameTx memory ctx, string memory reason) internal {
        (bool ok,) = callAccountFrame(account, ctx);
        assertFalse(ok, reason);
    }
}
