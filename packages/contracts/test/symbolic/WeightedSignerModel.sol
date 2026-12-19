// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {IERC7913SignatureVerifier} from "../../src/interfaces/IERC7913SignatureVerifier.sol";

contract SignerProofVerifier is IERC7913SignatureVerifier {
    function verify(bytes calldata key, bytes32 digest, bytes calldata proof) external pure returns (bytes4) {
        return proof.length == 32 && bytes32(proof) == keccak256(abi.encodePacked(key, digest))
            ? this.verify.selector
            : bytes4(0xffffffff);
    }
}

contract EchoKeyVerifier is IERC7913SignatureVerifier {
    function verify(bytes calldata key, bytes32 digest, bytes calldata proof) external pure returns (bytes4) {
        return keccak256(proof) == keccak256(abi.encodePacked(key, digest)) ? this.verify.selector : bytes4(0xffffffff);
    }
}

// Halmos models ECRECOVER as an uninterpreted function. EOA checks establish digests, fields and
// recovered-address comparisons, not signature validity. Foundry exercises real signatures in
// testEachKeyTypeValidatesBothAdaptersAndStatelessSignatures, testAllMixedPairsReachThresholdOnlyTogether
// and testValidSplitSignature.
abstract contract SignerModel {
    address internal constant SECOND = address(0xbbcd);
    address internal constant OTHER = address(0xdddd);

    function expectCall(address account, address target, bytes memory input, bytes memory expected) internal {
        vm.prank(account);
        (bool ok, bytes memory result) = target.call(input);
        vm.assertTrue(ok);
        assert(result.length == expected.length);
        assert(keccak256(result) == keccak256(expected));
    }

    function lifecycle(address account, address target, bytes memory input) internal {
        expectCall(account, target, input, "");
    }

    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address internal constant ACCOUNT = address(0xaabb);
    address internal constant VERIFIER = address(0xbbcc);
    bytes32 internal constant ID = bytes4(0x01020304);

    function setUp() public virtual {
        vm.etch(SECOND, type(EchoKeyVerifier).runtimeCode);
        vm.etch(VERIFIER, type(SignerProofVerifier).runtimeCode);
    }

    function typed(address module, bytes32 name, bytes32 body, bool replayable) internal view returns (bytes32) {
        bytes32 version = keccak256("0.0.1");
        bytes32 domain = replayable
            ? keccak256(
                abi.encode(
                    keccak256("EIP712Domain(string name,string version,address verifyingContract)"),
                    name,
                    version,
                    module
                )
            )
            : keccak256(
                abi.encode(
                    keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                    name,
                    version,
                    block.chainid,
                    module
                )
            );
        return keccak256(abi.encodePacked(hex"1901", domain, body));
    }

    function proofFor(bytes1 key, bytes32 digest, bool signed) internal pure returns (bytes32) {
        return keccak256(abi.encodePacked(signed ? key : ~key, digest));
    }
}
