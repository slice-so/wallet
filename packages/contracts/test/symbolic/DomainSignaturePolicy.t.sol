// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {PackedUserOperation} from "account-abstraction/interfaces/PackedUserOperation.sol";
import {DomainSignaturePolicy, SignatureDomain} from "src/policies/DomainSignaturePolicy.sol";

contract DomainSignatureAccount {
    function eip712Domain()
        external
        view
        returns (bytes1, string memory, string memory, uint256, address, bytes32, uint256[] memory)
    {
        return (0x0f, "Kernel", "0.4.0", block.chainid, address(this), 0, new uint256[](0));
    }
}

abstract contract DomainSignatureCalls {
    function checkedRead(address target, bytes memory data, uint256 size) internal view returns (bytes memory) {
        (bool ok, bytes memory result) = target.staticcall(data);
        assert(ok);
        assert(result.length == size);
        return result;
    }

    function checkedWrite(address target, bytes memory data) internal {
        (bool ok, bytes memory result) = target.call(data);
        assert(ok);
        assert(result.length == 0);
    }
}

abstract contract DomainSignatureModel is DomainSignatureCalls {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address internal constant ACCOUNT = address(0xaaaa);
    bytes32 internal constant ID = bytes4(0x01020304);

    function digest(SignatureDomain memory d, uint256 chain, bytes32 nestedType, bytes32 body, bool replayable)
        internal
        view
        returns (bytes32)
    {
        bytes32 separator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                d.nameHash,
                d.versionHash,
                chain,
                d.verifyingContract
            )
        );
        bytes memory prefix = abi.encode(nestedType, body, keccak256("Kernel"), keccak256("0.4.0"));
        bytes memory suffix = abi.encode(ACCOUNT, bytes32(0));
        bytes32 nested = keccak256(bytes.concat(prefix, replayable ? bytes("") : abi.encode(block.chainid), suffix));
        return keccak256(abi.encodePacked(hex"1901", separator, nested));
    }

    function inactiveUninstall(DomainSignaturePolicy target, bytes32 id) internal {
        vm.prank(ACCOUNT);
        (bool ok, bytes memory reason) = address(target).call(abi.encodeCall(target.onUninstall, (abi.encode(id))));
        assert(!ok && keccak256(reason) == keccak256(abi.encodeWithSignature("NotInitialized(address)", ACCOUNT)));
    }

    function moduleType(DomainSignaturePolicy target, uint8 kind) internal view {
        bytes memory result = checkedRead(address(target), abi.encodeCall(target.isModuleType, (kind)), 32);
        assert(uint256(bytes32(result)) == (kind == 5 ? 1 : 0));
    }

    function refused(DomainSignaturePolicy target, PackedUserOperation memory op) internal {
        vm.prank(ACCOUNT);
        (bool ok, bytes memory result) = address(target).call(abi.encodeCall(target.checkUserOpPolicy, (ID, op)));
        assert(ok);
        assert(result.length == 32 && uint256(bytes32(result)) == 1);
    }

    function refuseOperations(DomainSignaturePolicy target, PackedUserOperation memory op) internal {
        refused(target, op);
        op.sender = ACCOUNT;
        op.initCode = "";
        op.paymasterAndData = "";
        op.callData = "";
        op.signature = "";
        refused(target, op);
        op.callData =
            abi.encodeWithSignature("execute(bytes32,bytes)", bytes32(0), abi.encodePacked(address(1), uint256(0)));
        op.signature = new bytes(65);
        refused(target, op);
        op.initCode = abi.encodePacked(address(2), bytes4(keccak256("createAccount()")));
        op.paymasterAndData = abi.encodePacked(address(3), uint128(100000), uint128(50000));
        refused(target, op);
    }

    function decision(DomainSignaturePolicy policy, address account, bytes32 id, bytes32 hash, bytes memory slot)
        internal
        returns (uint256)
    {
        vm.prank(account);
        bytes memory result =
            checkedRead(address(policy), abi.encodeCall(policy.checkSignaturePolicy, (id, address(0), hash, slot)), 32);
        return abi.decode(result, (uint256));
    }
}

