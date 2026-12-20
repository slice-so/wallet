// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC7913SignatureVerifier} from "../interfaces/IERC7913SignatureVerifier.sol";

/// @dev The leanSPHINCS verifier (`ethereum/lean-sphincs` at 8cc0d76, `evm/src/ILeanSphincs.sol`).
interface ILeanSphincs {
    function verify(bytes calldata pk, bytes calldata message, bytes calldata sig) external pure returns (bool);
}

/// @title LeanSphincsAdapter
/// @author jacopo.eth
/// @notice ERC-7913 adapter for the leanSPHINCS verifier (`ethereum/lean-sphincs` at 8cc0d76). Verifies a 40-byte
///         key's 6,772-byte signature over the ERC-7913 hash followed by eight zero bytes.
contract LeanSphincsAdapter is IERC7913SignatureVerifier {
    /// @dev The leanSPHINCS verifier, deployed from `deployments/outside-verifiers.json`'s pinned init code.
    ILeanSphincs internal constant LEAN_SPHINCS = ILeanSphincs(0x2Fe529737fabbF54Bd0E27995B406a379DC8012F);

    /// @inheritdoc IERC7913SignatureVerifier
    function verify(bytes calldata key, bytes32 hash, bytes calldata signature) external view returns (bytes4) {
        if (key.length != 40 || signature.length != 6772) return 0xffffffff;
        (bool success, bytes memory result) = address(LEAN_SPHINCS)
            .staticcall(abi.encodeCall(ILeanSphincs.verify, (key, abi.encodePacked(hash, bytes8(0)), signature)));
        return success && result.length == 32 && bytes32(result) == bytes32(uint256(1))
            ? IERC7913SignatureVerifier.verify.selector
            : bytes4(0xffffffff);
    }
}
