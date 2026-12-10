// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {LeanSphincsAdapter} from "../../src/verifiers/LeanSphincsAdapter.sol";
import {LeanSphincsTestSigner} from "../utils/LeanSphincsTestSigner.sol";

/// @notice The tests' own signer gives the leanSPHINCS specification's Python signer's known answer, byte for byte.
contract LeanSphincsTestSignerTest is Test {
    function test_givesTheOfficialKnownAnswer() public {
        string memory vectors = vm.readFile("test/fixtures/leanSphincs.json");
        LeanSphincsTestSigner signer = new LeanSphincsTestSigner(vm.parseJsonBytes32(vectors, ".seed"));
        bytes memory key = signer.publicKey();
        assertEq(key, vm.parseJsonBytes(vectors, ".publicKey"));
        bytes32 message = vm.parseJsonBytes32(vectors, ".message");
        bytes memory signature = signer.sign(message);
        assertEq(signature, vm.parseJsonBytes(vectors, ".signature"));
        assertEq(new LeanSphincsAdapter().verify(abi.encodePacked(key), message, signature), bytes4(0x024ad318));
    }
}