/// @custom:halmos --loop 12
contract DomainSignaturePolicySymbolic is DomainSignatureModel {
    DomainSignaturePolicy policy;

    function setUp() public {
        policy = new DomainSignaturePolicy();
        vm.etch(ACCOUNT, type(DomainSignatureAccount).runtimeCode);
    }

    function install(bytes32 id, uint48 expiry, SignatureDomain[] memory list)
        internal
        returns (bool ok, bytes memory result)
    {
        vm.prank(ACCOUNT);
        return address(policy).call(abi.encodeCall(policy.onInstall, (bytes.concat(id, abi.encode(expiry, list)))));
    }

    // Only the indexed domain's nested digest returns the exact expiry Kernel enforces.
    function check_digest(
        SignatureDomain memory first,
        SignatureDomain memory second,
        uint48 expiry,
        uint256 index,
        bytes32 kind,
        bytes32 body,
        bool replayable,
        bytes32 hash
    ) public {
        SignatureDomain[] memory list = new SignatureDomain[](2);
        list[0] = first;
        list[1] = second;
        (bool ok,) = install(ID, expiry, list);
        assert(ok == (expiry != 0));
        bytes32 expected = digest(index == 0 ? first : second, block.chainid, kind, body, replayable);
        uint256 result = decision(policy, ACCOUNT, ID, hash, abi.encode(index, kind, body, replayable));
        assert(result == (expiry != 0 && index < 2 && hash == expected ? uint256(expiry) << 160 : 1));
    }

    // Neither replay mode permits another chain, account or permission to supply the domain.
    function check_isolation(SignatureDomain memory d, bytes32 kind, bytes32 body, bool replayable) public {
        SignatureDomain[] memory list = new SignatureDomain[](1);
        list[0] = d;
        (bool ok,) = install(ID, 100, list);
        assert(ok);
        bytes memory slot = abi.encode(0, kind, body, replayable);
        bytes32 hash = digest(d, block.chainid, kind, body, replayable);
        assert(decision(policy, ACCOUNT, ID, hash, slot) == uint256(100) << 160);
        assert(decision(policy, ACCOUNT, ID, digest(d, block.chainid ^ 1, kind, body, replayable), slot) == 1);
        vm.etch(address(0xbbbb), type(DomainSignatureAccount).runtimeCode);
        assert(decision(policy, address(0xbbbb), ID, hash, slot) == 1);
        bytes32 other = bytes4(0x05060708);
        assert(decision(policy, ACCOUNT, other, hash, slot) == 1);
        list[0].nameHash = ~d.nameHash;
        (ok,) = install(other, 100, list);
        assert(ok);
        vm.prank(address(0xbbbb));
        checkedWrite(
            address(policy), abi.encodeCall(policy.onInstall, (bytes.concat(ID, abi.encode(uint48(100), list))))
        );
        assert(decision(policy, ACCOUNT, other, hash, slot) == 1);
        assert(decision(policy, ACCOUNT, ID, digest(list[0], block.chainid, kind, body, replayable), slot) == 1);
        assert(decision(policy, ACCOUNT, ID, hash, slot) == uint256(100) << 160);
    }

    // Check both replay modes with 0, 96 or 127 bytes, trailing data and noncanonical flags.
    function check_encoding(bytes32 kind, bytes32 body, bool replayable, uint256 flag) public {
        SignatureDomain[] memory list = new SignatureDomain[](1);
        list[0] = SignatureDomain(keccak256("shop"), keccak256("1"), address(1));
        (bool ok,) = install(ID, 100, list);
        assert(ok);
        bytes32 hash = digest(list[0], block.chainid, kind, body, replayable);
        bytes memory slot = abi.encode(0, kind, body, replayable);
        assert(decision(policy, ACCOUNT, ID, hash, slot) == uint256(100) << 160);
        assert(decision(policy, ACCOUNT, ID, hash, bytes.concat(slot, hex"00")) == 1);
        assert(decision(policy, ACCOUNT, ID, hash, bytes.concat(slot, bytes32(0))) == 1);
        assert(decision(policy, ACCOUNT, ID, hash, "") == 1);
        assert(decision(policy, ACCOUNT, ID, hash, abi.encode(0, kind, body)) == 1);
        assert(decision(policy, ACCOUNT, ID, hash, bytes.concat(abi.encode(0, kind, body), bytes31(0))) == 1);
        if (flag > 1) assert(decision(policy, ACCOUNT, ID, hash, abi.encode(0, kind, body, flag)) == 1);
    }

    // Check each index for lists of one to eight domains. Reject lengths 0, 9, 10 and 12.
    /// @custom:halmos --array-lengths list={0,1,2,3,4,5,6,7,8,9,10,12}
    function check_count(SignatureDomain[] memory list) public {
        (bool ok, bytes memory result) = install(ID, 100, list);
        assert(ok == (list.length >= 1 && list.length <= 8));
        if (!ok) {
            assert(bytes4(result) == DomainSignaturePolicy.InvalidConfiguration.selector);
            return;
        }
        configuration(ID, 100, list.length, false);
        for (uint256 i; i < list.length; i++) {
            domain(ID, i, list[i]);
            bytes32 hash = digest(list[i], block.chainid, 0, 0, false);
            assert(
                decision(policy, ACCOUNT, ID, hash, abi.encode(i, bytes32(0), bytes32(0), false)) == uint256(100) << 160
            );
        }
        remove(ID, list);
    }

    function configuration(bytes32 id, uint48 expiry, uint256 count, bool retired) internal view {
        bytes memory data = checkedRead(address(policy), abi.encodeCall(policy.configuration, (id, ACCOUNT)), 96);
        assert(keccak256(data) == keccak256(abi.encode(expiry, count, retired)));
    }

    function domain(bytes32 id, uint256 i, SignatureDomain memory expected) internal view {
        bytes memory data = checkedRead(address(policy), abi.encodeCall(policy.domains, (i, id, ACCOUNT)), 96);
        assert(keccak256(data) == keccak256(abi.encode(expected)));
    }

    function remove(bytes32 id, SignatureDomain[] memory list) internal {
        vm.prank(ACCOUNT);
        checkedWrite(address(policy), abi.encodeCall(policy.onUninstall, (abi.encode(id))));
        configuration(id, 0, 0, true);
        for (uint256 i; i < list.length; i++) {
            domain(id, i, SignatureDomain(0, 0, address(0)));
            bytes32 hash = digest(list[i], block.chainid, 0, 0, false);
            assert(decision(policy, ACCOUNT, id, hash, abi.encode(i, bytes32(0), bytes32(0), false)) == 1);
        }
        (bool renewed, bytes memory result) = install(id, 101, list);
        assert(
            !renewed
                && keccak256(result)
                    == keccak256(abi.encodeWithSelector(DomainSignaturePolicy.RetiredId.selector, id, ACCOUNT))
        );
    }

    function check_moduleType(uint8 kind) public view {
        moduleType(policy, kind);
    }

    // A live or retired permission cannot be installed again.
    function check_once(bytes4 permission, SignatureDomain memory d) public {
        SignatureDomain[] memory list = new SignatureDomain[](1);
        list[0] = d;
        bytes32 id = permission;
        inactiveUninstall(policy, id);
        (bool ok,) = install(id, 100, list);
        assert(ok);
        (bool duplicate, bytes memory reason) = install(id, 101, list);
        assert(
            !duplicate
                && keccak256(reason) == keccak256(abi.encodeWithSignature("AlreadyInitialized(address)", ACCOUNT))
        );
        bytes memory slot = abi.encode(0, bytes32(0), bytes32(0), false);
        bytes32 hash = digest(d, block.chainid, 0, 0, false);
        assert(decision(policy, ACCOUNT, id, hash, slot) == uint256(100) << 160);
        remove(id, list);
        inactiveUninstall(policy, id);
    }

    // A live permission refuses the sampled user operations.
    /// @custom:halmos --default-bytes-lengths 1
    function check_noOperations(PackedUserOperation calldata op) public {
        SignatureDomain[] memory list = new SignatureDomain[](1);
        list[0] = SignatureDomain(keccak256("a"), keccak256("1"), address(1));
        (bool ok,) = install(ID, 100, list);
        assert(ok);
        refuseOperations(policy, op);
    }

    function reach_moduleType(uint8 kind) public view {
        check_moduleType(kind);
        assert(false);
    }
}
