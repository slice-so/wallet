// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {DeployOutsideVerifiersScript} from "../../script/DeployOutsideVerifiers.s.sol";
import {Vm} from "forge-std/Vm.sol";

/// @dev The wallet WASM signer's deterministic answers for the seeds and digests these tests use.
/// Regenerate with test/utils/leanSphincsFixtures.mjs when a signed operation changes.
contract LeanSphincsTestSigner {
    Vm private constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    bytes32 private immutable seed;
    bytes public publicKey;

    constructor(bytes32 secret) {
        new DeployOutsideVerifiersScript().run();
        seed = secret;
        publicKey = _answer(secret, "", 40);
    }

    function sign(bytes32 message) external returns (bytes memory) {
        return _answer(seed, abi.encodePacked(message), 6772);
    }

    function _answer(bytes32 secret, bytes memory message, uint256 length) private returns (bytes memory result) {
        // Each record contains (seed, optional digest, answer); key and signature files have fixed record widths.
        bytes memory input = bytes.concat(secret, message);
        string memory name = message.length == 0 ? "Keys" : "Signatures";
        string memory path = string.concat("test/fixtures/leanSphincs", name, ".bin");
        bool recording = VM.envOr("SLICE_RECORD_LEAN_SPHINCS", false);
        if (!recording) {
            bytes memory records = VM.readFileBinary(path);
            uint256 width = input.length + length;
            require(records.length % width == 0, "Invalid signer fixture");
            bytes32 wanted = keccak256(input);
            for (uint256 i; i < records.length; i += width) {
                bytes32 key;
                assembly ("memory-safe") {
                    key := keccak256(add(add(records, 32), i), mload(input))
                }
                if (key == wanted) {
                    result = new bytes(length);
                    assembly ("memory-safe") {
                        mcopy(add(result, 32), add(add(add(records, 32), i), mload(input)), length)
                    }
                    return result;
                }
            }
            revert("Missing leanSPHINCS answer: run test/utils/leanSphincsFixtures.mjs");
        }
        string[] memory args = new string[](3);
        args[0] = "bun";
        args[1] = "test/utils/leanSphincsFixtures.mjs";
        args[2] = VM.toString(input);
        result = VM.ffi(args);
        require(result.length == length, "Invalid wallet signer output");
    }
}
