// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {LibString} from "solady/utils/LibString.sol";
import {GrantWords} from "../GrantSignaturePolicy/GrantWords.sol";
import {Mock1271} from "../AuthorizationRevocationRegistry/Mock1271.sol";
import {DomainSignatureCalls} from "./DomainSignaturePolicy.t.sol";
import {Vm} from "forge-std/Vm.sol";
import {DelegationVerifier} from "src/verification/DelegationVerifier.sol";

interface DelegationVerifierStorage {
    function snapshotStorage(address target) external returns (bytes32);
}

contract DelegationVerifierIssuer {
    bool public ready;
    bytes32 expected;
    bytes32 proof;

    function prepare(bytes32 digest, bytes32 token, bool approve) external {
        ready = approve;
        expected = digest;
        proof = token;
    }

    function isValidSignature(bytes32 digest, bytes calldata signature) external view returns (bytes4) {
        return ready && digest == expected && signature.length == 32 && bytes32(signature) == proof
            ? this.isValidSignature.selector
            : bytes4(0xffffffff);
    }
}

contract DelegationVerifierSha {
    fallback(bytes calldata data) external returns (bytes memory) {
        // Pin both canonical JWKs to their SHA-256 vectors and use a digest token for B.
        if (data.length == 66) return abi.encode(keccak256(data));
        bytes32 expected = keccak256(
            '{"crv":"P-256","kty":"EC","x":"axfR8uEsQkf4vOblY6RA8ncDfYEt6zOg9KE5RdiYwpY","y":"T-NC4v4af5uO5-tKfA-eFivOM1drMV7Oy7ZAaDe_UfU"}'
        );
        if (keccak256(data) == expected) {
            return abi.encodePacked(hex"c71d01700fb0328870f1ab580c939eea9786328764946db04470655c732f9743");
        }
        bytes32 second = keccak256(
            '{"crv":"P-256","kty":"EC","x":"fPJ7GI0DT36KUjgDBLUaw8CJaeJ38hs1pgtI_EdmmXg","y":"B3dVENuO0EApPZrGn3Qw27p9reY86YIpngS3nSJ4c9E"}'
        );
        assert(keccak256(data) == second);
        return abi.encodePacked(hex"021a87cda6170393339830abb2c794b150462b27e10e1bde931d131e31ffc481");
    }
}

contract DelegationVerifierP256 {
    bytes32 expected;

    fallback(bytes calldata data) external returns (bytes memory) {
        return abi.encode(keccak256(data) == expected ? uint256(1) : 0);
    }
}

