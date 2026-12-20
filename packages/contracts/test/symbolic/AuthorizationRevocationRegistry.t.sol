// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {AuthorizationRevocationRegistry} from "src/registries/AuthorizationRevocationRegistry.sol";

contract AuthorizationRevocationRegistrySymbolic {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    AuthorizationRevocationRegistry private registry;

    function setUp() public {
        registry = new AuthorizationRevocationRegistry();
    }

    // Revocation persists across epochs. Both records belong to the calling issuer.
    function check_status(bytes32 id, address issuer, address probe, bytes32 other) public {
        vm.prank(issuer);
        registry.revoke(id);
        vm.prank(issuer);
        assert(registry.advanceEpoch() == 1);
        vm.prank(issuer);
        assert(registry.advanceEpoch() == 2);
        (bool revoked, uint64 epoch) = registry.status(probe, other);
        assert(revoked == (probe == issuer && other == id));
        assert(epoch == (probe == issuer ? 2 : 0));
    }

    // ERC-5267 advertises exactly the four fields used by the signed revocation.
    function check_domain(uint64 chain) public {
        vm.chainId(chain);
        (bool ok, bytes memory domain) = address(registry).staticcall(abi.encodeCall(registry.eip712Domain, ()));
        bytes memory expected = abi.encode(
            bytes1(0x0f), "ERC-8128 Delegation Registry", "1", chain, address(registry), bytes32(0), new uint256[](0)
        );
        assert(ok && domain.length == expected.length && keccak256(domain) == keccak256(expected));
    }

    // A 65-byte EOA proof revokes exactly the named ID on canonical recovery of the issuer.
    function check_signed(bytes32 id, bytes32 r, bytes32 s, uint8 v) public {
        address issuer = address(0xabcd);
        bytes32 separator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256("ERC-8128 Delegation Registry"),
                keccak256("1"),
                block.chainid,
                address(registry)
            )
        );
        bytes32 body = keccak256(abi.encode(keccak256("Revocation(address issuer,bytes32 id)"), issuer, id));
        bytes32 digest = keccak256(abi.encodePacked(hex"1901", separator, body));
        bool valid = ecrecover(digest, v, r, s) == issuer && (v == 27 || v == 28)
            && uint256(s) <= 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;
        (bool ok,) =
            address(registry).call(abi.encodeCall(registry.revokeBySig, (issuer, id, abi.encodePacked(r, s, v))));
        assert(ok == valid);
        assert(registry.revoked(issuer, id) == valid);
    }
}
