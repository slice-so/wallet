// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {WeightedSigner} from "../../src/signers/WeightedSigner.sol";
import {InstallData} from "./InstallData.sol";

contract WeightedSignerHarness is WeightedSigner, InstallData {
    // Look up an arbitrary address directly in the payload. Storage lists signers
    // in reverse input order, ending at the account even for a single signer.
    function requested(bytes calldata data, address account, address probe)
        external
        pure
        returns (uint256 total, uint24 threshold, address first, bool single, uint24 weight, address next, bytes32 digest)
    {
        (address[] memory members, uint24[] memory weights, uint24 t,) =
            abi.decode(data[32:], (address[], uint24[], uint24, bytes32));
        require(members.length == weights.length);
        for (uint256 i; i < members.length; ++i) {
            total += weights[i];
            if (members[i] == probe) {
                weight = weights[i];
                next = i == 0 ? account : members[i - 1];
            }
        }
        threshold = t;
        first = members[members.length - 1];
        single = members.length == 1;
        digest = keccak256(data[32:]);
    }
}
