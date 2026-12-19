// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {IKernelFactoryDeploy, KernelInstall} from "src/factories/Erc6492BootstrapFactory.sol";
import {Ownable} from "solady/auth/Ownable.sol";
import {Staker} from "src/Staker.sol";
import {DeployFailed, InvalidOwner, InvalidSignature, NotApprovedFactory} from "src/types/Error.sol";

contract StakerDestination {
    bytes32 public received;
    bool public refuse;
    address private account;

    function configure(bool value, address answer) external {
        account = answer;
        refuse = value;
    }

    fallback(bytes calldata data) external payable returns (bytes memory) {
        require(!refuse && received == 0);
        received = keccak256(abi.encode(msg.sender, msg.value, data));
        return abi.encode(account);
    }
}

contract StakerSymbolic is Test {
    address private constant OWNER = address(0xA11CE);
    Staker private staker;
    StakerDestination private destination;

    function setUp() public {
        staker = new Staker(OWNER);
        destination = new StakerDestination();
    }

    function _word(address target, bytes memory data) private view returns (bytes32) {
        (bool ok, bytes memory result) = target.staticcall(data);
        assert(ok && result.length == 32);
        return bytes32(result);
    }

    function _state(address factory, bool approved, uint256 nonce) private view {
        assert(uint256(_word(address(staker), abi.encodeCall(staker.approved, (factory)))) == (approved ? 1 : 0));
        assert(uint256(_word(address(staker), abi.encodeCall(staker.nonces, (factory)))) == nonce);
    }

    function _decide(address factory, bool approval) private {
        vm.prank(OWNER);
        (bool ok,) = address(staker).call(abi.encodeCall(staker.approveFactory, (factory, approval)));
        assert(ok);
    }

    function _exercise(address caller, bytes memory request, bytes memory expected, uint64 value) private {
        vm.deal(caller, value);
        vm.prank(caller);
        (bool ok, bytes memory result) = address(staker).call{value: value}(request);
        assert(ok == (caller == OWNER));
        if (!ok) assert(result.length == 4 && bytes4(result) == Ownable.Unauthorized.selector);
        assert(
            _word(address(destination), abi.encodeCall(destination.received, ()))
                == (ok ? keccak256(abi.encode(address(staker), uint256(value), expected)) : bytes32(0))
        );
    }

    /// Only the owner can stake, with the supplied delay and value.
    function check_stake(address caller, uint32 delay, uint64 value) public {
        IEntryPoint ep = IEntryPoint(address(destination));
        _exercise(caller, abi.encodeCall(staker.stake, (ep, delay)), abi.encodeCall(ep.addStake, (delay)), value);
    }

    /// Only the owner can start unlocking the stake.
    function check_unlock(address caller) public {
        IEntryPoint ep = IEntryPoint(address(destination));
        _exercise(caller, abi.encodeCall(staker.unlockStake, (ep)), abi.encodeCall(ep.unlockStake, ()), 0);
    }

    /// Only the owner can withdraw to the specified recipient.
    function check_withdraw(address caller, address payable recipient) public {
        IEntryPoint ep = IEntryPoint(address(destination));
        _exercise(
            caller,
            abi.encodeCall(staker.withdrawStake, (ep, recipient)),
            abi.encodeCall(ep.withdrawStake, (recipient)),
            0
        );
    }

    /// Every direct owner decision advances just that factory's nonce, including repeated decisions.
    function check_approval(address caller, address factory, address sibling, bool initial, bool next) public {
        vm.assume(factory != sibling); // Independent factory slots.
        _decide(factory, initial);
        _state(factory, initial, 1);
        _state(sibling, false, 0);
        _decide(sibling, !initial);
        vm.prank(caller);
        (bool ok, bytes memory result) = address(staker).call(abi.encodeCall(staker.approveFactory, (factory, next)));
        assert(ok == (caller == OWNER));
        if (!ok) assert(result.length == 4 && bytes4(result) == Ownable.Unauthorized.selector);
        _state(factory, ok ? next : initial, ok ? 2 : 1);
        _state(sibling, !initial, 1);
    }

    /// Deployment requires current approval, forwards value and calldata once, and reports factory failure.
    function check_deployment(bool previous, bool approved, bool refuse, uint256 nonce, uint64 value, address account)
        public
    {
        address factory = address(destination);
        (bool configured,) = factory.call(abi.encodeCall(destination.configure, (refuse, account)));
        assert(configured);
        if (previous) _decide(factory, true);
        _decide(factory, approved);
        _state(factory, approved, previous ? 2 : 1);
        KernelInstall[] memory packages = new KernelInstall[](1);
        packages[0] = KernelInstall(1, address(0x1234), "", "");
        bytes memory data = abi.encodeCall(IKernelFactoryDeploy.deploy, (packages, nonce));
        vm.deal(address(this), value);
        (bool ok, bytes memory result) =
            address(staker).call{value: value}(abi.encodeCall(staker.deployWithFactory, (factory, data)));
        assert(ok == (approved && !refuse));
        if (ok) {
            assert(result.length == 32 && bytes32(result) == bytes32(uint256(uint160(account))));
            assert(
                _word(address(destination), abi.encodeCall(destination.received, ()))
                    == keccak256(abi.encode(address(staker), uint256(value), data))
            );
        } else {
            assert(
                result.length == 4 && bytes4(result) == (approved ? DeployFailed.selector : NotApprovedFactory.selector)
            );
            assert(_word(address(destination), abi.encodeCall(destination.received, ())) == 0);
        }
    }

    function _digest(address factory, bool approval, uint256 nonce) private view returns (bytes32) {
        bytes32 domain = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,address verifyingContract)"),
                keccak256("Staker"),
                keccak256("0.0.1"),
                address(staker)
            )
        );
        bytes32 decision = keccak256(
            abi.encode(
                keccak256("ApproveFactory(address factory,bool approval,uint256 nonce)"), factory, approval, nonce
            )
        );
        return keccak256(abi.encodePacked(hex"1901", domain, decision));
    }

    /// Check both wire encodings against recovery over the current decision.
    function check_signedApproval(
        address factory,
        bool approval,
        bool advanced,
        bytes32 r,
        bytes32 s,
        bool odd,
        bool compact
    ) public {
        if (advanced) _decide(factory, false);
        uint8 v = odd ? 28 : 27;
        bytes memory signature = compact ? abi.encodePacked(r, s) : abi.encodePacked(r, s, v);
        if (compact) {
            v = uint8(27 + (uint256(s) >> 255));
            s = bytes32(uint256(s) & (type(uint256).max >> 1));
        }
        uint256 nonce = advanced ? 1 : 0;
        bool signed = ecrecover(_digest(factory, approval, nonce), v, r, s) == OWNER;
        (bool ok, bytes memory result) =
            address(staker).call(abi.encodeCall(staker.approveFactoryWithSignature, (factory, approval, signature)));
        assert(ok == signed);
        if (!ok) assert(result.length == 4 && bytes4(result) == InvalidSignature.selector);
        _state(factory, signed && approval, nonce + (signed ? 1 : 0));
    }

    /// A signed decision at nonce two expires on use or on a direct decision.
    function check_consumption(
        address factory,
        address sibling,
        bool initial,
        bool approval,
        bool direct,
        bool compact,
        bytes32 r,
        bytes32 s
    ) public {
        vm.assume(factory != sibling); // The other factory has its own nonce.
        _decide(factory, false);
        _decide(factory, initial);
        _decide(sibling, true);
        _state(factory, initial, 2);
        s = bytes32(uint256(s) >> 1);
        vm.assume(ecrecover(_digest(factory, approval, 2), 27, r, s) == OWNER); // Outstanding owner signature.
        vm.assume(ecrecover(_digest(factory, approval, 3), 27, r, s) != OWNER); // Recovery is uninterpreted across digests.
        bytes memory signature = compact ? abi.encodePacked(r, s) : abi.encodePacked(r, s, uint8(27));
        bytes memory request = abi.encodeCall(staker.approveFactoryWithSignature, (factory, approval, signature));
        if (direct) {
            _decide(factory, initial);
        } else {
            (bool accepted,) = address(staker).call(request);
            assert(accepted);
        }
        _state(factory, direct ? initial : approval, 3);
        (bool ok, bytes memory reason) = address(staker).call(request);
        assert(!ok && reason.length == 4 && bytes4(reason) == InvalidSignature.selector);
        _state(factory, direct ? initial : approval, 3);
        _state(sibling, true, 1);
    }

    function _refusedDecision(address factory, bool approval, bytes memory signature, bytes4 errorSelector) private {
        (bool ok, bytes memory reason) =
            address(staker).call(abi.encodeCall(staker.approveFactoryWithSignature, (factory, approval, signature)));
        assert(!ok && reason.length == 4 && bytes4(reason) == errorSelector);
        _state(factory, !approval, 1);
    }

    function check_noOwner(address factory, bool approval, bytes32 r, bytes32 s) public {
        _decide(factory, !approval);
        vm.prank(OWNER);
        (bool ok,) = address(staker).call(abi.encodeCall(staker.renounceOwnership, ()));
        assert(ok && _word(address(staker), abi.encodeCall(staker.owner, ())) == 0);
        _refusedDecision(factory, approval, abi.encodePacked(r, s, uint8(27)), InvalidOwner.selector);
    }

    /// @custom:halmos --array-lengths signature={0,1,32,63,66,96}
    function check_malformedLength(address factory, bool approval, bytes calldata signature) public {
        _decide(factory, !approval);
        _refusedDecision(factory, approval, signature, InvalidSignature.selector);
    }
}