/// @custom:halmos --loop 44
contract DelegationVerifierSymbolic is GrantWords, DomainSignatureCalls {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    DelegationVerifierStorage constant svm =
        DelegationVerifierStorage(address(uint160(uint256(keccak256("svm cheat code")))));
    address constant ISSUER = address(0xabcd);
    string constant ACCOUNT = "eip155:8453:0x000000000000000000000000000000000000abcd";
    bytes32 constant SUFFIX = 0x6492649264926492649264926492649264926492649264926492649264926492;
    DelegationVerifier verifier;

    function setUp() public {
        vm.chainId(8453);
        verifier = new DelegationVerifier();
    }

    function grant(bytes32 id) internal pure returns (DelegationVerifier.Delegation memory g) {
        g.issuer = ACCOUNT;
        g.id = id;
        g.audienceScopes = new DelegationVerifier.AudienceScope[](1);
        g.audienceScopes[0].audience = "https://shop.example";
        g.validUntil = 100;
        g.maxRequestValiditySeconds = 1;
    }

    function separator() internal view returns (bytes32) {
        return keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256("ERC-8128 Delegation"),
                keccak256("1"),
                block.chainid,
                address(verifier)
            )
        );
    }

    function contents(DelegationVerifier.Delegation memory g) internal pure returns (bytes32) {
        (bytes32[11] memory f,) = _grantWords(g);
        bytes memory audiences;
        for (uint256 i; i < g.audienceScopes.length; i++) {
            DelegationVerifier.AudienceScope memory entry = g.audienceScopes[i];
            bytes memory scopes;
            for (uint256 j; j < entry.scopes.length; j++) {
                scopes = bytes.concat(scopes, keccak256(bytes(entry.scopes[j])));
            }
            audiences = bytes.concat(
                audiences,
                keccak256(
                    abi.encode(
                        keccak256("AudienceScope(string audience,string[] scopes)"),
                        keccak256(bytes(entry.audience)),
                        keccak256(scopes)
                    )
                )
            );
        }
        bytes memory head = abi.encode(keccak256(GRANT_TYPE), f[0], f[1], keccak256(audiences));
        return keccak256(bytes.concat(head, abi.encode(f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9], f[10])));
    }

    function proof(DelegationVerifier.Delegation memory g) internal view returns (bytes memory) {
        return bytes.concat(hex"1901", separator(), contents(g));
    }

    function expectedDigest(DelegationVerifier.Delegation memory g) internal view returns (bytes32) {
        return keccak256(proof(g));
    }

    function check_domain(uint64 chain) public {
        vm.chainId(chain);
        bytes memory expected = abi.encode(
            bytes1(0x0f), "ERC-8128 Delegation", "1", chain, address(verifier), bytes32(0), new uint256[](0)
        );
        bytes memory actual = checkedRead(address(verifier), abi.encodeCall(verifier.eip712Domain, ()), expected.length);
        assert(keccak256(actual) == keccak256(expected));
    }

    function componentHash(DelegationVerifier.Delegation memory g) internal view returns (bytes32) {
        bytes32 actual = bytes32(checkedRead(address(verifier), abi.encodeCall(verifier.hashGrantStruct, (g)), 32));
        assert(actual == contents(g));
        bytes32 digest = bytes32(checkedRead(address(verifier), abi.encodeCall(verifier.hashGrant, (g)), 32));
        assert(digest == expectedDigest(g));
        return digest;
    }

    function check_requiredComponents(bytes32 id, bool third) public view {
        DelegationVerifier.Delegation memory g = grant(id);
        g.requiredComponents = new string[](third ? 3 : 2);
        g.requiredComponents[0] = "@method";
        g.requiredComponents[1] = "@authority";
        if (third) g.requiredComponents[2] = "@path";
        bytes32 original = componentHash(g);
        g.requiredComponents[0] = "@authority";
        g.requiredComponents[1] = "@method";
        assert(componentHash(g) != original);
    }

    function check_proof(bytes32 id, uint64 epoch, uint32 depth, bytes32 parent) public view {
        DelegationVerifier.Delegation memory g = grant(id);
        g.epoch = epoch;
        g.remainingDelegations = depth;
        g.parentGrantHash = parent;
        g.delegate = "delegate";
        g.delegateProfile = "erc8128";
        g.validAfter = 1;
        g.requiredComponents = new string[](1);
        g.requiredComponents[0] = "@method";
        g.audienceScopes[0].scopes = new string[](2);
        g.audienceScopes[0].scopes[0] = "read";
        g.audienceScopes[0].scopes[1] = "write";
        assert(bytes32(checkedRead(address(verifier), abi.encodeCall(verifier.domainSeparator, ()), 32)) == separator());
        assert(
            bytes32(checkedRead(address(verifier), abi.encodeCall(verifier.hashGrantStruct, (g)), 32)) == contents(g)
        );
        bytes memory message = proof(g);
        bytes memory result = checkedRead(address(verifier), abi.encodeCall(verifier.proofMessage, (g)), 160);
        assert(message.length == 66 && keccak256(result) == keccak256(abi.encode(message)));
        assert(
            bytes32(checkedRead(address(verifier), abi.encodeCall(verifier.hashGrant, (g)), 32)) == keccak256(message)
        );
    }

    function configure(address issuer, bytes32 digest, bytes32 token, bool approve) internal {
        checkedWrite(issuer, abi.encodeCall(DelegationVerifierIssuer.prepare, (digest, token, approve)));
    }

    function booleanResult(bytes memory result) internal pure returns (bool) {
        assert(uint256(bytes32(result)) <= 1);
        return uint256(bytes32(result)) == 1;
    }

    function verify(DelegationVerifier.Delegation memory g, bytes memory sig) internal returns (bool) {
        return verifyAs(g, ISSUER, sig);
    }

    function verifyAs(DelegationVerifier.Delegation memory g, address issuer, bytes memory sig)
        internal
        returns (bool)
    {
        bytes32 beforeState = svm.snapshotStorage(address(verifier));
        (bool ok, bytes memory result) =
            address(verifier).call(abi.encodeCall(verifier.verifyEthereumGrant, (g, issuer, sig)));
        assert(ok && result.length == 32);
        assert(beforeState == svm.snapshotStorage(address(verifier)));
        return booleanResult(result);
    }

    // Only the canonical chain and address identify the issuer, even with an approving wallet.
    function check_account(bytes32 id, bool wrongChain, bool wrongAddress, bool approve, bytes32 token) public {
        DelegationVerifier.Delegation memory g = grant(id);
        if (wrongChain) vm.chainId(1);
        if (wrongAddress) g.issuer = "eip155:8453:0x000000000000000000000000000000000000abce";
        vm.etch(ISSUER, type(DelegationVerifierIssuer).runtimeCode);
        configure(ISSUER, expectedDigest(g), token, approve);
        assert(verify(g, abi.encode(token)) == (!wrongChain && !wrongAddress && approve && token != SUFFIX));
    }

    function accountCase(address issuer, string memory account, bool valid) internal {
        DelegationVerifier.Delegation memory g = grant(0);
        g.issuer = account;
        vm.etch(issuer, type(DelegationVerifierIssuer).runtimeCode);
        configure(issuer, expectedDigest(g), 0, true);
        assert(verifyAs(g, issuer, abi.encode(bytes32(0))) == valid);
    }

    function check_canonical() public {
        address full = address(type(uint160).max);
        vm.chainId(1);
        accountCase(full, "eip155:1:0xffffffffffffffffffffffffffffffffffffffff", true);
        accountCase(full, "eip155:01:0xffffffffffffffffffffffffffffffffffffffff", false);
        accountCase(full, "eip155:1:0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF", false);
        accountCase(ISSUER, "eip155:1:0xabcd", false);
        accountCase(address(0), "eip155:1:0x0000000000000000000000000000000000000000", false);
        vm.chainId(10);
        accountCase(full, "eip155:10:0xffffffffffffffffffffffffffffffffffffffff", true);
        vm.chainId(11155111);
        accountCase(full, "eip155:11155111:0xffffffffffffffffffffffffffffffffffffffff", true);
    }

    // With no code only canonical v and low s may authorize the exact recovered issuer.
    function check_eoa(bytes32 id, bytes32 r, bytes32 s, uint8 v) public {
        DelegationVerifier.Delegation memory g = grant(id);
        bool valid = ecrecover(expectedDigest(g), v, r, s) == ISSUER && (v == 27 || v == 28)
            && uint256(s) <= 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;
        assert(verify(g, abi.encodePacked(r, s, v)) == valid);
    }

    // Neither compact nor trailing-byte signatures are EOA proofs.
    /// @custom:halmos --array-lengths sig={0,64,66}
    function check_length(bytes memory sig) public {
        assert(!verify(grant(0), sig));
    }

    // Code always selects ERC-1271 even when a 65-byte proof could recover the issuer.
    function check_code(bytes32 id, bytes32 r, bytes32 s) public {
        vm.etch(ISSUER, type(DelegationVerifierIssuer).runtimeCode);
        bytes memory sig = abi.encodePacked(r, s, uint8(27));
        DelegationVerifier.Delegation memory g = grant(id);
        assert(!verify(g, sig));
        vm.etch(ISSUER, type(Mock1271).runtimeCode);
        checkedWrite(ISSUER, abi.encodeCall(Mock1271.configure, (expectedDigest(g), sig, true)));
        assert(verify(g, sig));
    }

    // ERC-6492 checks the inner signature before preparation and rolls back every preparation write.
    function check_wrapper(bytes32 id, bytes32 token, bool alreadyReady, bool approve) public {
        DelegationVerifier.Delegation memory g = grant(id);
        vm.etch(ISSUER, type(DelegationVerifierIssuer).runtimeCode);
        DelegationVerifierIssuer wallet = DelegationVerifierIssuer(ISSUER);
        bytes32 digest = expectedDigest(g);
        if (alreadyReady) configure(address(wallet), digest, token, true);
        bytes32 beforeState = svm.snapshotStorage(ISSUER);
        bytes memory data = abi.encodeCall(wallet.prepare, (digest, token, approve));
        bytes memory sig = bytes.concat(abi.encode(ISSUER, data, abi.encode(token)), SUFFIX);
        assert(verify(g, sig) == (alreadyReady || approve));
        assert(svm.snapshotStorage(ISSUER) == beforeState);
    }

    function deploy(bytes32 digest, bytes32 token) external {
        DelegationVerifierIssuer wallet = new DelegationVerifierIssuer{salt: bytes32(0)}();
        configure(address(wallet), digest, token, true);
        touched = true;
    }

    function check_counterfactual(bytes32 id, bytes32 token) public {
        address issuer = address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            hex"ff", address(this), bytes32(0), keccak256(type(DelegationVerifierIssuer).creationCode)
                        )
                    )
                )
            )
        );
        assert(issuer.code.length == 0);
        DelegationVerifier.Delegation memory g = grant(id);
        g.issuer = string.concat("eip155:8453:", LibString.toHexString(issuer));
        bytes memory data = abi.encodeCall(this.deploy, (expectedDigest(g), token));
        bytes memory sig = bytes.concat(abi.encode(address(this), data, abi.encode(token)), SUFFIX);
        for (uint256 i; i < 2; i++) {
            assert(verifyAs(g, issuer, sig));
            assert(!touched && issuer.code.length == 0);
            for (uint256 j; j < 3; j++) {
                assert(vm.load(issuer, bytes32(j)) == 0);
            }
        }
    }

    function check_malformedWrappers(bytes32 token) public {
        DelegationVerifier.Delegation memory g = grant(0);
        vm.etch(ISSUER, type(DelegationVerifierIssuer).runtimeCode);
        configure(ISSUER, expectedDigest(g), token, true);
        assert(verify(g, bytes.concat(abi.encode(ISSUER, bytes(""), abi.encode(token)), SUFFIX)));
        assert(!verify(g, bytes.concat(abi.encode(ISSUER, 96, 128, 0, 33, token), SUFFIX)));
        assert(!verify(g, bytes.concat(abi.encode(ISSUER, 96, 128, 65, 32, token), SUFFIX)));
        bytes memory truncated = abi.encode(ISSUER, 96, 128, 0, 64, token);
        bytes memory badOffset = abi.encode(ISSUER, 96, 224, 0, 32, token);
        assert(!verify(g, bytes.concat(truncated, SUFFIX)));
        assert(!verify(g, bytes.concat(badOffset, SUFFIX)));
    }

    function prepare(bool spoof) external {
        if (spoof) revert DelegationVerifier.ProofResult(true);
        touched = true;
    }

    bool private touched;

    // A factory cannot persist a write or supply its own proof result for an undeployed issuer.
    function check_factory(bytes32 id, bytes32 token, bool spoof) public {
        bytes memory data = abi.encodeCall(this.prepare, (spoof));
        bytes memory sig = bytes.concat(abi.encode(address(this), data, abi.encode(token)), SUFFIX);
        assert(!verify(grant(id), sig));
        assert(!touched);
    }

    // External callers get OnlySelf from both simulation entry points.
    /// @custom:halmos --array-lengths sig={0,32}
    function check_onlySelf(address issuer, bytes32 digest, bytes memory sig) public {
        bytes memory reason = abi.encodeWithSelector(DelegationVerifier.OnlySelf.selector);
        (bool ok, bytes memory result) =
            address(verifier).call(abi.encodeCall(verifier.simulateCounterfactual, (issuer, digest, sig)));
        assert(!ok && keccak256(result) == keccak256(reason));
        (ok, result) = address(verifier).call(abi.encodeCall(verifier.checkCounterfactual, (issuer, digest, sig)));
        assert(!ok && keccak256(result) == keccak256(reason));
    }

    function modelSha() internal {
        // Halmos 0.3.3 miscounts SHA-256 input bits. This stand-in leaves real hashing and signing
        // to DelegationVerifierTest.testP256SignsSha256OfBAndBindsIssuerKey.
        bytes memory code = type(DelegationVerifier).runtimeCode;
        assert(keccak256(code) == 0x69d2e7785175fb12fb12032cf8a9cfff8bc506d669d975aa5b49016fec08b28a);
        assert(code[0x30a] == 0x60 && code[0x30b] == 0x02 && code[0x3e4] == 0x60 && code[0x3e5] == 0x02);
        code[0x30b] = 0xee;
        code[0x3e5] = 0xee;
        vm.etch(address(verifier), code);
        vm.etch(address(0xee), type(DelegationVerifierSha).runtimeCode);
    }

    string constant FIRST = "urn:ietf:params:oauth:jwk-thumbprint:sha-256:xx0BcA-wMohw8atYDJOe6peGModklG2wRHBlXHMvl0M";
    string constant SECOND = "urn:ietf:params:oauth:jwk-thumbprint:sha-256:AhqHzaYXA5MzmDCrsseUsVBGKyfhDhvekx0THjH_xIE";
    address constant FALLBACK = 0x000000000000D01eA45F9eFD5c54f037Fa57Ea1a;

    function p256(
        DelegationVerifier.Delegation memory g,
        bytes32 x,
        bytes32 y,
        bytes32 r,
        bytes32 s,
        address backend,
        bool approve
    ) internal returns (bool) {
        if (backend != address(0)) {
            vm.etch(backend, type(DelegationVerifierP256).runtimeCode);
            bytes32 expected = keccak256(abi.encode(expectedDigest(g), r, s, x, y));
            vm.store(backend, 0, approve ? expected : ~expected);
        }
        bytes memory data = abi.encodeCall(verifier.verifyP256Grant, (g, x, y, abi.encode(r, s)));
        bytes memory result = checkedRead(address(verifier), data, 32);
        return booleanResult(result);
    }

    bytes32 constant X = 0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296;
    bytes32 constant Y = 0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5;

    /// @custom:halmos --array-lengths sig={0,63,65}
    function check_p256Length(bytes memory sig) public view {
        DelegationVerifier.Delegation memory g = grant(0);
        g.issuer = FIRST;
        bytes memory data = abi.encodeCall(verifier.verifyP256Grant, (g, X, Y, sig));
        assert(!booleanResult(checkedRead(address(verifier), data, 32)));
    }

    function check_thumbprint(bytes32 id, bytes32 r, bytes32 s, bool matching, bool available) public {
        modelSha();
        DelegationVerifier.Delegation memory g = grant(id);
        if (matching) g.issuer = FIRST;
        assert(p256(g, X, Y, r, s, available ? address(0x100) : address(0), true) == (matching && available));
    }

    function check_backends(bytes32 id, bytes32 r, bytes32 s, bool native, bool approve) public {
        modelSha();
        DelegationVerifier.Delegation memory g = grant(id);
        bytes32 x = 0x7cf27b188d034f7e8a52380304b51ac3c08969e277f21b35a60b48fc47669978;
        bytes32 y = 0x07775510db8ed040293d9ac69f7430dbba7dade63ce982299e04b79d227873d1;
        address backend = native ? address(0x100) : FALLBACK;
        g.issuer = SECOND;
        assert(p256(g, x, y, r, s, backend, approve) == approve);
        g.issuer = FIRST;
        assert(!p256(g, x, y, r, s, backend, true));
    }

    function reach_domain(uint64 chain) public {
        check_domain(chain);
        assert(false);
    }

    /// @custom:halmos --array-lengths sig={0,63,65}
    function reach_p256Length(bytes memory sig) public view {
        check_p256Length(sig);
        assert(false);
    }
}
