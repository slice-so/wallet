// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script} from "forge-std/Script.sol";

/// @notice Verifiers this project doesn't build, deployed from the bytecode their makers publish
///         (`deployments/outside-verifiers.json`): each entry's init code goes through the canonical CREATE2 deployer
///         under its salt label, and the code at its address must hash to the entry's runtime code hash, deployed now
///         or earlier.
abstract contract OutsideVerifierDeployment is Script {
    string internal constant OUTSIDE_VERIFIERS = "deployments/outside-verifiers.json";

    function _outsideVerifierCount(string memory manifest) internal view returns (uint256 count) {
        while (vm.keyExistsJson(manifest, string.concat(".contracts[", vm.toString(count), "]"))) count++;
    }

    /// @dev Whether entry `index` stands in for another verifier on development chains alone.
    function _isDevelopmentOnly(string memory manifest, uint256 index) internal pure returns (bool) {
        return vm.parseJsonBool(manifest, string.concat(".contracts[", vm.toString(index), "].development_only"));
    }

    /// @dev Deploys entry `index` where its address has no code, then checks the code there.
    function _deployOutsideVerifier(string memory manifest, uint256 index) internal returns (address deployed) {
        string memory entry = string.concat(".contracts[", vm.toString(index), "]");
        bytes memory initCode = vm.parseJsonBytes(manifest, string.concat(entry, ".init_code"));
        bytes32 salt = keccak256(bytes(vm.parseJsonString(manifest, string.concat(entry, ".salt_label"))));
        deployed = vm.computeCreate2Address(salt, keccak256(initCode), CREATE2_FACTORY);
        require(
            deployed == vm.parseJsonAddress(manifest, string.concat(entry, ".expected_address")),
            "Outside verifier is not at its expected address"
        );
        if (deployed.code.length == 0) {
            vm.startBroadcast();
            (bool success,) = CREATE2_FACTORY.call(bytes.concat(salt, initCode));
            vm.stopBroadcast();
            require(success && deployed.code.length != 0, "Outside verifier CREATE2 deployment failed");
        }
        require(
            deployed.codehash == vm.parseJsonBytes32(manifest, string.concat(entry, ".runtime_code_hash")),
            "Unexpected verifier code"
        );
    }
}

/// @notice Deploys every outside verifier meant for public chains, and on a development chain (31337: the local chain
///         and the staging fork, which `seed:wallet` runs it on) the development-only stand-ins too.
contract DeployOutsideVerifiersScript is OutsideVerifierDeployment {
    uint256 private constant DEVELOPMENT_CHAIN_ID = 31337;

    function run() external {
        string memory manifest = vm.readFile(OUTSIDE_VERIFIERS);
        uint256 count = _outsideVerifierCount(manifest);
        bool development = block.chainid == DEVELOPMENT_CHAIN_ID;
        for (uint256 i; i < count; i++) {
            if (development || !_isDevelopmentOnly(manifest, i)) _deployOutsideVerifier(manifest, i);
        }
    }
}
