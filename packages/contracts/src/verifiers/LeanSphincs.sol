// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC7913SignatureVerifier} from "../interfaces/IERC7913SignatureVerifier.sol";
import {ERC7913} from "../utils/ERC7913.sol";

/// @title LeanSphincs
/// @author jacopo.eth
/// @notice Verifies leanSPHINCS signatures through LeanSphincsAdapter, at its address on every chain.
library LeanSphincs {
    /// @dev LeanSphincsAdapter's address: `script/DeploySliceWalletContracts.s.sol` deploys it there on any chain.
    address internal constant VERIFIER = 0x6CD79C859532479835256B00FF84abad1Fae3919;

    /// @notice Whether `signature` signs `hash` under `publicKey` (`P(18) ‖ root(18)`). False where the adapter or
    ///         the leanSPHINCS verifier isn't deployed.
    function verify(bytes memory publicKey, bytes32 hash, bytes memory signature) internal view returns (bool) {
        return
            ERC7913.verifies(VERIFIER, abi.encodeCall(IERC7913SignatureVerifier.verify, (publicKey, hash, signature)));
    }
}
