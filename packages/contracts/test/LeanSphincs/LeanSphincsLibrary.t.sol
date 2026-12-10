// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {LeanSphincs} from "../../src/verifiers/LeanSphincs.sol";
import {LeanSphincsAdapter} from "../../src/verifiers/LeanSphincsAdapter.sol";
import {DeployOutsideVerifiersScript} from "../../script/DeployOutsideVerifiers.s.sol";

/// @notice The library calls the adapter at the address its deploy script and the manifest give it.
contract LeanSphincsLibraryTest is Test {
    /// @dev The adapter's salt, as `script/DeploySliceWalletContracts.s.sol` and the deployment command name it.
    bytes32 private constant SALT = keccak256("slice.kernel.leansphincs-adapter.v1");
    string private vectors = vm.readFile("test/fixtures/leanSphincs.json");

    function test_theLibrarysVerifierIsTheDeployedOne() public view {
        assertEq(LeanSphincs.VERIFIER, _adapterAddress());
        assertEq(
            LeanSphincs.VERIFIER,
            vm.parseJsonAddress(vm.readFile("deployments/addresses.json"), ".contracts.leanSphincsAdapter.address")
        );
    }

    function test_itVerifiesOnceTheVerifierIsDeployed() public {
        (bytes memory key, bytes32 message, bytes memory signature) = _first();
        assertFalse(LeanSphincs.verify(key, message, signature));
        new DeployOutsideVerifiersScript().run();
        assertEq(_deployAdapter(), LeanSphincs.VERIFIER);
        assertTrue(LeanSphincs.verify(key, message, signature));
        assertFalse(LeanSphincs.verify(key, message ^ bytes32(uint256(1)), signature));
        assertFalse(LeanSphincs.verify(key, message, new bytes(5645)));
        // The signature with a byte more, or without its last.
        assertFalse(LeanSphincs.verify(key, message, bytes.concat(signature, hex"00")));
        bytes memory cut = bytes.concat(signature);
        assembly ("memory-safe") {
            mstore(cut, sub(mload(cut), 1))
        }
        assertFalse(LeanSphincs.verify(key, message, cut));
    }

    /// @dev A check through the library takes less than the wallet SDK's 110,000 gas for one leanSPHINCS signature
    ///      (`verificationGas` of its profile, packages/slicekit-wallet/src/protocol/leanSphincs.ts).
    function test_aCheckFitsTheSdksGas() public {
        (bytes memory key, bytes32 message, bytes memory signature) = _first();
        new DeployOutsideVerifiersScript().run();
        _deployAdapter();
        // Both cold, as an approval finds them.
        vm.cool(LeanSphincs.VERIFIER);
        vm.cool(
            vm.parseJsonAddress(vm.readFile("deployments/outside-verifiers.json"), ".contracts[0].expected_address")
        );
        uint256 before = gasleft();
        bool verified = LeanSphincs.verify(key, message, signature);
        uint256 used = before - gasleft();
        assertTrue(verified);
        emit log_named_uint("leanSPHINCS check gas, through the library", used);
        assertLt(used, 110_000);
    }

    function _adapterAddress() private pure returns (address) {
        return vm.computeCreate2Address(SALT, keccak256(type(LeanSphincsAdapter).creationCode), CREATE2_FACTORY);
    }

    /// @dev Deploys the adapter through the canonical CREATE2 deployer, as the deployment command does.
    function _deployAdapter() private returns (address deployed) {
        (bool success,) = CREATE2_FACTORY.call(bytes.concat(SALT, type(LeanSphincsAdapter).creationCode));
        assertTrue(success);
        deployed = _adapterAddress();
        assertGt(deployed.code.length, 0);
    }

    function _first() private view returns (bytes memory, bytes32, bytes memory) {
        return (
            vm.parseJsonBytes(vectors, ".publicKey"),
            vm.parseJsonBytes32(vectors, ".message"),
            vm.parseJsonBytes(vectors, ".signature")
        );
    }
}
